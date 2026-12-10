#!/usr/bin/env python3
"""Acquire the explicitly licensed public synthetic voice, checking all hashes."""
import argparse
import json
from pathlib import Path

import requests

# No inference runtime is imported by the acquisition utility.
import hashlib

REVISION = "3aa81dc90fa03bbac332095ba85e1f705d495d13"
BASE = f"https://huggingface.co/rhasspy/piper-voices/resolve/{REVISION}/en/en_US/libritts_r/medium/"
FILES = {
    "en_US-libritts_r-medium.onnx": "10bb85e071d616fcf4071f369f1799d0491492ab3c5d552ec19fb548fac13195",
    "en_US-libritts_r-medium.onnx.json": "b471dc60d2d8335e819c393d196d6fbf792817f40051257b269878505bc9afb3",
    "MODEL_CARD": "0ccde6927e5bb4d743f4ea39618a9387ba18cca3351220a8a9cfdbc68b30fcb9",
}


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    result = {"revision": REVISION, "source": BASE, "files": {},
              "model_card_dataset_license": "CC BY 4.0",
              "model_card_dataset": "LibriTTS-R train-clean-360",
              "voice": "Piper en_US-libritts_r-medium, 904 speakers, 22050Hz"}
    for filename, expected in FILES.items():
        destination = args.output / filename
        if not destination.exists():
            temporary = destination.with_suffix(destination.suffix + ".tmp")
            with requests.get(BASE + filename, stream=True, timeout=90) as response:
                response.raise_for_status()
                with temporary.open("wb") as stream:
                    for chunk in response.iter_content(1024 * 1024):
                        stream.write(chunk)
            if digest(temporary) != expected:
                temporary.unlink()
                raise ValueError(f"Downloaded voice checksum mismatch: {filename}")
            temporary.replace(destination)
        actual = digest(destination)
        if actual != expected:
            raise ValueError(f"Existing voice checksum mismatch: {filename}")
        result["files"][filename] = {"sha256": actual, "bytes": destination.stat().st_size}
        print(json.dumps({"verified": filename, **result["files"][filename]}), flush=True)
    (args.output / "voice_manifest.json").write_text(json.dumps(result, indent=2) + "\n")


if __name__ == "__main__":
    main()
