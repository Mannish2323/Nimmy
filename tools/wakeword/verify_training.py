#!/usr/bin/env python3
"""Meaningful invariants for data independence and the actual frozen frontend."""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import sys

os.environ["ORT_DISABLE_TELEMETRY"] = "1"
import numpy as np

from frontend import Frontend
from train_nimmy import examples, make_config, write_json


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument("--upstream-source", type=Path, required=True)
    parser.add_argument("--assets-dir", type=Path,
                        default=Path(__file__).resolve().parents[2] / "apps/mobile/android/app/src/main/assets")
    args = parser.parse_args()
    config = json.loads((args.work_dir / "config.json").read_text())
    speaker_splits = [set(ids) for ids in config["speaker_splits"].values()]
    assert all(not first & second for i, first in enumerate(speaker_splits)
               for second in speaker_splits[i + 1:]), "Speaker leakage"
    jobs = examples(config)
    assert len({job["id"] for job in jobs}) == len(jobs), "Duplicate sample identity"
    assert len({job["seed"] for job in jobs}) == len(jobs), "Duplicate augmentation seed"
    assert {r["phrase"] for r in jobs if r["label"] == 1} == {"Nimmy", "Hey Nimmy"}
    assert not set(config["phrases"]) & set(config["near_misses"])
    # Compare to upstream, not a second copy of the local implementation.
    sys.path.insert(0, str(args.upstream_source))
    from openwakeword.utils import AudioFeatures
    upstream = AudioFeatures(
        melspec_model_path=str(args.assets_dir / "melspectrogram.onnx"),
        embedding_model_path=str(args.assets_dir / "embedding_model.onnx"), ncpu=1)
    local = Frontend(args.assets_dir)
    rng = np.random.default_rng(config["seed"] + 9001)
    clip_errors = []
    for amplitude in [50, 500, 5000, 25000]:
        pcm = rng.integers(-amplitude, amplitude + 1, 32000, dtype=np.int16)
        expected = upstream._get_embeddings(pcm)
        actual = local.clip(pcm)
        assert actual.shape == expected.shape == (16, 96)
        error = float(np.max(np.abs(actual - expected)))
        clip_errors.append(error)
        assert error <= 1e-4, f"Frozen frontend batch mismatch: {error}"
    # Production uses a deterministic warmup instead of upstream random history.
    upstream.reset()
    upstream.feature_buffer = np.zeros((16, 96), dtype=np.float32)
    local.reset()
    stream_errors = []
    for frame_index in range(40):
        pcm = rng.integers(-5000, 5001, 1280, dtype=np.int16)
        upstream(pcm)
        actual, ready = local.frame(pcm)
        expected = upstream.get_features()[0]
        error = float(np.max(np.abs(actual - expected)))
        stream_errors.append(error)
        assert error <= 1e-4, f"Frozen frontend streaming mismatch: {error}"
        assert ready == (frame_index >= 24), "Warmup must require two seconds of real audio"
    result = {
        "passed": True,
        "speaker_splits_disjoint": True,
        "unique_example_ids": len(jobs), "unique_augmentation_seeds": len(jobs),
        "both_wake_phrases_present": True,
        "upstream_batch_cases": len(clip_errors),
        "upstream_batch_max_absolute_error": max(clip_errors),
        "upstream_stream_frames": len(stream_errors),
        "upstream_stream_max_absolute_error": max(stream_errors),
        "warmup_frames": 25,
        "tolerance": 1e-4,
        "note": "Real bundled ONNX frontend checked against upstream AudioFeatures; no mocked model outputs"}
    write_json(args.work_dir / "frontend_verification.json", result)
    print(json.dumps(result), flush=True)


if __name__ == "__main__":
    main()
