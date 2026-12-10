#!/usr/bin/env python3
"""Compile production Java and run real CPU ONNX/generation tests without Android SDK.

Only pinned public Maven artifacts are downloaded. No audio, model, or test data is
uploaded. Android microphone/foreground-service behavior still requires a device.
"""
from __future__ import annotations

import argparse
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile
import urllib.request


ARTIFACTS = {
    "ecj-3.41.0.jar": ("org/eclipse/jdt/ecj/3.41.0/ecj-3.41.0.jar", "47bda183cd94a8bdb704f5b35690224f75b7d2fb563c8b8f9bbcfab987c3029b"),
    "onnxruntime-1.21.0.jar": ("com/microsoft/onnxruntime/onnxruntime/1.21.0/onnxruntime-1.21.0.jar", "5b57b8c6303303f8d8cbed7f787f31611718b746ab2fa45c888c9df153f1b3c2"),
    "json-20240303.jar": ("org/json/json/20240303/json-20240303.jar", "3cf6cd6892e32e2b4c1c39e0f52f5248a2f5b37646fdfbb79a66b46b618414ed"),
}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=Path(tempfile.gettempdir()) / "nimmy-wake-host-tools")
    parser.add_argument("--assets", type=Path)
    parser.add_argument("--gates-only", action="store_true")
    parser.add_argument("--inspect-rejected-candidate", action="store_true", help="Offline numerical inspection only; never an acceptance result")
    args = parser.parse_args()
    android = Path(__file__).resolve().parents[1]
    assets = args.assets or android / "app/src/main/assets"
    args.cache.mkdir(parents=True, exist_ok=True)
    for name, (path, expected) in ARTIFACTS.items():
        destination = args.cache / name
        if not destination.exists():
            temporary = destination.with_suffix(".download")
            with urllib.request.urlopen("https://repo.maven.apache.org/maven2/" + path, timeout=45) as response, temporary.open("wb") as output:
                while chunk := response.read(1024 * 1024):
                    output.write(chunk)
            temporary.replace(destination)
        actual = hashlib.sha256(destination.read_bytes()).hexdigest()
        if actual != expected:
            raise RuntimeError(f"Pinned dependency checksum mismatch: {name}")
    environment = dict(os.environ, ORT_DISABLE_TELEMETRY="1")
    with tempfile.TemporaryDirectory(prefix="nimmy-wake-classes-") as directory:
        jars = os.pathsep.join(str(args.cache / name) for name in ARTIFACTS if not name.startswith("ecj-"))
        sources = sorted((android / "app/src/main/java/ai/nimmy/nimmy/wake").glob("*.java"))
        sources.append(android / "host-tests/WakeRuntimeHostTest.java")
        subprocess.run(["java", "-jar", str(args.cache / "ecj-3.41.0.jar"), "-17", "-nowarn", "-cp", jars,
                        "-d", directory, *(str(path) for path in sources)], check=True, env=environment)
        command = ["java", "-cp", directory + os.pathsep + jars, "WakeRuntimeHostTest"]
        if not args.gates_only:
            command.append(str(assets.resolve()))
            if args.inspect_rejected_candidate:
                command.append("--inspect-rejected-candidate")
        subprocess.run(command, check=True, env=environment)


if __name__ == "__main__":
    main()
