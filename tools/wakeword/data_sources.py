#!/usr/bin/env python3
"""Acquire reproducible openWakeWord negative features without the 17 GB download.

The source dataset is CC-BY-NC-SA-4.0. Its upstream full-file training hash is
provenance metadata, NOT a verified hash of this range-sampled download. Each
downloaded range and each resulting local NPY file is hashed separately. The
continuous validation file is downloaded in full and its upstream hash checked.

Example:
    python tools/wakeword/data_sources.py --output /path/to/negative_data
    python tools/wakeword/data_sources.py --output /path/to/negative_data --verify

Requires numpy and requests. No raw recordings or credentials are used.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import io
import json
import math
from pathlib import Path
import re
import time
from typing import Any

import numpy as np
import requests


DATASET = "davidscripka/openwakeword_features"
REVISION = "985bf1b47e7f19c07741af82bfe32d5a9dc56096"
LICENSE = "CC-BY-NC-SA-4.0"
TRAIN_NAME = "openwakeword_features_ACAV100M_2000_hrs_16bit.npy"
TRAIN_SIZE = 17_280_000_128
TRAIN_SHA256 = "721a66d0682c65a1b5c1da0aa109409cede1d20e28b15235c344b000cbb7654f"
TRAIN_SHAPE = (5_625_000, 16, 96)
VALIDATION_NAME = "validation_set_features.npy"
VALIDATION_SIZE = 184_836_608
VALIDATION_SHA256 = "a56a8a0f8e0efb91900acc6de4c0cdf4c564842e8475a7d49b36c039e17a690f"
SEED = 20261210


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def write_json(path: Path, value: Any) -> None:
    temporary = path.with_name(path.name + ".tmp")
    temporary.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n")
    temporary.replace(path)


def fetch_range(url: str, start: int, end: int, total: int) -> bytes:
    """Read only an exact requested range; reject a full-file HTTP 200 response."""
    size = end - start + 1
    for attempt in range(5):
        try:
            with requests.get(
                url,
                headers={"Range": f"bytes={start}-{end}", "Accept-Encoding": "identity"},
                stream=True,
                timeout=(15, 60),
            ) as response:
                response.raise_for_status()
                expected = f"bytes {start}-{end}/{total}"
                if response.status_code != 206 or response.headers.get("Content-Range") != expected:
                    raise ValueError(
                        f"Range mismatch: HTTP {response.status_code}, "
                        f"Content-Range={response.headers.get('Content-Range')!r}; expected {expected!r}"
                    )
                data = bytearray()
                for chunk in response.iter_content(256 * 1024):
                    if len(data) + len(chunk) > size:
                        raise ValueError("Server returned more bytes than the requested range")
                    data.extend(chunk)
                if len(data) != size:
                    raise ValueError(f"Truncated range: {len(data)} / {size} bytes")
                return bytes(data)
        except (requests.RequestException, ValueError):
            if attempt == 4:
                raise
            time.sleep(min(2 ** attempt, 8))
    raise AssertionError("Unreachable retry state")


def source_header(url: str) -> tuple[int, np.dtype]:
    header = fetch_range(url, 0, 127, TRAIN_SIZE)
    stream = io.BytesIO(header)
    version = np.lib.format.read_magic(stream)
    if version != (1, 0):
        raise ValueError(f"Unexpected source NPY version: {version}")
    shape, fortran, dtype = np.lib.format.read_array_header_1_0(stream)
    if shape != TRAIN_SHAPE or fortran or dtype != np.dtype("<f2"):
        raise ValueError(f"Unexpected source array contract: {shape}, {fortran}, {dtype}")
    offset = stream.tell()
    if offset + math.prod(shape) * dtype.itemsize != TRAIN_SIZE:
        raise ValueError("Source header and expected file size disagree")
    return offset, dtype


def plan_blocks(counts: dict[str, int], block_rows: int, seed: int) -> list[dict[str, Any]]:
    if block_rows <= 0 or any(count <= 0 for count in counts.values()):
        raise ValueError("Counts and block size must be positive")
    required = sum(math.ceil(count / block_rows) for count in counts.values())
    available = TRAIN_SHAPE[0] // block_rows
    if required > available:
        raise ValueError("Requested more source-disjoint blocks than the corpus contains")
    # Entire unique source blocks are assigned to one split. Even partially used
    # final blocks are never reused by another split.
    ids = iter(np.random.default_rng(seed).choice(available, required, replace=False).tolist())
    plan = []
    for split, count in counts.items():
        target_start = 0
        while target_start < count:
            length = min(block_rows, count - target_start)
            source_start = next(ids) * block_rows
            plan.append({
                "split": split,
                "source_row_start": source_start,
                "source_row_end_exclusive": source_start + length,
                "target_row_start": target_start,
                "target_row_end_exclusive": target_start + length,
            })
            target_start += length
    verify_plan(plan, counts)
    return plan


def verify_plan(plan: list[dict[str, Any]], counts: dict[str, int]) -> None:
    intervals = sorted((p["source_row_start"], p["source_row_end_exclusive"]) for p in plan)
    for index, (start, end) in enumerate(intervals):
        if not 0 <= start < end <= TRAIN_SHAPE[0]:
            raise ValueError("Source row outside the corpus")
        if index and intervals[index - 1][1] > start:
            raise ValueError("Overlapping source rows, including across evaluation splits")
    for split, count in counts.items():
        blocks = sorted((p for p in plan if p["split"] == split), key=lambda p: p["target_row_start"])
        cursor = 0
        for block in blocks:
            if block["target_row_start"] != cursor:
                raise ValueError(f"Gap or overlap in {split} output rows")
            cursor = block["target_row_end_exclusive"]
            if cursor - block["target_row_start"] != block["source_row_end_exclusive"] - block["source_row_start"]:
                raise ValueError("Source and destination row counts differ")
        if cursor != count:
            raise ValueError(f"Wrong {split} row count: {cursor} / {count}")


def acquire_block(block: dict[str, Any], url: str, header_bytes: int, cache: Path) -> dict[str, Any]:
    row_bytes = 16 * 96 * 2
    start = header_bytes + block["source_row_start"] * row_bytes
    end = header_bytes + block["source_row_end_exclusive"] * row_bytes - 1
    path = cache / f"{block['source_row_start']}-{block['source_row_end_exclusive']}.bin"
    receipt = path.with_suffix(".json")
    if path.exists() and receipt.exists():
        metadata = json.loads(receipt.read_text())
        if metadata.get("source_url") == url and path.stat().st_size == end - start + 1 and sha256(path) == metadata.get("sha256"):
            return {**block, **metadata, "cache_file": path.name}
    data = fetch_range(url, start, end, TRAIN_SIZE)
    values = np.frombuffer(data, dtype="<f2")
    if not np.isfinite(values).all():
        raise ValueError(f"Non-finite source values in source rows {block['source_row_start']}")
    temporary = path.with_suffix(".tmp")
    temporary.write_bytes(data)
    temporary.replace(path)
    metadata = {
        "source_url": url, "byte_start": start, "byte_end_inclusive": end,
        "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest(),
    }
    write_json(receipt, metadata)
    return {**block, **metadata, "cache_file": path.name}


def acquire_validation(url: str, output: Path) -> dict[str, Any]:
    path = output / VALIDATION_NAME
    if not (path.exists() and path.stat().st_size == VALIDATION_SIZE and sha256(path) == VALIDATION_SHA256):
        temporary = path.with_suffix(".download")
        for attempt in range(5):
            try:
                with requests.get(url, stream=True, timeout=(15, 60), headers={"Accept-Encoding": "identity"}) as response:
                    response.raise_for_status()
                    if response.status_code != 200:
                        raise ValueError(f"Expected complete validation response, received {response.status_code}")
                    received = 0
                    with temporary.open("wb") as handle:
                        for chunk in response.iter_content(1024 * 1024):
                            received += len(chunk)
                            if received > VALIDATION_SIZE:
                                raise ValueError("Validation response exceeded expected full file size")
                            handle.write(chunk)
                    if received != VALIDATION_SIZE or sha256(temporary) != VALIDATION_SHA256:
                        raise ValueError("Validation full-file size or SHA-256 mismatch")
                temporary.replace(path)
                break
            except (requests.RequestException, ValueError):
                if attempt == 4:
                    raise
                time.sleep(min(2 ** attempt, 8))
    array = np.load(path, mmap_mode="r", allow_pickle=False)
    if array.ndim != 2 or array.shape[1] != 96 or array.dtype != np.float32 or not np.isfinite(array).all():
        raise ValueError(f"Unexpected continuous validation features: {array.shape}, {array.dtype}")
    return {
        "file": path.name, "source_url": url, "sha256": sha256(path),
        "upstream_sha256_fully_verified": True, "bytes": path.stat().st_size,
        "shape": list(array.shape), "dtype": str(array.dtype),
        "frame_hop_seconds": 0.08, "frame_duration_hours": array.shape[0] * 0.08 / 3600,
        "role": "untouched_final_continuous_negative_evaluation_only",
    }


def verify_outputs(output: Path) -> dict[str, Any]:
    manifest = json.loads((output / "manifest.json").read_text())
    verify_plan(manifest["blocks"], manifest["counts"])
    checked = []
    for split, details in manifest["arrays"].items():
        path = output / details["file"]
        array = np.load(path, mmap_mode="r", allow_pickle=False)
        if array.shape != (manifest["counts"][split], 16, 96) or array.dtype != np.float16:
            raise ValueError(f"Wrong shape/dtype for {split}")
        if sha256(path) != details["sha256"] or not np.isfinite(array).all():
            raise ValueError(f"Hash or finite-value validation failed for {split}")
        # Independent reconstruction check: every output row matches its cached
        # HTTP range bytes, in addition to source-range non-overlap.
        for block in (p for p in manifest["blocks"] if p["split"] == split):
            cache_file = output / "range_cache" / block["cache_file"]
            if sha256(cache_file) != block["sha256"]:
                raise ValueError("Cached range hash mismatch")
            source = np.fromfile(cache_file, dtype="<f2").reshape(-1, 16, 96)
            target = array[block["target_row_start"]:block["target_row_end_exclusive"]]
            if not np.array_equal(source, target):
                raise ValueError(f"Output differs from original sampled range for {split}")
        checked.append(split)
    validation = manifest["continuous_validation"]
    if sha256(output / validation["file"]) != VALIDATION_SHA256:
        raise ValueError("Independent continuous validation SHA-256 mismatch")
    result = {
        "status": "PASS", "checks": [
            "source row ranges do not overlap within or across splits",
            "destination rows are complete and contiguous",
            "array shapes, float16 dtype, finite values and local hashes match",
            "every assembled output row matches the downloaded source range",
            "full continuous validation file matches upstream SHA-256",
        ],
        "splits_checked": checked, "counts": manifest["counts"],
        "continuous_validation_hours": validation["frame_duration_hours"],
    }
    write_json(output / "verification.json", result)
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=Path(".wakeword-data/negative_data"))
    parser.add_argument("--train-rows", type=int, default=64_000)
    parser.add_argument("--calibration-rows", type=int, default=8_000)
    parser.add_argument("--test-rows", type=int, default=8_000)
    parser.add_argument("--block-rows", type=int, default=1024)
    parser.add_argument("--seed", type=int, default=SEED)
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--revision", default=REVISION)
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    if args.verify:
        print(json.dumps(verify_outputs(args.output), indent=2), flush=True)
        return
    if not re.fullmatch(r"[0-9a-f]{40}", args.revision):
        raise ValueError("A pinned 40-character source commit is required")
    if not 1 <= args.workers <= 8:
        raise ValueError("Use between one and eight download workers")
    started = time.monotonic()
    args.output.mkdir(parents=True, exist_ok=True)
    cache = args.output / "range_cache"
    cache.mkdir(exist_ok=True)
    counts = {"train": args.train_rows, "calibration": args.calibration_rows, "test": args.test_rows}
    base = f"https://huggingface.co/datasets/{DATASET}/resolve/{args.revision}/"
    url = base + TRAIN_NAME
    header_bytes, dtype = source_header(url)
    plan = plan_blocks(counts, args.block_rows, args.seed)
    print(json.dumps({"stage": "plan", "counts": counts, "blocks": len(plan), "seed": args.seed, "revision": args.revision}), flush=True)
    blocks = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as pool:
        validation_future = pool.submit(acquire_validation, base + VALIDATION_NAME, args.output)
        jobs = [pool.submit(acquire_block, block, url, header_bytes, cache) for block in plan]
        for future in concurrent.futures.as_completed(jobs):
            blocks.append(future.result())
            if len(blocks) % 8 == 0 or len(blocks) == len(plan):
                print(json.dumps({"stage": "ranges", "completed": len(blocks), "total": len(plan), "elapsed_seconds": round(time.monotonic() - started, 1)}), flush=True)
        validation = validation_future.result()
    blocks.sort(key=lambda p: (list(counts).index(p["split"]), p["target_row_start"]))
    arrays = {}
    for split, count in counts.items():
        target = args.output / f"acav_{split}.npy"
        temporary = target.with_suffix(".tmp.npy")
        output = np.lib.format.open_memmap(temporary, mode="w+", dtype=dtype, shape=(count, 16, 96))
        for block in (p for p in blocks if p["split"] == split):
            values = np.fromfile(cache / block["cache_file"], dtype=dtype).reshape(-1, 16, 96)
            output[block["target_row_start"]:block["target_row_end_exclusive"]] = values
        output.flush()
        del output
        temporary.replace(target)
        arrays[split] = {"file": target.name, "shape": [count, 16, 96], "dtype": "float16", "bytes": target.stat().st_size, "sha256": sha256(target)}
    manifest = {
        "schema_version": 1, "license": LICENSE,
        "dataset_card": f"https://huggingface.co/datasets/{DATASET}/blob/{args.revision}/README.md",
        "dataset_revision": args.revision, "seed": args.seed, "block_rows": args.block_rows,
        "source": {"url": url, "shape": list(TRAIN_SHAPE), "dtype": "float16", "header_bytes": header_bytes,
                   "full_file_bytes": TRAIN_SIZE, "upstream_full_file_sha256": TRAIN_SHA256,
                   "upstream_full_file_sha256_verified": False,
                   "verification_note": "Training corpus is sampled over HTTPS. Only downloaded ranges and local outputs were fully hashed; the 17.28 GB full training file was not downloaded."},
        "counts": counts, "arrays": arrays, "blocks": blocks, "continuous_validation": validation,
        "sampling_limitations": "Source rows are disjoint, but underlying speaker identities and source recordings are unavailable; speaker/recording independence within ACAV cannot be asserted.",
        "elapsed_seconds": round(time.monotonic() - started, 3),
    }
    write_json(args.output / "manifest.json", manifest)
    result = verify_outputs(args.output)
    print(json.dumps({"stage": "complete", "elapsed_seconds": manifest["elapsed_seconds"], **result}, indent=2), flush=True)


if __name__ == "__main__":
    main()
