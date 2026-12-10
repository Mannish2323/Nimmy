#!/usr/bin/env python3
"""Generate training-only streaming contexts for hard-negative refinement.

Uses only the existing training speaker IDs. Includes all20 near-miss phrases
and three variants of both target phrases per training speaker. Calibration and
test data never enter this generation stage.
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
import onnxruntime as ort
from scipy.signal import resample_poly

from frontend import Frontend, session, sha256
from train_nimmy import VOICE_NAME, VOICE_SHA256, augment, examples, write_json


def worker(shard, jobs, work, assets, seed):
    from piper_tts import PiperVoice, SynthesisConfig
    from piper_tts.config import PiperConfig
    root = Path(work)
    ort.set_seed(seed + 900000 + shard)
    voice_path = root / "downloads" / VOICE_NAME
    if sha256(voice_path) != VOICE_SHA256:
        raise ValueError("Synthetic voice checksum mismatch")
    voice = PiperVoice(config=PiperConfig.from_dict(json.loads(Path(str(voice_path) + ".json").read_text())),
                       session=session(voice_path))
    frontend = Frontend(Path(assets))
    for _ in range(26):
        frontend.frame(np.zeros(1280, dtype=np.int16))
    prefix = (frontend.raw.copy(), frontend.mels.copy(), frontend.embeddings.copy())
    embeddings = np.empty((len(jobs), 47, 96), dtype=np.float32)
    rows = []
    started = time.monotonic()
    for j, job in enumerate(jobs):
        if job["split"] != "train":
            raise ValueError("Non-training speaker in refinement data")
        rng = np.random.default_rng(job["seed"] + 900000)
        length = float(rng.uniform(0.75, 1.3))
        noise = float(rng.uniform(0.5, 0.85))
        noise_w = float(rng.uniform(0.6, 1.0))
        chunks = list(voice.synthesize(job["phrase"] + ".", SynthesisConfig(
            speaker_id=job["speaker_id"], length_scale=length, noise_scale=noise, noise_w_scale=noise_w)))
        wav = resample_poly(np.concatenate([chunk.audio_float_array for chunk in chunks]), 320, 441).astype(np.float32)
        pcm, augmentation = augment(wav, rng)
        frontend.raw, frontend.mels, frontend.embeddings = [x.copy() for x in prefix]
        frontend.frames = 26
        padded = np.concatenate((pcm, np.zeros(7680, dtype=np.int16)))
        embeddings[j, :16] = frontend.embeddings
        for k, start in enumerate(range(0, len(padded), 1280)):
            feature, ready = frontend.frame(padded[start:start + 1280])
            assert ready
            embeddings[j, 16 + k] = feature[-1]
        rows.append({**job, "refinement_id": f"stream_v2_{job['id']}",
                     "seed": job["seed"] + 900000, "length_scale": length,
                     "tts_noise_scale": noise, "tts_noise_w_scale": noise_w,
                     "augmentation": augmentation, "phonemes": chunks[0].phonemes})
        if (j + 1) % 500 == 0:
            print(json.dumps({"event": "training_stream_generated", "shard": shard,
                              "done": j + 1, "total": len(jobs),
                              "seconds": time.monotonic() - started}), flush=True)
    directory = root / "training_stream" / f"shard_{shard:02d}"
    directory.mkdir(parents=True, exist_ok=True)
    np.save(directory / "embeddings.npy", embeddings)
    (directory / "examples.jsonl").write_text("".join(json.dumps(row) + "\n" for row in rows))
    stats = {"shard": shard, "clips": len(rows), "seconds": time.monotonic() - started,
             "embeddings_sha256": sha256(directory / "embeddings.npy"),
             "records_sha256": sha256(directory / "examples.jsonl")}
    write_json(directory / "manifest.json", stats)
    return stats


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument("--workers", type=int, default=6)
    parser.add_argument("--assets-dir", type=Path,
                        default=Path(__file__).resolve().parents[2] / "apps/mobile/android/app/src/main/assets")
    args = parser.parse_args()
    config = json.loads((args.work_dir / "config.json").read_text())
    jobs = [job for job in examples(config) if job["split"] == "train"
            and (job["label"] == 0 or job["variant"] < 3)]
    started = time.monotonic()
    with concurrent.futures.ProcessPoolExecutor(max_workers=args.workers) as pool:
        futures = [pool.submit(worker, shard, jobs[shard::args.workers], str(args.work_dir),
                               str(args.assets_dir), config["seed"])
                   for shard in range(args.workers)]
        stats = []
        for future in concurrent.futures.as_completed(futures):
            stats.append(future.result())
            print(json.dumps({"event": "training_stream_shard_complete", **stats[-1]}), flush=True)
    parts = []
    rows = []
    for shard in range(args.workers):
        directory = args.work_dir / "training_stream" / f"shard_{shard:02d}"
        parts.append(np.load(directory / "embeddings.npy"))
        rows.extend(json.loads(line) for line in (directory / "examples.jsonl").read_text().splitlines())
    directory = args.work_dir / "training_stream"
    np.save(directory / "embeddings.npy", np.concatenate(parts))
    (directory / "examples.jsonl").write_text("".join(json.dumps(row) + "\n" for row in rows))
    speakers = {row["speaker_id"] for row in rows}
    if not speakers <= set(config["speaker_splits"]["train"]):
        raise ValueError("Training streaming data leaked speakers")
    manifest = {"clips": len(rows), "positive": sum(row["label"] for row in rows),
                "negative": sum(1 - row["label"] for row in rows), "speakers": len(speakers),
                "training_only": True, "shards": stats,
                "embeddings_sha256": sha256(directory / "embeddings.npy"),
                "records_sha256": sha256(directory / "examples.jsonl"),
                "elapsed_seconds": time.monotonic() - started}
    write_json(directory / "manifest.json", manifest)
    print(json.dumps({"event": "training_stream_complete", **manifest}), flush=True)


if __name__ == "__main__":
    main()
