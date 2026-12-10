#!/usr/bin/env python3
"""Acquire a fresh, score-blind wake-word evaluation set and streaming features.

Sources are official LibriSpeech test-other and the author's ESC-50 folds 4/5.
This module imports the frozen frontend only, NEVER a wake classifier. Every
recording is independently reset/primed; packed feature boundaries must never be
crossed when scoring. Original-audio seconds alone form the exposure denominator.

Example:
  python tools/wakeword/acquire_independent_eval.py --output /path/independent_eval \
    --tts-config /path/en_US-libritts_r-medium.onnx.json --workers 6
"""
from __future__ import annotations

import os
os.environ["ORT_DISABLE_TELEMETRY"] = "1"

import argparse
import concurrent.futures
import csv
import hashlib
import json
import math
from pathlib import Path, PurePosixPath
import re
import shutil
import tarfile
import time
import zipfile

import numpy as np
import requests
from scipy.signal import resample_poly
import soundfile as sf

from frontend import ASSET_HASHES, Frontend, sha256


ESC_COMMIT = "33c8ce9eb2cf0b1c2f8bcf322eb349b6be34dbb6"
ESC_FOLDS = (4, 5)
ESC_ARCHIVE = f"esc50-{ESC_COMMIT}.zip"
LIBRI_ARCHIVE = "librispeech-test-other.tar.gz"
LIBRI_MD5 = "fb5a50374b501bb3bac4815ee91d3135"
LIBRI_URL = "https://www.openslr.org/resources/12/test-other.tar.gz"
ESC_URL = f"https://codeload.github.com/karolpiczak/ESC-50/zip/{ESC_COMMIT}"
PREFIX_FRAMES = 26
TAIL_FRAMES = 6
HOP = 1280
RATE = 16000


def write_json(path: Path, value) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(value, indent=2, sort_keys=True, allow_nan=False) + "\n")
    tmp.replace(path)


def write_rows(path: Path, rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    with tmp.open("w") as handle:
        for row in rows:
            handle.write(json.dumps(row, sort_keys=True, allow_nan=False) + "\n")
    tmp.replace(path)


def read_rows(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text().splitlines()]


def download(path: Path, url: str, maximum_bytes: int, expected_md5: str | None = None) -> dict:
    receipt_path = path.with_name(path.name + ".json")
    if path.exists() and receipt_path.exists():
        receipt = json.loads(receipt_path.read_text())
        if (receipt.get("source_url") == url and path.stat().st_size <= maximum_bytes
                and sha256(path) == receipt.get("sha256")
                and (expected_md5 is None or receipt.get("md5") == expected_md5)):
            return receipt
    path.parent.mkdir(parents=True, exist_ok=True)
    for attempt in range(3):
        started = time.monotonic()
        md5, digest = hashlib.md5(), hashlib.sha256()
        count = reported = 0
        tmp = path.with_name(path.name + ".part")
        try:
            with requests.get(url, stream=True, timeout=(20, 90)) as response:
                response.raise_for_status()
                length = response.headers.get("Content-Length")
                if length and int(length) > maximum_bytes:
                    raise ValueError("Source exceeds the bounded download size")
                with tmp.open("wb") as handle:
                    for chunk in response.iter_content(1024 * 1024):
                        count += len(chunk)
                        if count > maximum_bytes:
                            raise ValueError("Source exceeded the bounded download size")
                        handle.write(chunk)
                        md5.update(chunk)
                        digest.update(chunk)
                        if count - reported >= 64 * 1024 * 1024:
                            reported = count
                            print(json.dumps({"stage": "download", "file": path.name,
                                "bytes": count, "seconds": round(time.monotonic() - started, 2)}), flush=True)
            if expected_md5 is not None and md5.hexdigest() != expected_md5:
                raise ValueError("Official LibriSpeech archive MD5 mismatch")
            tmp.replace(path)
            receipt = {"file": path.name, "source_url": url, "bytes": count,
                "md5": md5.hexdigest(), "expected_md5": expected_md5,
                "sha256": digest.hexdigest(), "download_seconds": time.monotonic() - started}
            write_json(receipt_path, receipt)
            return receipt
        except (requests.RequestException, ValueError):
            if attempt == 2:
                raise
            time.sleep(2 ** attempt)
    raise AssertionError("Unreachable")


def acquire(root: Path) -> None:
    root.mkdir(parents=True, exist_ok=True)
    plan = {
        "purpose": "Fresh v3 final evaluation; no classifier outcomes inspected during acquisition",
        "librispeech_partition": "test-other", "librispeech_official_md5": LIBRI_MD5,
        "esc50_author_commit": ESC_COMMIT, "esc50_folds": list(ESC_FOLDS),
        "prefix_frames": PREFIX_FRAMES, "tail_frames": TAIL_FRAMES, "sample_rate": RATE,
        "prefix_seconds": PREFIX_FRAMES * HOP / RATE,
        "tail_seconds": TAIL_FRAMES * HOP / RATE,
        "recording_boundaries": "Reset and independently prime each source file; never score across files",
        "exposure": "Only original source-audio duration; inserted silence and padding excluded",
        "classifier_used": False,
    }
    existing = root / "plan.json"
    if existing.exists() and json.loads(existing.read_text()) != plan:
        raise ValueError("Existing evaluation plan differs; use a new output directory")
    write_json(existing, plan)
    raw = f"https://raw.githubusercontent.com/karolpiczak/ESC-50/{ESC_COMMIT}/"
    metadata = {
        "openslr_md5sum.txt": "https://www.openslr.org/resources/12/md5sum.txt",
        "ESC50_LICENSE": raw + "LICENSE", "ESC50_README.md": raw + "README.md",
        "esc50.csv": raw + "meta/esc50.csv",
    }
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        futures = [
            pool.submit(download, root / "archives" / LIBRI_ARCHIVE, LIBRI_URL, 370_000_000, LIBRI_MD5),
            pool.submit(download, root / "archives" / ESC_ARCHIVE, ESC_URL, 1_000_000_000),
        ]
        for name, url in metadata.items():
            path = root / "source_metadata" / name
            if not path.exists():
                response = requests.get(url, timeout=(20, 45))
                response.raise_for_status()
                if len(response.content) > 2_000_000:
                    raise ValueError("Unexpectedly large source metadata")
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(response.content)
        for future in concurrent.futures.as_completed(futures):
            print(json.dumps({"stage": "archive_ready", **future.result()}), flush=True)


def audio_row(path: Path, root: Path, *, source: str, identifier: str) -> dict:
    info = sf.info(path)
    if info.channels != 1 or info.frames <= 0:
        raise ValueError(f"Unexpected audio channel/sample count: {identifier}")
    samples = math.ceil(info.frames * RATE / info.samplerate)
    return {"id": identifier, "source": source, "audio_path": str(path.relative_to(root)),
        "audio_sha256": sha256(path), "source_samples": int(info.frames),
        "source_sample_rate": int(info.samplerate), "source_channels": int(info.channels),
        "source_subtype": info.subtype, "duration_seconds": info.frames / info.samplerate,
        "resampled_samples": samples, "source_audio_frames": math.ceil(samples / HOP)}


def prepare(root: Path, tts_config: Path | None) -> dict:
    started = time.monotonic()
    metadata = root / "source_metadata"
    source_rows = []
    libri_root = root / "audio" / "librispeech"
    with tarfile.open(root / "archives" / LIBRI_ARCHIVE, "r:gz") as archive:
        for member in archive:
            parts = PurePosixPath(member.name).parts
            if (not member.isfile() or ".." in parts or not parts or parts[0] != "LibriSpeech"):
                continue
            if len(parts) >= 3 and parts[1] == "test-other":
                target = libri_root.joinpath(*parts[1:])
            elif len(parts) == 2 and parts[1].endswith(".TXT"):
                target = metadata / f"LibriSpeech_{parts[1]}"
            else:
                continue
            if member.size > 10_000_000:
                raise ValueError("Unexpectedly large individual LibriSpeech member")
            if not target.exists() or target.stat().st_size != member.size:
                target.parent.mkdir(parents=True, exist_ok=True)
                with archive.extractfile(member) as source, target.open("wb") as output:
                    shutil.copyfileobj(source, output)
    transcripts = {}
    for path in sorted((libri_root / "test-other").rglob("*.trans.txt")):
        for line in path.read_text().splitlines():
            identifier, text = line.split(" ", 1)
            transcripts[identifier] = text
    exact_target = re.compile(r"\bnimmy\b", re.IGNORECASE)
    target_matches = [{"id": identifier, "transcript": text}
        for identifier, text in transcripts.items() if exact_target.search(text)]
    excluded = {row["id"] for row in target_matches}
    for path in sorted((libri_root / "test-other").rglob("*.flac")):
        identifier = path.stem
        if identifier not in transcripts:
            raise ValueError("Speech file has no official transcript")
        if identifier in excluded:
            continue
        row = audio_row(path, root, source="librispeech_test_other", identifier=identifier)
        if row["source_sample_rate"] != RATE:
            raise ValueError("LibriSpeech is expected to be original 16 kHz audio")
        row.update({"speaker_id": identifier.split("-")[0],
            "chapter_id": identifier.split("-")[1], "transcript": transcripts[identifier],
            "license": "CC-BY-4.0", "source_url": LIBRI_URL,
            "license_file": "source_metadata/LibriSpeech_LICENSE.TXT"})
        source_rows.append(row)
    actual_speakers = sorted({row["speaker_id"] for row in source_rows})
    speaker_check = {"tested": False, "reason": "No Piper voice config supplied"}
    if tts_config is not None:
        voice = json.loads(tts_config.read_text())
        training_speakers = {str(value) for value in voice["speaker_id_map"]}
        overlap = sorted(set(actual_speakers) & training_speakers)
        speaker_check = {"tested": True, "piper_config_sha256": sha256(tts_config),
            "piper_source_speaker_count": len(training_speakers),
            "test_other_speaker_count": len(actual_speakers), "overlap": overlap}
        if overlap:
            raise ValueError(f"Speech test speakers overlap the TTS voice source speakers: {overlap}")
    with (metadata / "esc50.csv").open() as handle:
        selected = [row for row in csv.DictReader(handle) if int(row["fold"]) in ESC_FOLDS]
    if len(selected) != 800:
        raise ValueError(f"Expected 800 predetermined ESC-50 fold 4/5 clips, found {len(selected)}")
    attribution = {}
    for line in (metadata / "ESC50_LICENSE").read_text().splitlines():
        match = re.match(r"^- \[([^\]]+)\]:", line)
        if match:
            attribution[match.group(1)] = line
    attribution_aliases = []
    with zipfile.ZipFile(root / "archives" / ESC_ARCHIVE) as archive:
        prefix = f"ESC-50-{ESC_COMMIT}/audio/"
        for selected_row in sorted(selected, key=lambda row: row["filename"]):
            name = selected_row["filename"]
            if Path(name).name != name:
                raise ValueError("Unexpected path in official ESC metadata")
            member = archive.getinfo(prefix + name)
            if member.file_size > 1_000_000:
                raise ValueError("ESC clip unexpectedly exceeds one MB")
            target = root / "audio" / "esc50" / name
            if not target.exists() or target.stat().st_size != member.file_size:
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(archive.read(member))
            row = audio_row(target, root, source="esc50_folds_4_5", identifier=target.stem)
            if row["source_sample_rate"] != 44100 or row["source_samples"] != 220500:
                raise ValueError("Unexpected ESC-50 five-second waveform contract")
            key = f"{selected_row['fold']}-{selected_row['src_file']}-{selected_row['take']}.ogg"
            line = attribution.get(key)
            resolved_key = key
            if line is None:
                # The author's table spells the 141683/A take "Ad". Resolve
                # only an unambiguous identical fold/Freesound source ID and
                # preserve the original attribution verbatim, with the alias.
                same_source = [candidate for candidate in attribution
                    if candidate.startswith(f"{selected_row['fold']}-{selected_row['src_file']}-")]
                if len(same_source) == 1:
                    resolved_key = same_source[0]
                    line = attribution[resolved_key]
                    attribution_aliases.append({"audio_file": name, "metadata_key": key,
                        "author_license_key": resolved_key,
                        "resolution": "Unique same fold and Freesound source ID; original license line retained"})
            if line is None:
                raise ValueError(f"Missing individual clip attribution: {key}")
            row.update({"fold": int(selected_row["fold"]), "category": selected_row["category"],
                "freesound_source_id": selected_row["src_file"], "license": "CC-BY-NC-3.0 dataset",
                "individual_attribution": line, "license_file": "source_metadata/ESC50_LICENSE",
                "author_license_key": resolved_key,
                "source_url": f"https://github.com/karolpiczak/ESC-50/blob/{ESC_COMMIT}/audio/{name}"})
            source_rows.append(row)
    source_rows.sort(key=lambda row: (row["source"], row["id"]))
    if len({(row["source"], row["id"]) for row in source_rows}) != len(source_rows):
        raise ValueError("Duplicate recording identifiers")
    write_rows(root / "audio_index.jsonl", source_rows)
    sources = {}
    for source in sorted({row["source"] for row in source_rows}):
        rows = [row for row in source_rows if row["source"] == source]
        sources[source] = {"recordings": len(rows), "source_samples": sum(row["source_samples"] for row in rows),
            "duration_seconds": sum(row["duration_seconds"] for row in rows),
            "duration_hours": sum(row["duration_seconds"] for row in rows) / 3600}
    manifest = {
        "classifier_used": False, "sources": sources,
        "source_pages": ["https://www.openslr.org/12", f"https://github.com/karolpiczak/ESC-50/tree/{ESC_COMMIT}"],
        "archives": {name: json.loads((root / "archives" / (name + ".json")).read_text())
            for name in (LIBRI_ARCHIVE, ESC_ARCHIVE)},
        "esc50_selected_folds": list(ESC_FOLDS), "esc50_commit": ESC_COMMIT,
        "esc50_attribution_aliases": attribution_aliases,
        "exact_target_transcript_scan": {"expression": exact_target.pattern,
            "official_transcripts": len(transcripts), "matches": target_matches,
            "policy": "Exclude only literal target-word matches, selected before any model outputs"},
        "test_other_speaker_ids": actual_speakers, "tts_source_speaker_overlap_check": speaker_check,
        "metadata_sha256": {str(path.relative_to(root)): sha256(path)
            for path in sorted(metadata.iterdir()) if path.is_file()},
        "audio_index_sha256": sha256(root / "audio_index.jsonl"),
        "known_limits": [
            "Separate read-speech and environmental recordings, not one natural continuous household recording",
            "No broad independent music benchmark",
            "Precomputed ACAV training features have no source IDs, so unknown source/pretraining overlap cannot be exhaustively audited",
            "No owner/phone recordings or classifier scores used in data acquisition"],
        "prepare_seconds": time.monotonic() - started,
    }
    write_json(root / "acquisition_manifest.json", manifest)
    print(json.dumps({"stage": "audio_index_ready", "sources": sources,
        "exact_target_matches": len(target_matches), "speaker_overlap": speaker_check,
        "seconds": manifest["prepare_seconds"]}), flush=True)
    return manifest


def load_pcm(root: Path, row: dict) -> np.ndarray:
    pcm, rate = sf.read(root / row["audio_path"], dtype="int16")
    if pcm.ndim != 1 or len(pcm) != row["source_samples"] or rate != row["source_sample_rate"]:
        raise ValueError("Original source waveform changed")
    if rate != RATE:
        divisor = math.gcd(rate, RATE)
        # Preserve PCM16 amplitudes. This is not normalized [-1, 1] model input.
        pcm = np.clip(np.rint(resample_poly(pcm.astype(np.float32), RATE // divisor,
            rate // divisor)), -32768, 32767).astype(np.int16)
    if len(pcm) != row["resampled_samples"]:
        raise ValueError("Resampling length does not match the declared recipe")
    return pcm


def prime(frontend: Frontend):
    frontend.reset()
    for _ in range(PREFIX_FRAMES):
        frontend.frame(np.zeros(HOP, dtype=np.int16))
    return (frontend.raw.copy(), frontend.mels.copy(), frontend.embeddings.copy())


def replay(frontend: Frontend, prefix, pcm: np.ndarray) -> np.ndarray:
    frontend.raw, frontend.mels, frontend.embeddings = [part.copy() for part in prefix]
    frontend.frames = PREFIX_FRAMES
    audio_frames = math.ceil(len(pcm) / HOP)
    padded = np.zeros((audio_frames + TAIL_FRAMES) * HOP, dtype=np.int16)
    padded[:len(pcm)] = pcm
    output = np.empty((16 + audio_frames + TAIL_FRAMES, 96), dtype=np.float32)
    output[:16] = frontend.embeddings
    for index in range(audio_frames + TAIL_FRAMES):
        embeddings, ready = frontend.frame(padded[index * HOP:(index + 1) * HOP])
        if not ready:
            raise AssertionError("Actual-audio frame was excluded by warmup")
        output[16 + index] = embeddings[-1]
    return output


def benchmark(root: Path, assets: Path) -> dict:
    rows = read_rows(root / "audio_index.jsonl")
    frontend = Frontend(assets, threads=1)
    prefix = prime(frontend)
    results = []
    for source in sorted({row["source"] for row in rows}):
        for row in [row for row in rows if row["source"] == source][:3]:
            started = time.monotonic()
            pcm = load_pcm(root, row)
            features = replay(frontend, prefix, pcm)
            elapsed = time.monotonic() - started
            results.append({"id": row["id"], "source": source,
                "source_seconds": row["duration_seconds"], "feature_seconds": elapsed,
                "processed_frames": len(features) - 16,
                "milliseconds_per_frame": elapsed * 1000 / (len(features) - 16)})
    result = {"classifier_used": False, "ort_threads_per_process": 1, "cases": results,
        "combined_real_time_factor": sum(row["feature_seconds"] for row in results) /
            sum(row["source_seconds"] for row in results)}
    write_json(root / "benchmark.json", result)
    print(json.dumps({"stage": "frontend_benchmark", **result}), flush=True)
    return result


def feature_worker(root_string: str, asset_string: str, shard: int, rows: list[dict]) -> dict:
    root, assets = Path(root_string), Path(asset_string)
    started = time.monotonic()
    frontend = Frontend(assets, threads=1)
    prefix = prime(frontend)
    directory = root / "features" / "shards"
    directory.mkdir(parents=True, exist_ok=True)
    path = directory / f"{shard:02d}.npy"
    count = sum(16 + row["source_audio_frames"] + TAIL_FRAMES for row in rows)
    output = np.lib.format.open_memmap(path, mode="w+", dtype=np.float32, shape=(count, 96))
    cursor, indexed = 0, []
    for index, row in enumerate(rows):
        pcm = load_pcm(root, row)
        value = replay(frontend, prefix, pcm)
        output[cursor:cursor + len(value)] = value
        indexed.append({**row, "shard_start": cursor, "shard_end": cursor + len(value),
            "resampled_pcm16_sha256": hashlib.sha256(pcm.astype("<i2").tobytes()).hexdigest()})
        cursor += len(value)
        if (index + 1) % 100 == 0:
            print(json.dumps({"stage": "feature_progress", "shard": shard,
                "recordings": index + 1, "total": len(rows),
                "seconds": round(time.monotonic() - started, 2)}), flush=True)
    output.flush()
    del output
    write_rows(directory / f"{shard:02d}.jsonl", indexed)
    return {"shard": shard, "recordings": len(rows), "feature_rows": cursor,
        "file": str(path.relative_to(root)), "sha256": sha256(path),
        "seconds": time.monotonic() - started}


def extract_features(root: Path, assets: Path, workers: int) -> dict:
    started = time.monotonic()
    rows = read_rows(root / "audio_index.jsonl")
    partitions = [rows[shard::workers] for shard in range(workers)]
    stats = []
    with concurrent.futures.ProcessPoolExecutor(max_workers=workers) as pool:
        futures = [pool.submit(feature_worker, str(root), str(assets), shard, partition)
            for shard, partition in enumerate(partitions)]
        for future in concurrent.futures.as_completed(futures):
            stat = future.result()
            stats.append(stat)
            print(json.dumps({"stage": "feature_shard_complete", **stat}), flush=True)
    source = {}
    for shard in range(workers):
        path = root / "features" / "shards" / f"{shard:02d}.npy"
        values = np.load(path, mmap_mode="r", allow_pickle=False)
        for row in read_rows(path.with_suffix(".jsonl")):
            source[(row["source"], row["id"])] = (values, row)
    count = sum(16 + row["source_audio_frames"] + TAIL_FRAMES for row in rows)
    path = root / "features" / "embeddings.npy"
    output = np.lib.format.open_memmap(path, mode="w+", dtype=np.float32, shape=(count, 96))
    cursor, records = 0, []
    for row in rows:
        values, original = source[(row["source"], row["id"])]
        part = values[original["shard_start"]:original["shard_end"]]
        if not np.isfinite(part).all():
            raise ValueError("Non-finite independent evaluation features")
        output[cursor:cursor + len(part)] = part
        audio_frames = row["source_audio_frames"]
        records.append({**row, "resampled_pcm16_sha256": original["resampled_pcm16_sha256"],
            "embedding_file": "features/embeddings.npy", "feature_start": cursor,
            "feature_end": cursor + len(part), "history_embedding_frames": 16,
            "priming_frames": PREFIX_FRAMES, "priming_seconds": PREFIX_FRAMES * HOP / RATE,
            "tail_frames": TAIL_FRAMES, "tail_seconds": TAIL_FRAMES * HOP / RATE,
            "final_frame_padding_samples": audio_frames * HOP - row["resampled_samples"],
            "source_window_start": 1, "source_window_end_exclusive": 1 + audio_frames,
            "all_window_end_exclusive": 1 + audio_frames + TAIL_FRAMES,
            "reset_before_recording": True})
        cursor += len(part)
    output.flush()
    del output
    if cursor != count:
        raise AssertionError("Packed feature count mismatch")
    write_rows(root / "features" / "records.jsonl", records)
    corpus = {}
    for name in sorted({row["source"] for row in records}):
        selected = [row for row in records if row["source"] == name]
        corpus[name] = {"recordings": len(selected),
            "source_duration_seconds": sum(row["duration_seconds"] for row in selected),
            "source_duration_hours": sum(row["duration_seconds"] for row in selected) / 3600,
            "inserted_priming_seconds": sum(row["priming_seconds"] for row in selected),
            "inserted_tail_seconds": sum(row["tail_seconds"] for row in selected),
            "inserted_final_frame_padding_seconds": sum(row["final_frame_padding_samples"] for row in selected) / RATE,
            "source_audio_frames": sum(row["source_audio_frames"] for row in selected)}
    result = {"classifier_used": False, "schema_version": 1,
        "feature_shape": [count, 96], "dtype": "float32", "corpora": corpus,
        "embedding_sha256": sha256(path), "records_sha256": sha256(root / "features" / "records.jsonl"),
        "acquisition_manifest_sha256": sha256(root / "acquisition_manifest.json"),
        "frontend_source_sha256": sha256(Path(__file__).with_name("frontend.py")),
        "frontend_asset_sha256": ASSET_HASHES,
        "source_resampling": "scipy.signal.resample_poly on float32 PCM16 amplitudes, rounded/clipped to signed PCM16; 44.1kHz->16kHz ratio160/441",
        "scoring_protocol": {
            "method": "Independently primed streaming trials, not uninterrupted natural audio",
            "window": "For each recording slice, slide16 embeddings. Exclude window index0 (priming-only); score indices1 through all_window_end_exclusive-1. Never cross feature_start/end boundaries.",
            "source_vs_tail": "Indices[source_window_start,source_window_end_exclusive) align with source audio. Remaining6 windows are artificial tail; report tail events separately.",
            "exposure": "Only duration_seconds from the original recording; no priming, tail or padding counted as real exposure",
            "runtime_matching": "80ms hops, 2.08s zero priming; strict score>operating threshold; reset cooldown per recording; report32-frame cooldown if matching Android2.5s",
            "model_outputs": "Not read or generated by this script"},
        "source_warmup_discarded_seconds": 0,
        "workers": workers, "ort_threads_per_worker": 1, "shards": sorted(stats, key=lambda row: row["shard"]),
        "feature_seconds": time.monotonic() - started,
    }
    write_json(root / "features" / "manifest.json", result)
    print(json.dumps({"stage": "independent_features_ready", "shape": result["feature_shape"],
        "corpora": corpus, "seconds": result["feature_seconds"],
        "embedding_sha256": result["embedding_sha256"], "classifier_used": False}), flush=True)
    return result


def verify_features(root: Path, assets: Path) -> dict:
    """Validate packing/boundaries against direct streaming, without a classifier."""
    manifest = json.loads((root / "features" / "manifest.json").read_text())
    acquisition = json.loads((root / "acquisition_manifest.json").read_text())
    records = read_rows(root / "features" / "records.jsonl")
    path = root / "features" / "embeddings.npy"
    values = np.load(path, mmap_mode="r", allow_pickle=False)
    if sha256(path) != manifest["embedding_sha256"]:
        raise ValueError("Packed embedding hash mismatch")
    if sha256(root / "features" / "records.jsonl") != manifest["records_sha256"]:
        raise ValueError("Packed recording-index hash mismatch")
    if values.shape != tuple(manifest["feature_shape"]) or values.dtype != np.float32:
        raise ValueError("Packed embedding shape or dtype mismatch")
    cursor = 0
    for row in records:
        if row["feature_start"] != cursor:
            raise ValueError("Packed recording boundaries overlap or contain a gap")
        expected = 16 + row["source_audio_frames"] + TAIL_FRAMES
        if row["feature_end"] - row["feature_start"] != expected:
            raise ValueError("Recording embedding count does not match its PCM duration")
        if row["source_window_start"] != 1 or row["all_window_end_exclusive"] != expected - 15:
            raise ValueError("Source/priming window indexes are off by one")
        if sha256(root / row["audio_path"]) != row["audio_sha256"]:
            raise ValueError("Original audio changed after indexing")
        cursor = row["feature_end"]
    if cursor != len(values) or not np.isfinite(values).all():
        raise ValueError("Incomplete or non-finite packed embeddings")
    for source, summary in acquisition["sources"].items():
        selected = [row for row in records if row["source"] == source]
        if len(selected) != summary["recordings"] or not math.isclose(
                sum(row["duration_seconds"] for row in selected), summary["duration_seconds"], abs_tol=1e-6):
            raise ValueError("Real-audio exposure changed during feature generation")
    frontend = Frontend(assets, threads=1)
    parity = []
    for source in sorted(acquisition["sources"]):
        selected = [row for row in records if row["source"] == source]
        for row in [selected[0], selected[-1]]:
            frontend.reset()
            for _ in range(PREFIX_FRAMES):
                frontend.frame(np.zeros(HOP, dtype=np.int16))
            pcm = load_pcm(root, row)
            padded = np.zeros((row["source_audio_frames"] + TAIL_FRAMES) * HOP, dtype=np.int16)
            padded[:len(pcm)] = pcm
            sequence = values[row["feature_start"]:row["feature_end"]]
            error = float(np.max(np.abs(sequence[:16] - frontend.embeddings)))
            for frame in range(len(padded) // HOP):
                expected, ready = frontend.frame(padded[frame * HOP:(frame + 1) * HOP])
                if not ready:
                    raise ValueError("A source frame was not eligible after priming")
                actual = sequence[frame + 1:frame + 17]
                error = max(error, float(np.max(np.abs(actual - expected))))
            if error > 1e-6:
                raise ValueError(f"Packed features differ from direct streaming by {error}")
            parity.append({"id": row["id"], "source": source,
                "streaming_frames": len(padded) // HOP, "maximum_absolute_error": error})
    result = {"status": "PASS", "classifier_used": False, "recordings": len(records),
        "checks": ["All source audio and packed feature/index hashes match",
            "Every recording has complete, disjoint feature offsets and the declared source/tail windows",
            "Float32 shape and finite-value checks pass",
            "All real-audio hours retained; inserted context excluded from source exposure",
            "Four boundary recordings match direct frozen-frontend streaming at every frame"],
        "streaming_parity": parity, "embedding_sha256": manifest["embedding_sha256"]}
    write_json(root / "verification.json", result)
    print(json.dumps({"stage": "independent_evaluation_verified", **result}), flush=True)
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--assets-dir", type=Path,
        default=Path(__file__).resolve().parents[2] / "apps/mobile/android/app/src/main/assets")
    parser.add_argument("--tts-config", type=Path)
    parser.add_argument("--workers", type=int, default=6)
    parser.add_argument("--stage", choices=["all", "acquire", "prepare", "benchmark", "features", "verify"], default="all")
    args = parser.parse_args()
    if not 1 <= args.workers <= 6:
        raise ValueError("Use one through six CPU workers")
    if args.stage in {"all", "acquire"}:
        acquire(args.output)
    if args.stage in {"all", "prepare"}:
        prepare(args.output, args.tts_config)
    if args.stage in {"all", "benchmark"}:
        benchmark(args.output, args.assets_dir)
    if args.stage in {"all", "features"}:
        extract_features(args.output, args.assets_dir, args.workers)
    if args.stage in {"all", "verify"}:
        verify_features(args.output, args.assets_dir)


if __name__ == "__main__":
    main()
