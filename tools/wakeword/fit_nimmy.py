#!/usr/bin/env python3
"""Fit, calibrate, export and independently evaluate a synthetic Nimmy candidate.

No held-out test clips or continuous benchmark features are loaded during fit.
Calibration chooses the operating logit; the exported sigmoid subtracts that
constant so the recorded operating point is exactly score 0.5.
"""
from __future__ import annotations

import argparse
import json
import math
import os
from pathlib import Path
import time

os.environ["ORT_DISABLE_TELEMETRY"] = "1"
import numpy as np
import onnx
import torch
from torch import nn
import soundfile as sf

from frontend import ASSET_HASHES, Frontend, session, sha256
from train_nimmy import PHRASES, write_json


class Classifier(nn.Module):
    def __init__(self, width=64, blocks=2, dropout=0.1):
        super().__init__()
        layers = [nn.Flatten(), nn.Linear(1536, width), nn.LayerNorm(width),
                  nn.ReLU(), nn.Dropout(dropout)]
        for _ in range(blocks):
            layers.extend([nn.Linear(width, width), nn.LayerNorm(width),
                           nn.ReLU(), nn.Dropout(dropout)])
        layers.append(nn.Linear(width, 1))
        self.network = nn.Sequential(*layers)

    def forward(self, features):
        return self.network(features)


class ExportedClassifier(nn.Module):
    def __init__(self, classifier: Classifier, operating_logit: float):
        super().__init__()
        self.classifier = classifier
        self.register_buffer("operating_logit", torch.tensor(float(operating_logit), dtype=torch.float32))

    def forward(self, embeddings):
        return torch.sigmoid(self.classifier(embeddings) - self.operating_logit)


def records(work: Path, split: str) -> list[dict]:
    return [json.loads(line) for line in
            (work / "synthetic" / f"{split}_examples.jsonl").read_text().splitlines()]


@torch.inference_mode()
def logits(model, features, batch=2048) -> np.ndarray:
    model.eval()
    return np.concatenate([model(torch.from_numpy(np.asarray(features[i:i + batch], dtype=np.float32))).numpy().reshape(-1)
                           for i in range(0, len(features), batch)])


@torch.inference_mode()
def stream_max_logits(model, sequences, batch_clips=64) -> np.ndarray:
    """One outcome per actual replay, maximizing all32 eligible streaming steps."""
    model.eval()
    maxima = []
    for start in range(0, len(sequences), batch_clips):
        part = sequences[start:start + batch_clips]
        windows = np.lib.stride_tricks.sliding_window_view(part, 16, axis=1).transpose(0, 1, 3, 2)
        predictions = model(torch.from_numpy(np.array(windows, dtype=np.float32).reshape(-1, 16, 96)))
        maxima.extend(predictions.numpy().reshape(len(part), -1).max(axis=1))
    return np.array(maxima, dtype=np.float32)


def calibrate(synthetic_logits: np.ndarray, rows: list[dict], general_logits: np.ndarray) -> dict:
    positive = np.array([r["label"] == 1 for r in rows])
    hard_negative_logits = synthetic_logits[~positive]
    # With 8,000 disjoint general-negative windows (~2.84h), one false window
    # already exceeds 0.2/h. Use no observed general-negative activations and
    # <=1% near-miss activations as conservative calibration objectives.
    operating_logit = max(float(np.max(general_logits)) + 1e-5,
                          float(np.quantile(hard_negative_logits, 0.99, method="higher")) + 1e-5)
    recalls = {}
    for phrase in PHRASES:
        mask = np.array([r["label"] == 1 and r["phrase"] == phrase for r in rows])
        hits = int(np.sum(synthetic_logits[mask] > operating_logit))
        recalls[phrase] = {"detected": hits, "total": int(np.sum(mask)),
                           "recall": hits / int(np.sum(mask))}
    general_false = int(np.sum(general_logits > operating_logit))
    hard_false = int(np.sum(hard_negative_logits > operating_logit))
    quality = min(v["recall"] for v in recalls.values()) + 0.1 * np.mean([v["recall"] for v in recalls.values()])
    return {"operating_logit": operating_logit, "exported_threshold": 0.5,
            "unshifted_sigmoid_threshold": float(torch.sigmoid(torch.tensor(operating_logit)).item()),
            "phrase_recall": recalls,
            "general_negative_false_windows": general_false,
            "general_negative_windows": len(general_logits),
            "near_miss_false_windows": hard_false,
            "near_miss_windows": len(hard_negative_logits),
            "selection_quality": float(quality),
            "synthetic_scoring": "Maximum across32 real streaming windows per calibration clip",
            "method": "Max general-negative calibration logit and 99th-percentile near-miss calibration replay logit plus1e-5; no test data used"}


def fit(work: Path) -> None:
    started = time.monotonic()
    config = json.loads((work / "config.json").read_text())
    parameters = config["training"]
    torch.set_num_threads(2)
    torch.set_num_interop_threads(1)
    torch.manual_seed(config["seed"])
    torch.use_deterministic_algorithms(True)
    rng = np.random.default_rng(config["seed"] + 7001)
    all_train = np.load(work / "synthetic/train_features.npy", mmap_mode="r")
    train_rows = records(work, "train")
    train_labels = np.array([r["label"] for r in train_rows])
    positive = np.array(all_train[train_labels == 1], dtype=np.float32)
    near_miss = np.array(all_train[train_labels == 0], dtype=np.float32)
    if not np.isfinite(positive).all() or not np.isfinite(near_miss).all():
        raise ValueError("Synthetic training features contain non-finite values")
    general = np.load(work / "negative_data/acav_train.npy", mmap_mode="r")
    calibration_features = np.load(work / "synthetic/calibration_stream_embeddings.npy", mmap_mode="r")
    calibration_rows = records(work, "calibration")
    calibration_general = np.load(work / "negative_data/acav_calibration.npy", mmap_mode="r")
    train_speakers = {r["speaker_id"] for r in train_rows}
    calibration_speakers = {r["speaker_id"] for r in calibration_rows}
    if train_speakers & calibration_speakers:
        raise ValueError("Synthetic speaker leakage between training and calibration")
    model = Classifier(parameters["layer_dim"], parameters["blocks"], parameters["dropout"])
    optimizer = torch.optim.AdamW(model.parameters(), lr=parameters["learning_rate"], weight_decay=1e-4)
    criterion = nn.BCEWithLogitsLoss()
    best_quality = -1.0
    best_calibration = None
    directory = work / "candidate"
    directory.mkdir(parents=True, exist_ok=True)
    history = []
    recent_losses = []
    steps = parameters["steps"]
    count_positive = parameters["batch_positive"]
    count_hard = parameters["batch_near_miss"]
    count_general = parameters["batch_general_negative"]
    for step in range(1, steps + 1):
        model.train()
        fraction = step / steps
        learning_rate = parameters["learning_rate"] * (0.05 + 0.95 * 0.5 * (1 + math.cos(math.pi * fraction)))
        for group in optimizer.param_groups:
            group["lr"] = learning_rate
        features = np.concatenate((
            positive[rng.integers(0, len(positive), count_positive)],
            near_miss[rng.integers(0, len(near_miss), count_hard)],
            np.asarray(general[rng.integers(0, len(general), count_general)], dtype=np.float32)))
        prediction = model(torch.from_numpy(features)).reshape(-1)
        p = prediction[:count_positive]
        h = prediction[count_positive:count_positive + count_hard]
        g = prediction[count_positive + count_hard:]
        loss = criterion(p, torch.ones_like(p)) + (2 + fraction) * criterion(h, torch.zeros_like(h)) \
            + (1 + 3 * fraction) * criterion(g, torch.zeros_like(g))
        optimizer.zero_grad(set_to_none=True)
        loss.backward()
        nn.utils.clip_grad_norm_(model.parameters(), 5.0, error_if_nonfinite=True)
        optimizer.step()
        recent_losses.append(float(loss.item()))
        if step % 500 == 0 or step == steps:
            cal = calibrate(stream_max_logits(model, calibration_features), calibration_rows,
                            logits(model, calibration_general))
            row = {"step": step, "mean_loss": float(np.mean(recent_losses)),
                   "learning_rate": learning_rate, "elapsed_seconds": time.monotonic() - started,
                   "calibration": cal}
            history.append(row)
            recent_losses.clear()
            print(json.dumps({"event": "training_checkpoint", **row}), flush=True)
            write_json(directory / "training_history.json", history)
            if cal["selection_quality"] > best_quality:
                best_quality = cal["selection_quality"]
                best_calibration = {**cal, "selected_step": step}
                torch.save({"state_dict": model.state_dict(), "calibration": best_calibration,
                            "architecture": parameters}, directory / "best.pt")
                write_json(directory / "calibration.json", best_calibration)
    write_json(directory / "fit_manifest.json", {
        "elapsed_seconds": time.monotonic() - started,
        "training_positive": len(positive), "training_near_miss": len(near_miss),
        "training_general_negative": len(general), "steps": steps,
        "parameter_count": sum(p.numel() for p in model.parameters()),
        "selected_calibration": best_calibration,
        "test_data_used_for_training_or_selection": False,
        "loss": "BCE(pos,1) + (2+step_fraction)*BCE(near_miss,0) + (1+3*step_fraction)*BCE(general_negative,0)",
        "optimizer": "AdamW, weight_decay1e-4, clip_grad_norm5; cosine learning rate ending at5%",
        "checkpoint_sha256": sha256(directory / "best.pt")})


def load_candidate(work: Path):
    checkpoint = torch.load(work / "candidate/best.pt", map_location="cpu", weights_only=True)
    architecture = checkpoint["architecture"]
    model = Classifier(architecture["layer_dim"], architecture["blocks"], architecture["dropout"])
    model.load_state_dict(checkpoint["state_dict"])
    model.eval()
    return model, checkpoint["calibration"]


def false_events(scores: np.ndarray, threshold: float, cooldown_frames=32) -> list[int]:
    result = []
    next_allowed = 0
    for index in np.flatnonzero(scores > threshold):
        if index >= next_allowed:
            result.append(int(index))
            next_allowed = int(index) + cooldown_frames
    return result


class OnnxScorer:
    """Float32 ONNX scores; resolve threshold boundaries with the exact app graph."""
    def __init__(self, fixed_path: Path, batch_path: Path):
        self.fixed = session(fixed_path)
        self.batched = session(batch_path)
        self.boundary_rechecks = 0
        self.boundary_decision_changes = 0

    def predict(self, features, batch_size=2048):
        chunks = []
        for start in range(0, len(features), batch_size):
            part = np.array(features[start:start + batch_size], dtype=np.float32)
            scores = self.batched.run(None, {"embeddings": part})[0].reshape(-1)
            for index in np.flatnonzero(np.abs(scores - 0.5) <= 1e-4):
                before = bool(scores[index] > 0.5)
                scores[index] = self.fixed.run(None, {"embeddings": part[index:index + 1]})[0][0, 0]
                self.boundary_rechecks += 1
                self.boundary_decision_changes += int(before != bool(scores[index] > 0.5))
            chunks.append(scores)
        return np.concatenate(chunks).astype(np.float32)

    def maximum_replay(self, sequences, batch_clips=64):
        maxima = []
        for start in range(0, len(sequences), batch_clips):
            part = sequences[start:start + batch_clips]
            windows = np.lib.stride_tricks.sliding_window_view(part, 16, axis=1).transpose(0, 1, 3, 2)
            scores = self.predict(windows.reshape(-1, 16, 96)).reshape(len(part), -1)
            maxima.extend(scores.max(axis=1))
        return np.array(maxima, dtype=np.float32)


@torch.inference_mode()
def evaluate(work: Path, assets: Path) -> None:
    started = time.monotonic()
    torch.set_num_threads(2)
    torch.set_num_interop_threads(1)
    config = json.loads((work / "config.json").read_text())
    model, calibration = load_candidate(work)
    model_version = config["model_version"]
    if calibration.get("selection_source") == "v2_streaming_refinement":
        model_version = model_version.removesuffix("-v1") + "-v2"
    shifted = ExportedClassifier(model, calibration["operating_logit"]).eval()
    candidate = work / "candidate"
    onnx_path = candidate / "nimmy.onnx"
    torch.onnx.export(shifted, torch.zeros(1, 16, 96), str(onnx_path),
                      input_names=["embeddings"], output_names=["score"],
                      opset_version=13, dynamo=False)
    exported = onnx.load(onnx_path)
    onnx.checker.check_model(exported)
    if exported.ir_version > 10:
        raise ValueError(f"Export IR{exported.ir_version} is incompatible with Android runtime contract")
    batch_path = candidate / "nimmy.batch-validation.onnx"
    torch.onnx.export(shifted, torch.zeros(1, 16, 96), str(batch_path),
                      input_names=["embeddings"], output_names=["score"],
                      dynamic_axes={"embeddings": {0: "batch"}, "score": {0: "batch"}},
                      opset_version=13, dynamo=False)
    onnx.checker.check_model(onnx.load(batch_path))
    inference = session(onnx_path)
    scorer = OnnxScorer(onnx_path, batch_path)
    # Recheck the exact exported operating point using calibration only, before
    # opening any final test outcomes. The logit shift is frozen at this point.
    calibration_rows = records(work, "calibration")
    calibration_scores = scorer.maximum_replay(np.load(work / "synthetic/calibration_stream_embeddings.npy", mmap_mode="r"))
    calibration_general_scores = scorer.predict(np.load(work / "negative_data/acav_calibration.npy", mmap_mode="r"))
    exported_calibration = {"model_sha256": sha256(onnx_path), "threshold": 0.5,
                            "comparison": "score > threshold", "phrase_recall": {},
                            "final_test_outcomes_examined": False}
    for phrase in PHRASES:
        mask = np.array([r["label"] == 1 and r["phrase"] == phrase for r in calibration_rows])
        hits = int(np.sum(calibration_scores[mask] > 0.5))
        exported_calibration["phrase_recall"][phrase] = {"detected": hits, "total": int(mask.sum()), "recall": hits / int(mask.sum())}
    calibration_negative_mask = np.array([r["label"] == 0 for r in calibration_rows])
    exported_calibration["near_miss_false_clips"] = int(np.sum(calibration_scores[calibration_negative_mask] > 0.5))
    exported_calibration["near_miss_clips"] = int(calibration_negative_mask.sum())
    exported_calibration["general_negative_false_windows"] = int(np.sum(calibration_general_scores > 0.5))
    exported_calibration["general_negative_windows"] = len(calibration_general_scores)
    write_json(candidate / "calibration_exported.json", exported_calibration)
    if min(v["recall"] for v in exported_calibration["phrase_recall"].values()) < 0.80:
        raise ValueError("Exported calibration recall is below the preview gate; final test remains untouched")
    test_features = np.load(work / "synthetic/test_features.npy", mmap_mode="r")
    test_rows = records(work, "test")
    all_split_speakers = [set(config["speaker_splits"][name]) for name in ["train", "calibration", "test"]]
    if any(a & b for i, a in enumerate(all_split_speakers) for b in all_split_speakers[i + 1:]):
        raise ValueError("Speaker splits are not independent")
    test_scores = scorer.predict(test_features)
    test_sequences = np.load(work / "synthetic/test_stream_embeddings.npy", mmap_mode="r")
    test_stream_scores = scorer.maximum_replay(test_sequences)
    threshold_logit = calibration["operating_logit"]
    result = {"schema_version": 1, "model_version": model_version, "experimental": True,
              "model_sha256": sha256(onnx_path), "threshold": 0.5,
              "raw_operating_logit": threshold_logit,
              "test_synthetic_speakers": len(all_split_speakers[2]),
              "real_owner_audio_tested": False, "physical_android_tested": False,
              "synthetic_test": {}, "limitations": [
                  "All positive speech is synthetic English-US LibriTTS-R; personal accent and pronunciation remain unverified",
                  "No physical Android microphone, distance, screen-off or battery evaluation",
                  "Wake phrase recognition is not speaker authentication",
                  "A small public training-corpus subset was used, not all upstream training hours"]}
    phrase_result = {}
    for phrase in PHRASES:
        mask = np.array([r["label"] == 1 and r["phrase"] == phrase for r in test_rows])
        hits = int(np.sum(test_scores[mask] > 0.5))
        phrase_result[phrase] = {"detected": hits, "total": int(mask.sum()), "recall": hits / int(mask.sum())}
    negative_mask = np.array([r["label"] == 0 for r in test_rows])
    false_hard = int(np.sum(test_scores[negative_mask] > 0.5))
    result["synthetic_test"] = {"phrase_recall": phrase_result, "near_miss_false_windows": false_hard,
                                "near_miss_windows": int(negative_mask.sum()),
                                "near_miss_false_window_rate": false_hard / int(negative_mask.sum())}
    by_near_miss = {}
    for phrase in config["near_misses"]:
        mask = np.array([r["label"] == 0 and r["phrase"] == phrase for r in test_rows])
        by_near_miss[phrase] = {"false_windows": int(np.sum(test_scores[mask] > 0.5)),
                               "total": int(mask.sum())}
    result["synthetic_test"]["near_miss_by_phrase"] = by_near_miss
    streaming_recalls = {}
    for phrase in PHRASES:
        mask = np.array([r["label"] == 1 and r["phrase"] == phrase for r in test_rows])
        hits = int(np.sum(test_stream_scores[mask] > 0.5))
        streaming_recalls[phrase] = {"detected": hits, "total": int(mask.sum()), "recall": hits / int(mask.sum())}
    stream_false = int(np.sum(test_stream_scores[negative_mask] > 0.5))
    result["synthetic_streaming_test"] = {
        "phrase_recall": streaming_recalls,
        "near_miss_false_clips": stream_false, "near_miss_clips": int(negative_mask.sum()),
        "near_miss_false_clip_rate": stream_false / int(negative_mask.sum()),
        "scored_windows_per_clip": 32,
        "prefix_seconds": 2.08, "waveform_seconds": 2.0, "suffix_seconds": 0.48,
        "frontend_matches_android_streaming": True,
        "note": "Any eligible frame crossing threshold counts once per known positive/negative synthetic clip"}
    independent_general = np.load(work / "negative_data/acav_test.npy", mmap_mode="r")
    general_scores = scorer.predict(independent_general)
    result["acav_heldout"] = {"false_windows": int(np.sum(general_scores > 0.5)),
                              "total_windows": len(general_scores),
                              "window_frame_duration_hours": len(general_scores) * 16 * 0.08 / 3600,
                              "not_continuous_audio": True}
    benchmark_path = work / "negative_data/validation_set_features.npy"
    expected = "a56a8a0f8e0efb91900acc6de4c0cdf4c564842e8475a7d49b36c039e17a690f"
    if sha256(benchmark_path) != expected:
        raise ValueError("Continuous benchmark hash mismatch")
    benchmark = np.load(benchmark_path, mmap_mode="r")
    scores = []
    for start in range(0, len(benchmark) - 15, 4096):
        stop = min(len(benchmark) - 15, start + 4096)
        windows = np.lib.stride_tricks.sliding_window_view(benchmark[start:stop + 15], 16, axis=0).transpose(0, 2, 1)
        scores.append(scorer.predict(windows))
    scores = np.concatenate(scores)
    np.save(candidate / "continuous_test_scores.npy", scores)
    events = false_events(scores, 0.5, cooldown_frames=32)
    hours = len(benchmark) * 0.08 / 3600
    result["continuous_negative_test"] = {
        "source_sha256": expected, "feature_frames": len(benchmark),
        "evaluated_windows": len(scores), "hours": hours,
        "frame_hop_seconds": 0.08, "cooldown_ms": 2500,
        "effective_frame_cooldown": 32,
        "false_events": len(events), "false_events_per_hour": len(events) / hours,
        "false_event_window_indices": events,
        "above_threshold_windows": int(np.sum(scores > 0.5)),
        "maximum_score": float(np.max(scores)),
        "note": "Untouched full upstream precomputed-feature negative benchmark, not phone microphone audio; float32 ONNX classifier applied at every80ms embedding step; strict score>0.5 and cooldown count events"}
    # One positive and one negative feature case, chosen deterministically from
    # held-out synthetic data. These prove numerical parity, not general accuracy.
    positive_indices = [i for i, r in enumerate(test_rows) if r["label"] == 1]
    negative_indices = [i for i, r in enumerate(test_rows) if r["label"] == 0]
    positive_index = max(positive_indices, key=lambda i: test_stream_scores[i])
    negative_index = min(negative_indices, key=lambda i: test_scores[i])
    golden_cases = []
    differences = []
    for index in [positive_index, negative_index]:
        if index == positive_index:
            windows = np.lib.stride_tricks.sliding_window_view(test_sequences[index], 16, axis=0).transpose(0, 2, 1)
            best_window = int(np.argmax(scorer.predict(windows)))
            feature = np.array(windows[best_window:best_window + 1], dtype=np.float32)
        else:
            feature = np.array(test_features[index:index + 1], dtype=np.float32)
        reference = float(shifted(torch.from_numpy(feature)).item())
        actual = float(inference.run(None, {"embeddings": feature})[0][0, 0])
        differences.append(abs(reference - actual))
        golden_cases.append({"name": f"synthetic_{test_rows[index]['phrase'].lower().replace(' ', '_')}_{test_rows[index]['id']}",
                             "embeddings": feature[0].tolist(), "probability": actual})
    parity_rng = np.random.default_rng(config["seed"] + 119)
    for index in parity_rng.choice(len(test_features), size=min(128, len(test_features)), replace=False):
        feature = np.array(test_features[index:index + 1], dtype=np.float32)
        reference = float(shifted(torch.from_numpy(feature)).item())
        actual = float(inference.run(None, {"embeddings": feature})[0][0, 0])
        differences.append(abs(reference - actual))
    result["onnx_parity"] = {"cases": len(differences), "maximum_absolute_difference": max(differences),
                            "tolerance": 1e-4, "passed": max(differences) <= 1e-4,
                            "ir_version": exported.ir_version, "opset": 13,
                            "input_shape": [1, 16, 96], "output_shape": [1, 1]}
    result["scoring_contract"] = {"comparison": "float32 ONNX score > 0.5",
                                  "batch_validation_model_sha256": sha256(batch_path),
                                  "same_weights_as_fixed_app_graph": True,
                                  "within_1e-4_of_threshold_fixed_graph_rechecks": scorer.boundary_rechecks,
                                  "boundary_decision_changes": scorer.boundary_decision_changes,
                                  "exported_calibration": exported_calibration}
    frontend = Frontend(assets)
    waveform, rate = sf.read(work / test_rows[positive_index]["wave_file"], dtype="int16")
    if rate != 16000:
        raise ValueError("Golden waveform rate mismatch")
    # Prefix allows deterministic runtime warmup before the held-out phrase.
    speech_pcm = np.concatenate((np.zeros(33280, dtype=np.int16), waveform,
                                 np.zeros(7680, dtype=np.int16)))
    speech_pcm = speech_pcm[:len(speech_pcm) // 1280 * 1280]
    t = np.arange(51200, dtype=np.float64) / 16000
    signal_pcm = np.rint(5000 * np.sin(2 * np.pi * 440 * t) + 1200 * np.sin(2 * np.pi * 997 * t)).astype(np.int16)
    stream_cases = []
    for name, pcm in [("deterministic_tones", signal_pcm), ("heldout_nimmy_speech", speech_pcm)]:
        frontend.reset()
        probabilities = []
        for start in range(0, len(pcm), 1280):
            feature, ready = frontend.frame(pcm[start:start + 1280])
            probability = float(inference.run(None, {"embeddings": feature[None]})[0][0, 0]) if ready else 0.0
            probabilities.append(probability)
        stream_cases.append({"name": name, "pcm16": pcm.tolist(),
                             "probabilities": probabilities,
                             "finalEmbedding": frontend.embeddings[-1].tolist(),
                             "finalMelspectrogram": frontend.mels.tolist()})
    golden = {"schemaVersion": 1, "tolerance": 1e-4, "warmupFrames": 25,
              "cases": golden_cases, "streamingCases": stream_cases}
    (candidate / "nimmy.golden.json").write_text(json.dumps(golden, separators=(",", ":"), allow_nan=False) + "\n")
    result["golden_streaming"] = {case["name"]: {"frames": len(case["probabilities"]),
                                 "maximum_score": max(case["probabilities"]),
                                 "first24frames_zero": all(v == 0 for v in case["probabilities"][:24])}
                                  for case in stream_cases}
    # This is an experimental integration gate, not a claim of deployment quality.
    result["experimental_integration_gate"] = {
        "definition": "Both synthetic streaming phrase recalls>=0.80; near-miss replay rate<=0.02; continuous false events<=1/hour; ONNX parity passes; golden positive crosses0.5",
        "passed": all(r["recall"] >= 0.80 for r in streaming_recalls.values())
                  and result["synthetic_streaming_test"]["near_miss_false_clip_rate"] <= 0.02
                  and result["continuous_negative_test"]["false_events_per_hour"] <= 1.0
                  and result["onnx_parity"]["passed"]
                  and max(stream_cases[1]["probabilities"]) > 0.5,
        "production_validated": False}
    result["elapsed_seconds"] = time.monotonic() - started
    write_json(candidate / "evaluation.json", result)
    source_manifest = json.loads((work / "negative_data/manifest.json").read_text())
    metadata = {"schemaVersion": 1, "modelVersion": model_version,
                "experimental": True, "phrases": ["Hey Nimmy", "Nimmy"],
                "threshold": 0.5, "cooldownMs": 2500, "warmupFrames": 25,
                "sampleRate": 16000, "frameSamples": 1280,
                "inputShape": [1, 16, 96], "outputShape": [1, 1],
                "assets": {**ASSET_HASHES, "wakeword/nimmy.onnx": sha256(onnx_path),
                           "wakeword/nimmy.golden.json": sha256(candidate / "nimmy.golden.json")},
                "provenance": {"classifierLicense": "CC-BY-NC-SA-4.0",
                               "trainingConfigSha256": sha256(work / "config.json"),
                               "selectedCheckpointSha256": sha256(candidate / "best.pt"),
                               "fitManifestSha256": sha256(candidate / "fit_manifest.json"),
                               "voiceManifestSha256": sha256(work / "downloads/voice_manifest.json"),
                               "voice": config["voice"], "negativeDataManifestSha256": sha256(work / "negative_data/manifest.json"),
                               "sourceData": source_manifest,
                               "ownerRecordingsUsed": False,
                               "operatingLogitShift": calibration["operating_logit"],
                               "scoreMeaning": "Sigmoid of trained logit minus calibration-selected operating logit; score0.5 is selected operating point, not calibrated probability of speech intent"},
                "evaluation": result}
    if calibration.get("selection_source") == "v2_streaming_refinement":
        metadata["provenance"]["streamingRefinement"] = {
            "recipe": json.loads((work / "experiments/v2/recipe.json").read_text()),
            "trainingManifestSha256": sha256(work / "training_stream/manifest.json"),
            "trainingClips": 10400, "distinctNewSpeakers": 0,
            "description": "Additional synthetic realizations of training-only speakers with actual streaming hard-window mining"}
        metadata["provenance"]["baseTraining"] = {
            "checkpointSha256": sha256(work / "experiments/v1/candidate/best.pt"),
            "configSha256": sha256(work / "experiments/v1/config.json"),
            "fitManifest": json.loads((work / "experiments/v1/candidate/fit_manifest.json").read_text())}
    write_json(candidate / "nimmy.metadata.json", metadata)
    print(json.dumps({"event": "evaluation_complete", "result": result}), flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=["fit", "evaluate"])
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument("--assets-dir", type=Path,
                        default=Path(__file__).resolve().parents[2] / "apps/mobile/android/app/src/main/assets")
    args = parser.parse_args()
    if args.stage == "fit":
        fit(args.work_dir)
    else:
        evaluate(args.work_dir, args.assets_dir)


if __name__ == "__main__":
    main()
