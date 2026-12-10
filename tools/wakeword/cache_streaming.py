#!/usr/bin/env python3
"""Replay held-out synthetic PCM through the exact Android streaming frontend.

The cache contains embeddings, not classifier scores. It can be generated before
fitting without revealing held-out outcomes. Every replay has a 2.08s silent
prefix, the complete two-second waveform, and a 0.48s silent suffix.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
from pathlib import Path
import time

os.environ["ORT_DISABLE_TELEMETRY"] = "1"
import numpy as np
import soundfile as sf

from frontend import Frontend, sha256
from train_nimmy import write_json


def worker(split: str, shard: int, indexed: list[tuple[int, dict]], work: str, assets: str):
    root = Path(work)
    frontend = Frontend(Path(assets))
    for _ in range(26):
        frontend.frame(np.zeros(1280, dtype=np.int16))
    prefix = (frontend.raw.copy(), frontend.mels.copy(), frontend.embeddings.copy())
    result = np.empty((len(indexed), 47, 96), dtype=np.float32)
    indices = []
    started = time.monotonic()
    for j, (index, row) in enumerate(indexed):
        frontend.raw, frontend.mels, frontend.embeddings = [x.copy() for x in prefix]
        frontend.frames = 26
        pcm, rate = sf.read(root / row["wave_file"], dtype="int16")
        if rate != 16000 or pcm.shape != (32000,):
            raise ValueError("Held-out PCM contract mismatch")
        padded = np.concatenate((pcm, np.zeros(7680, dtype=np.int16)))
        result[j, :16] = frontend.embeddings
        for k, start in enumerate(range(0, len(padded), 1280)):
            embeddings, ready = frontend.frame(padded[start:start + 1280])
            assert ready
            result[j, 16 + k] = embeddings[-1]
        indices.append(index)
    path = root / "synthetic" / f"{split}_stream_shard_{shard:02d}.npz"
    np.savez(path, indices=np.array(indices), embeddings=result)
    return {"split": split, "shard": shard, "clips": len(indices),
            "elapsed_seconds": time.monotonic() - started, "sha256": sha256(path)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument("--assets-dir", type=Path,
                        default=Path(__file__).resolve().parents[2] / "apps/mobile/android/app/src/main/assets")
    parser.add_argument("--workers", type=int, default=6)
    parser.add_argument("--splits", nargs="+", choices=["calibration", "test"],
                        default=["calibration", "test"])
    args = parser.parse_args()
    stats = []
    started = time.monotonic()
    with concurrent.futures.ProcessPoolExecutor(max_workers=args.workers) as pool:
        for split in args.splits:
            rows = [json.loads(line) for line in
                    (args.work_dir / "synthetic" / f"{split}_examples.jsonl").read_text().splitlines()]
            indexed = list(enumerate(rows))
            futures = [pool.submit(worker, split, shard, indexed[shard::args.workers],
                                   str(args.work_dir), str(args.assets_dir))
                       for shard in range(args.workers)]
            for future in concurrent.futures.as_completed(futures):
                stats.append(future.result())
                print(json.dumps({"event": "stream_cache_shard", **stats[-1]}), flush=True)
            features = np.empty((len(rows), 47, 96), dtype=np.float32)
            for shard in range(args.workers):
                data = np.load(args.work_dir / "synthetic" / f"{split}_stream_shard_{shard:02d}.npz")
                features[data["indices"]] = data["embeddings"]
            np.save(args.work_dir / "synthetic" / f"{split}_stream_embeddings.npy", features)
    write_json(args.work_dir / "synthetic/streaming_manifest.json", {
        "elapsed_seconds": time.monotonic() - started, "shards": stats,
        "prefix_seconds": 2.08, "waveform_seconds": 2.0, "suffix_seconds": 0.48,
        "scored_windows_per_clip": 32, "first_scored_runtime_frame": 26,
        "classifier_not_used": True, "synthetic_only": True})
    print(json.dumps({"event": "stream_cache_complete", "seconds": time.monotonic() - started}), flush=True)


if __name__ == "__main__":
    main()
