#!/usr/bin/env python3
"""Fine-tune on real training-only streaming contexts and mined near misses."""
from __future__ import annotations

import argparse
import json
import math
import os
from pathlib import Path
import shutil
import time

os.environ["ORT_DISABLE_TELEMETRY"] = "1"
import numpy as np
import torch
from torch import nn

from fit_nimmy import Classifier, calibrate, logits, records, stream_max_logits
from frontend import sha256
from train_nimmy import write_json


@torch.inference_mode()
def mine_windows(model, sequences, batch_clips=128):
    model.eval()
    maxima = np.empty((len(sequences), 16, 96), dtype=np.float32)
    window_indices = np.empty(len(sequences), dtype=np.int16)
    for start in range(0, len(sequences), batch_clips):
        part = sequences[start:start + batch_clips]
        windows = np.lib.stride_tricks.sliding_window_view(part, 16, axis=1).transpose(0, 1, 3, 2)
        scores = model(torch.from_numpy(np.array(windows, dtype=np.float32).reshape(-1, 16, 96))).numpy().reshape(len(part), -1)
        best = scores.argmax(axis=1)
        maxima[start:start + len(part)] = windows[np.arange(len(part)), best]
        window_indices[start:start + len(part)] = best
    return maxima, window_indices


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument("--steps", type=int, default=5000)
    parser.add_argument("--learning-rate", type=float, default=0.0002)
    parser.add_argument("--select", action="store_true",
                        help="Copy a calibration-qualified result to work/candidate for final evaluation")
    args = parser.parse_args()
    work = args.work_dir
    started = time.monotonic()
    config = json.loads((work / "config.json").read_text())
    torch.set_num_threads(2)
    torch.set_num_interop_threads(1)
    torch.manual_seed(config["seed"] + 22000)
    torch.use_deterministic_algorithms(True)
    rng = np.random.default_rng(config["seed"] + 22000)
    source = work / "experiments/v1/candidate/best.pt"
    if not source.exists():
        source.parent.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(work / "candidate", source.parent)
        shutil.copy2(work / "config.json", source.parent.parent / "config.json")
    checkpoint = torch.load(source, map_location="cpu", weights_only=True)
    write_json(work / "experiments/v2/recipe.json", {
        "name": "v2_streaming_hard_negative_finetune",
        "parent_checkpoint_sha256": sha256(source),
        "training_speaker_ids_unchanged": True,
        "near_miss_clips": 8000, "positive_streaming_clips": 2400,
        "steps": args.steps, "learning_rate": args.learning_rate,
        "mining_interval_steps": 500,
        "warm_start": "experiments/v1/candidate/best.pt",
        "positive_batch": "64original +64best streaming windows",
        "negative_batch": "96hardest +32random streaming windows +512generalnegative",
        "loss_weights": {"positive": 1, "near_miss": 3, "general_negative": 4},
        "selection": "same calibration speakers and rule; strict score>threshold; final test untouched",
        "reason": "V1 near-miss replay scores dominated operating threshold; train actual partial streaming contexts"})
    architecture = checkpoint["architecture"]
    model = Classifier(architecture["layer_dim"], architecture["blocks"], architecture["dropout"])
    model.load_state_dict(checkpoint["state_dict"])
    directory = work / "experiments/v2/candidate"
    directory.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, directory / "best.pt")
    best_calibration = checkpoint["calibration"]
    best_quality = best_calibration["selection_quality"]
    write_json(directory / "calibration.json", {**best_calibration, "selection_source": "v1_before_refinement"})
    training_features = np.load(work / "synthetic/train_features.npy", mmap_mode="r")
    training_rows = records(work, "train")
    positive = np.array(training_features[[row["label"] == 1 for row in training_rows]])
    general = np.load(work / "negative_data/acav_train.npy", mmap_mode="r")
    sequences = np.load(work / "training_stream/embeddings.npy", mmap_mode="r")
    stream_rows = [json.loads(line) for line in (work / "training_stream/examples.jsonl").read_text().splitlines()]
    positive_mask = np.array([row["label"] == 1 for row in stream_rows])
    negative_indices = np.flatnonzero(~positive_mask)
    if not {row["speaker_id"] for row in stream_rows} <= set(config["speaker_splits"]["train"]):
        raise ValueError("Non-training speaker found in refinement inputs")
    calibration_sequences = np.load(work / "synthetic/calibration_stream_embeddings.npy", mmap_mode="r")
    calibration_rows = records(work, "calibration")
    calibration_general = np.load(work / "negative_data/acav_calibration.npy", mmap_mode="r")
    optimizer = torch.optim.AdamW(model.parameters(), lr=args.learning_rate, weight_decay=1e-4)
    criterion = nn.BCEWithLogitsLoss()
    history = []
    losses = []
    mining_history = []
    for step in range(1, args.steps + 1):
        if (step - 1) % 500 == 0:
            mined, positions = mine_windows(model, sequences)
            streaming_positive = mined[positive_mask]
            streaming_negative = mined[~positive_mask]
            mining_history.append({"before_step": step, "clips": len(sequences),
                                   "position_counts": np.bincount(positions, minlength=32).tolist()})
        model.train()
        fraction = step / args.steps
        learning_rate = args.learning_rate * (0.1 + 0.9 * 0.5 * (1 + math.cos(math.pi * fraction)))
        if step <= 250:
            learning_rate *= 0.1 + 0.9 * step / 250
        for group in optimizer.param_groups:
            group["lr"] = learning_rate
        # Most near misses are the currently hardest real streaming window;
        # retain random windows as well to prevent shifting the error elsewhere.
        random_clip_indices = negative_indices[rng.integers(0, len(negative_indices), 32)]
        random_starts = rng.integers(0, 32, 32)
        random_negatives = np.array([sequences[i, start:start + 16]
                                    for i, start in zip(random_clip_indices, random_starts)], dtype=np.float32)
        features = np.concatenate((
            positive[rng.integers(0, len(positive), 64)],
            streaming_positive[rng.integers(0, len(streaming_positive), 64)],
            streaming_negative[rng.integers(0, len(streaming_negative), 96)],
            random_negatives,
            np.asarray(general[rng.integers(0, len(general), 512)], dtype=np.float32)))
        output = model(torch.from_numpy(features)).reshape(-1)
        loss = criterion(output[:128], torch.ones_like(output[:128])) \
            + 3 * criterion(output[128:256], torch.zeros_like(output[128:256])) \
            + 4 * criterion(output[256:], torch.zeros_like(output[256:]))
        optimizer.zero_grad(set_to_none=True)
        loss.backward()
        nn.utils.clip_grad_norm_(model.parameters(), 5.0, error_if_nonfinite=True)
        optimizer.step()
        losses.append(float(loss.item()))
        if step % 500 == 0 or step == args.steps:
            calibration = calibrate(stream_max_logits(model, calibration_sequences), calibration_rows,
                                    logits(model, calibration_general))
            row = {"step": step, "mean_loss": float(np.mean(losses)),
                   "elapsed_seconds": time.monotonic() - started,
                   "learning_rate": learning_rate, "calibration": calibration}
            history.append(row)
            losses.clear()
            write_json(directory / "training_history.json", history)
            write_json(directory / "mining_history.json", mining_history)
            write_json(work / "run_checkpoint.json", {
                "stage": "v2_streaming_refinement", "step": step, "planned_steps": args.steps,
                "elapsed_seconds": row["elapsed_seconds"],
                "calibration": calibration,
                "history_file": "experiments/v2/candidate/training_history.json",
                "final_test_outcomes_examined": False, "status": "IN_PROGRESS"})
            print(json.dumps({"event": "streaming_refinement_checkpoint", **row}), flush=True)
            if calibration["selection_quality"] > best_quality:
                best_quality = calibration["selection_quality"]
                best_calibration = {**calibration, "selected_step": step,
                                    "selection_source": "v2_streaming_refinement"}
                torch.save({"state_dict": model.state_dict(), "calibration": best_calibration,
                            "architecture": architecture}, directory / "best.pt")
                write_json(directory / "calibration.json", best_calibration)
    manifest = {"elapsed_seconds": time.monotonic() - started, "steps": args.steps,
                "learning_rate": args.learning_rate,
                "parent_checkpoint_sha256": sha256(source),
                "streaming_manifest_sha256": sha256(work / "training_stream/manifest.json"),
                "training_stream_clips": len(sequences), "positive_stream_clips": int(positive_mask.sum()),
                "negative_stream_clips": int((~positive_mask).sum()),
                "distinct_new_speakers": 0, "model_selection_used_calibration_only": True,
                "final_test_outcomes_examined": False, "selected_calibration": best_calibration,
                "checkpoint_sha256": sha256(directory / "best.pt"),
                "recipe": "Warm start v1; mine max-logit streaming windows every500steps; batch64original+64stream positive,96hard+32random streaming negative,512generalnegative; BCE class weights1,3,4; AdamW weight_decay1e-4; gradient_clip5;250stepwarmup/cosineLR"}
    write_json(directory / "fit_manifest.json", manifest)
    if args.select:
        if min(v["recall"] for v in best_calibration["phrase_recall"].values()) < 0.80:
            raise ValueError("Refinement does not meet calibration recall gate; candidate not selected")
        for path in directory.iterdir():
            if path.is_file():
                shutil.copy2(path, work / "candidate" / path.name)
        prior_diagnosis = work / "candidate/calibration_diagnosis.json"
        if prior_diagnosis.exists():
            prior_diagnosis.replace(work / "candidate/v1_calibration_diagnosis.json")
        write_json(work / "candidate/selection.json", {
            "selected_run": best_calibration.get("selection_source", "v1_before_refinement"),
            "checkpoint_sha256": sha256(directory / "best.pt"),
            "selected_using": "calibration only", "final_test_outcomes_examined": False,
            "operating_logit_frozen": best_calibration["operating_logit"]})
    print(json.dumps({"event": "streaming_refinement_complete", **manifest}), flush=True)


if __name__ == "__main__":
    main()
