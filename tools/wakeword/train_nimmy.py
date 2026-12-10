#!/usr/bin/env python3
"""Reproducible experimental Nimmy wake-word training, with honest holdouts.

Run --help. Training never installs a model into the application. All data,
checkpoints, metrics and candidates are written beneath --work-dir.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import importlib.metadata
import json
import math
import os
from pathlib import Path
import platform
import random
import time

# Prevent ONNX Runtime initialization telemetry as well as later session events.
os.environ["ORT_DISABLE_TELEMETRY"] = "1"
import numpy as np
import onnxruntime as ort
from scipy.signal import butter, fftconvolve, resample_poly, sosfilt
import soundfile as sf

from frontend import ASSET_HASHES, Frontend, session, sha256

ort.disable_telemetry_events()

SEED = 20261210
PHRASES = ["Nimmy", "Hey Nimmy"]
NEAR_MISSES = [
    "Jimmy", "Hey Jimmy", "Timmy", "Hey Timmy", "Kimmy", "Hey Kimmy",
    "Mimi", "Hey Mimi", "Nicky", "Hey Nicky", "Mini", "Hey Mini",
    "Nina", "Gimme", "Mummy", "Nemo", "Near me", "Hear me",
    "Remember this", "What time is it",
]
VOICE_NAME = "en_US-libritts_r-medium.onnx"
VOICE_SHA256 = "10bb85e071d616fcf4071f369f1799d0491492ab3c5d552ec19fb548fac13195"


def write_json(path: Path, value) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(json.dumps(value, indent=2, allow_nan=False) + "\n")
    temporary.replace(path)


def make_config(workers: int = 6) -> dict:
    speakers = np.random.default_rng(SEED).permutation(600).tolist()
    return {
        "schema_version": 1, "model_version": "nimmy-experimental-20261210-v1",
        "seed": SEED, "workers": workers,
        "pronunciation_assumption": "nim-mee / n ˈɪ m i; owner not yet recorded",
        "phrases": PHRASES, "near_misses": NEAR_MISSES,
        "speaker_splits": {
            "train": speakers[:400], "calibration": speakers[400:460],
            "test": speakers[460:520]},
        "positive_variants": {"train": 25, "calibration": 5, "test": 5},
        "negative_variants": 1,
        "sample_rate": 16000, "clip_samples": 32000,
        "frontend_sha256": ASSET_HASHES,
        "voice": {"filename": VOICE_NAME, "sha256": VOICE_SHA256,
                  "url": "https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/libritts_r/medium/" + VOICE_NAME,
                  "model_card": "https://huggingface.co/rhasspy/piper-voices/blob/main/en/en_US/libritts_r/medium/MODEL_CARD",
                  "dataset_license": "CC BY 4.0"},
        "augmentation": {
            "length_scale": [0.75, 1.3], "gain": [0.08, 0.9],
            "noise_snr_db": [10, 35], "noise_probability": 0.75,
            "synthetic_reverb_probability": 0.35,
            "bandlimit_probability": 0.15,
            "description": "Seeded gains, Gaussian/pink noise, analytic exponentially decaying room response, optional band limiting; no measured room recordings"},
        "training": {"architecture": "DNN", "layer_dim": 64, "blocks": 2,
                     "dropout": 0.1, "steps": 8000, "learning_rate": 0.001,
                     "batch_positive": 128, "batch_near_miss": 128,
                     "batch_general_negative": 512,
                     "target_calibration_false_events_per_hour": 0.2,
                     "maximum_calibration_near_miss_rate": 0.01},
        "privacy": "Only public licensed data and synthetic voices; no owner recordings used",
        "experimental": True,
    }


def examples(config: dict) -> list[dict]:
    result = []
    for split, speakers in config["speaker_splits"].items():
        for speaker in speakers:
            for label, phrases, variants in [
                (1, config["phrases"], config["positive_variants"][split]),
                (0, config["near_misses"], config["negative_variants"]),
            ]:
                for phrase in phrases:
                    for variant in range(variants):
                        index = len(result)
                        result.append({"id": index, "split": split, "speaker_id": speaker,
                                       "phrase": phrase, "label": label, "variant": variant,
                                       "seed": config["seed"] + 100003 * index})
    return result


def augment(audio: np.ndarray, rng: np.random.Generator) -> tuple[np.ndarray, dict]:
    """Convert a 16kHz float waveform to a two-second, varied PCM16 example."""
    audio = np.asarray(audio, dtype=np.float32)
    peak = max(float(np.max(np.abs(audio))), 1e-6)
    active = np.flatnonzero(np.abs(audio) > peak * 0.007)
    if len(active):
        audio = audio[max(0, active[0] - 320):min(len(audio), active[-1] + 640)]
    compressed = len(audio) > 28000
    if compressed:
        # Preserve the whole phrase; never crop a target into a different label.
        audio = resample_poly(audio, 28000, len(audio)).astype(np.float32)[:28000]
    reverb = bool(rng.random() < 0.35)
    if reverb:
        size = int(rng.uniform(0.035, 0.18) * 16000)
        response = rng.normal(0, 0.006, size) * np.exp(-np.arange(size) / (size / 6))
        response[0] = 1.0
        for _ in range(3):
            response[int(rng.integers(160, max(161, size)))] += rng.uniform(0.03, 0.15)
        audio = fftconvolve(audio, response).astype(np.float32)
    bandlimited = bool(rng.random() < 0.15)
    if bandlimited:
        audio = sosfilt(butter(3, [rng.uniform(70, 180), rng.uniform(3200, 6500)],
                               btype="bandpass", fs=16000, output="sos"), audio).astype(np.float32)
    audio = audio[:30000]
    gain = float(rng.uniform(0.08, 0.9))
    audio *= gain / max(float(np.max(np.abs(audio))), 1e-6)
    offset = int(rng.integers(320, max(321, 32000 - len(audio) - 160)))
    pcm_float = np.zeros(32000, dtype=np.float32)
    n = min(len(audio), 32000 - offset)
    pcm_float[offset:offset + n] = audio[:n]
    snr = None
    if rng.random() < 0.75:
        snr = float(rng.uniform(10, 35))
        noise = rng.normal(0, 1, 32000)
        if rng.random() < 0.5:
            noise = sosfilt(butter(1, 1400, fs=16000, output="sos"), noise)
        rms = max(float(np.sqrt(np.mean(audio ** 2))), 1e-6)
        noise *= rms / (10 ** (snr / 20)) / max(float(np.std(noise)), 1e-6)
        pcm_float += noise.astype(np.float32)
    pcm = np.rint(np.clip(pcm_float, -0.999, 0.999) * 32767).astype(np.int16)
    return pcm, {"offset_samples": offset, "gain": gain, "snr_db": snr,
                 "synthetic_reverb": reverb, "bandlimited": bandlimited,
                 "duration_compressed": compressed}


def generate_shard(shard: int, jobs: list[dict], work: str, assets: str, seed: int) -> dict:
    from piper_tts import PiperVoice, SynthesisConfig
    from piper_tts.config import PiperConfig
    root = Path(work)
    ort.set_seed(seed + shard)
    voice_path = root / "downloads" / VOICE_NAME
    if sha256(voice_path) != VOICE_SHA256:
        raise ValueError("Piper model checksum mismatch")
    voice = PiperVoice(
        config=PiperConfig.from_dict(json.loads(Path(str(voice_path) + ".json").read_text())),
        session=session(voice_path))
    frontend = Frontend(Path(assets))
    features = np.empty((len(jobs), 16, 96), dtype=np.float32)
    records = []
    started = time.monotonic()
    output = root / "synthetic" / f"shard_{shard:02d}"
    output.mkdir(parents=True, exist_ok=True)
    tts_seconds = 0.0
    extraction_seconds = 0.0
    for j, job in enumerate(jobs):
        rng = np.random.default_rng(job["seed"])
        length = float(rng.uniform(0.75, 1.3))
        noise = float(rng.uniform(0.5, 0.85))
        noise_w = float(rng.uniform(0.6, 1.0))
        started_tts = time.monotonic()
        chunks = list(voice.synthesize(job["phrase"] + ".", SynthesisConfig(
            speaker_id=job["speaker_id"], length_scale=length,
            noise_scale=noise, noise_w_scale=noise_w)))
        wav = np.concatenate([chunk.audio_float_array for chunk in chunks])
        wav = resample_poly(wav, 320, 441).astype(np.float32)
        tts_seconds += time.monotonic() - started_tts
        pcm, augmentation = augment(wav, rng)
        started_features = time.monotonic()
        features[j] = frontend.clip(pcm)
        extraction_seconds += time.monotonic() - started_features
        record = {**job, "length_scale": length, "tts_noise_scale": noise,
                  "tts_noise_w_scale": noise_w, "phonemes": chunks[0].phonemes,
                  "augmentation": augmentation}
        # Holdout waveforms permit real streaming replay; no training WAV bulk is needed.
        if job["split"] != "train":
            relative = f"synthetic/audio/{job['id']:06d}.wav"
            sf.write(root / relative, pcm, 16000, subtype="PCM_16")
            record["wave_file"] = relative
        records.append(record)
        if (j + 1) % 500 == 0:
            print(json.dumps({"event": "generated", "shard": shard,
                              "done": j + 1, "total": len(jobs),
                              "seconds": round(time.monotonic() - started, 2)}), flush=True)
    np.save(output / "features.npy", features)
    (output / "examples.jsonl").write_text("".join(json.dumps(row) + "\n" for row in records))
    stats = {"shard": shard, "count": len(records), "seconds": time.monotonic() - started,
             "tts_seconds": tts_seconds, "feature_seconds": extraction_seconds,
             "features_sha256": sha256(output / "features.npy"),
             "examples_sha256": sha256(output / "examples.jsonl")}
    write_json(output / "manifest.json", stats)
    return stats


def generate(work: Path, assets: Path, config: dict) -> None:
    started = time.monotonic()
    all_jobs = examples(config)
    (work / "synthetic" / "audio").mkdir(parents=True, exist_ok=True)
    futures = []
    stats = []
    with concurrent.futures.ProcessPoolExecutor(max_workers=config["workers"]) as pool:
        for shard in range(config["workers"]):
            jobs = all_jobs[shard::config["workers"]]
            manifest = work / "synthetic" / f"shard_{shard:02d}" / "manifest.json"
            if manifest.exists():
                stats.append(json.loads(manifest.read_text()))
                continue
            futures.append(pool.submit(generate_shard, shard, jobs, str(work), str(assets), config["seed"]))
        for future in concurrent.futures.as_completed(futures):
            item = future.result()
            stats.append(item)
            print(json.dumps({"event": "shard_complete", **item}), flush=True)
    records = []
    feature_parts = []
    for shard in range(config["workers"]):
        directory = work / "synthetic" / f"shard_{shard:02d}"
        feature_parts.append(np.load(directory / "features.npy"))
        records.extend(json.loads(line) for line in (directory / "examples.jsonl").read_text().splitlines())
    features = np.concatenate(feature_parts)
    split_counts = {}
    for split in config["speaker_splits"]:
        indices = [i for i, record in enumerate(records) if record["split"] == split]
        selected = [records[i] for i in indices]
        np.save(work / "synthetic" / f"{split}_features.npy", features[indices])
        (work / "synthetic" / f"{split}_examples.jsonl").write_text("".join(json.dumps(row) + "\n" for row in selected))
        split_counts[split] = {"total": len(indices), "positive": sum(r["label"] for r in selected),
                               "negative": sum(1 - r["label"] for r in selected),
                               "speakers": len({r["speaker_id"] for r in selected})}
    write_json(work / "synthetic" / "manifest.json", {
        "elapsed_seconds": time.monotonic() - started,
        "counts": split_counts, "shards": stats,
        "all_clips_synthetic": True, "owner_audio_used": False})
    print(json.dumps({"event": "generation_complete", "counts": split_counts,
                      "seconds": time.monotonic() - started}), flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=["configure", "generate"])
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument("--assets-dir", type=Path,
                        default=Path(__file__).resolve().parents[2] / "apps/mobile/android/app/src/main/assets")
    parser.add_argument("--workers", type=int, default=6)
    args = parser.parse_args()
    args.work_dir.mkdir(parents=True, exist_ok=True)
    config_path = args.work_dir / "config.json"
    if args.stage == "configure":
        if config_path.exists():
            raise SystemExit("Refusing to overwrite an existing experiment config")
        config = make_config(args.workers)
        write_json(config_path, config)
        versions = {name: importlib.metadata.version(name) for name in
                    ["numpy", "scipy", "onnxruntime", "onnx", "piper-tts", "torch", "soundfile", "scikit-learn"]}
        write_json(args.work_dir / "environment.json", {"versions": versions,
                   "python": platform.python_version(), "platform": platform.platform(),
                   "cpu_count": os.cpu_count(), "gpu_used": False})
        print(json.dumps({"config": str(config_path), "examples": len(examples(config)), "versions": versions}))
    else:
        config = json.loads(config_path.read_text())
        generate(args.work_dir, args.assets_dir, config)


if __name__ == "__main__":
    main()
