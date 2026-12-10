#!/usr/bin/env python3
"""V3 training: the failed V2 benchmark is now explicitly DEVELOPMENT data.

No v3 fresh positive or fresh negative evaluation files are opened here.
"""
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
from refine_streaming import mine_windows
from frontend import sha256
from train_nimmy import PHRASES, write_json


@torch.inference_mode()
def development_logits(model, features):
    model.eval()
    result = []
    for start in range(0, len(features) - 15, 4096):
        stop = min(len(features) - 15, start + 4096)
        windows = np.lib.stride_tricks.sliding_window_view(features[start:stop + 15], 16, axis=0).transpose(0, 2, 1)
        result.append(model(torch.from_numpy(np.array(windows, dtype=np.float32))).numpy().reshape(-1))
    return np.concatenate(result)


def diverse_hard_indices(scores, count=2048):
    selected, occupied = [], set()
    for index in np.argsort(scores)[::-1]:
        bucket = int(index) // 16
        if bucket not in occupied:
            selected.append(int(index))
            occupied.add(bucket)
            if len(selected) == count:
                break
    return np.array(selected, dtype=np.int64)


def select_calibration(synthetic, rows, acav, development):
    base = calibrate(synthetic, rows, acav)
    threshold = max(base["operating_logit"], float(development.max()) + 1e-5)
    result = dict(base)
    result["operating_logit"] = threshold
    result["unshifted_sigmoid_threshold"] = float(torch.sigmoid(torch.tensor(threshold)).item())
    for phrase in PHRASES:
        mask = np.array([row["label"] == 1 and row["phrase"] == phrase for row in rows])
        hits = int(np.sum(synthetic[mask] > threshold))
        result["phrase_recall"][phrase] = {"detected": hits, "total": int(mask.sum()), "recall": hits / int(mask.sum())}
    negatives = np.array([row["label"] == 0 for row in rows])
    result["near_miss_false_windows"] = int(np.sum(synthetic[negatives] > threshold))
    result["general_negative_false_windows"] = int(np.sum(acav > threshold))
    result["former_v2_benchmark_status"] = "DEVELOPMENT AND TRAINING; not independent forv3"
    result["development_negative_false_windows"] = int(np.sum(development > threshold))
    result["development_negative_windows"] = len(development)
    result["development_max_logit"] = float(development.max())
    recall = [item["recall"] for item in result["phrase_recall"].values()]
    result["selection_quality"] = float(min(recall) + 0.1 * np.mean(recall))
    result["method"] = "Maximum of calibration near-miss99th percentile, calibrationACAVmax and v3developmentstreammax plus1e-5; all freshv3test data unopened"
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument("--steps", type=int, default=6000)
    args = parser.parse_args()
    work = args.work_dir
    started = time.monotonic()
    config = json.loads((work / "config.json").read_text())
    archived = work / "experiments/v2/final_result"
    if not archived.exists():
        if not (work / "candidate/evaluation.json").exists():
            raise ValueError("V2 final evaluation must be preserved before its benchmark is reused")
        archived.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(work / "candidate", archived)
    torch.set_num_threads(2)
    torch.set_num_interop_threads(1)
    torch.manual_seed(config["seed"] + 33000)
    torch.use_deterministic_algorithms(True)
    rng = np.random.default_rng(config["seed"] + 33000)
    parent = work / "experiments/v2/candidate/best.pt"
    checkpoint = torch.load(parent, map_location="cpu", weights_only=True)
    architecture = checkpoint["architecture"]
    model = Classifier(architecture["layer_dim"], architecture["blocks"], architecture["dropout"])
    model.load_state_dict(checkpoint["state_dict"])
    directory = work / "experiments/v3/candidate"
    directory.mkdir(parents=True, exist_ok=True)
    recipe_path = work / "experiments/v3/recipe.json"
    if recipe_path.exists():
        recipe = json.loads(recipe_path.read_text())
    else:
        prior_evaluation = json.loads((archived / "evaluation.json").read_text())
        recipe = {
            "version": "v3", "parent": "v2 selected streaming refinement",
            "old_benchmark_status": "DEVELOPMENT AND TRAINING after v2 feedback; not an independent evaluation for v3",
            "old_benchmark_original_v2_result": prior_evaluation["continuous_negative_test"],
            "fresh_positive_speaker_selection": "permutation(seed20261210,600)[520:600]",
            "fresh_negative_sources": "Separate LibriSpeech test-other and ESC-50 folds4-5; classifier-blind acquisition",
            "learning_rate": 0.0002, "mining_interval": 500,
            "final_test_not_scored_until_frozen": True}
    recipe.update({"parent_checkpoint_sha256": sha256(parent), "steps": args.steps,
                   "loss_weights": {"positive": 1, "near_miss": 3, "acav": 3, "development": 3},
                   "batch_sizes": {"positive": 128, "near_miss": 128, "acav": 512, "development": 256},
                   "development_batch": "128mined diverse hard windows +64v2false-context windows +64random windows",
                   "training_seed": config["seed"] + 33000})
    write_json(work / "experiments/v3/recipe.json", recipe)
    original = np.load(work / "synthetic/train_features.npy", mmap_mode="r")
    train_rows = records(work, "train")
    positive = np.array(original[[row["label"] == 1 for row in train_rows]])
    acav = np.load(work / "negative_data/acav_train.npy", mmap_mode="r")
    sequences = np.load(work / "training_stream/embeddings.npy", mmap_mode="r")
    stream_rows = [json.loads(line) for line in (work / "training_stream/examples.jsonl").read_text().splitlines()]
    positive_mask = np.array([row["label"] == 1 for row in stream_rows])
    negative_indices = np.flatnonzero(~positive_mask)
    development = np.load(work / "negative_data/validation_set_features.npy", mmap_mode="r")
    old_scores = np.load(work / "experiments/v2/final_result/continuous_test_scores.npy")
    context = np.flatnonzero(old_scores > 0.5)
    context = np.unique(np.clip((context[:, None] + np.arange(-16, 17)).reshape(-1), 0, len(development) - 16))
    np.save(directory / "v2_failure_context_indices.npy", context)
    calibration_sequences = np.load(work / "synthetic/calibration_stream_embeddings.npy", mmap_mode="r")
    calibration_rows = records(work, "calibration")
    calibration_acav = np.load(work / "negative_data/acav_calibration.npy", mmap_mode="r")
    optimizer = torch.optim.AdamW(model.parameters(), lr=0.0002, weight_decay=1e-4)
    criterion = nn.BCEWithLogitsLoss()
    best_quality = -1
    best_calibration = None
    history, losses, mining_history = [], [], []
    for step in range(1, args.steps + 1):
        if (step - 1) % 500 == 0:
            mined, positions = mine_windows(model, sequences)
            streaming_positive, streaming_negative = mined[positive_mask], mined[~positive_mask]
            dev_scores = development_logits(model, development)
            hard_indices = diverse_hard_indices(dev_scores)
            mining_history.append({"before_step": step, "development_max_logit": float(dev_scores.max()),
                                   "hard_indices_sha256": __import__('hashlib').sha256(hard_indices.tobytes()).hexdigest(),
                                   "hard_windows": len(hard_indices)})
        model.train()
        fraction = step / args.steps
        learning_rate = 0.0002 * (0.1 + 0.9 * 0.5 * (1 + math.cos(math.pi * fraction)))
        if step <= 250:
            learning_rate *= 0.1 + 0.9 * step / 250
        for group in optimizer.param_groups:
            group["lr"] = learning_rate
        random_clips = negative_indices[rng.integers(0, len(negative_indices), 32)]
        random_starts = rng.integers(0, 32, 32)
        random_near = np.array([sequences[index, offset:offset + 16]
                                for index, offset in zip(random_clips, random_starts)], dtype=np.float32)
        dev_indices = np.concatenate((hard_indices[rng.integers(0, len(hard_indices), 128)],
                                      context[rng.integers(0, len(context), 64)],
                                      rng.integers(0, len(development) - 15, 64)))
        dev_batch = np.array([development[index:index + 16] for index in dev_indices], dtype=np.float32)
        features = np.concatenate((positive[rng.integers(0, len(positive), 64)],
                                   streaming_positive[rng.integers(0, len(streaming_positive), 64)],
                                   streaming_negative[rng.integers(0, len(streaming_negative), 96)],
                                   random_near,
                                   np.asarray(acav[rng.integers(0, len(acav), 512)], dtype=np.float32),
                                   dev_batch))
        prediction = model(torch.from_numpy(features)).reshape(-1)
        loss = criterion(prediction[:128], torch.ones_like(prediction[:128])) \
            + 3 * criterion(prediction[128:256], torch.zeros_like(prediction[128:256])) \
            + 3 * criterion(prediction[256:768], torch.zeros_like(prediction[256:768])) \
            + 3 * criterion(prediction[768:], torch.zeros_like(prediction[768:]))
        optimizer.zero_grad(set_to_none=True)
        loss.backward()
        nn.utils.clip_grad_norm_(model.parameters(), 5, error_if_nonfinite=True)
        optimizer.step()
        losses.append(float(loss.item()))
        if step % 500 == 0 or step == args.steps:
            dev_scores = development_logits(model, development)
            calibration = select_calibration(stream_max_logits(model, calibration_sequences),
                                             calibration_rows, logits(model, calibration_acav), dev_scores)
            row = {"step": step, "mean_loss": float(np.mean(losses)),
                   "elapsed_seconds": time.monotonic() - started,
                   "learning_rate": learning_rate, "calibration": calibration}
            history.append(row)
            losses.clear()
            write_json(directory / "training_history.json", history)
            write_json(directory / "mining_history.json", mining_history)
            write_json(work / "run_checkpoint.json", {"stage": "v3_development_refinement", **row,
                       "fresh_final_test_outcomes_examined": False})
            print(json.dumps({"event": "v3_checkpoint", **row}), flush=True)
            if calibration["selection_quality"] > best_quality:
                best_quality = calibration["selection_quality"]
                best_calibration = {**calibration, "selected_step": step,
                                    "selection_source": "v3_development_refinement"}
                torch.save({"state_dict": model.state_dict(), "calibration": best_calibration,
                            "architecture": architecture}, directory / "best.pt")
                write_json(directory / "calibration.json", best_calibration)
    manifest = {"elapsed_seconds": time.monotonic() - started,
                "selected_calibration": best_calibration, "steps": args.steps,
                "parent_checkpoint_sha256": sha256(parent),
                "checkpoint_sha256": sha256(directory / "best.pt"),
                "v2_failure_context_windows": len(context),
                "development_feature_frames": len(development),
                "development_source_sha256": sha256(work / "negative_data/validation_set_features.npy"),
                "former_v2_benchmark_reused_for_training": True,
                "fresh_final_test_outcomes_examined": False, "recipe": recipe}
    write_json(directory / "fit_manifest.json", manifest)
    print(json.dumps({"event": "v3_training_complete", **manifest}), flush=True)


if __name__ == "__main__":
    main()
