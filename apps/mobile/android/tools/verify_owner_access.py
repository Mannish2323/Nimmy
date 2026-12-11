#!/usr/bin/env python3
"""Test the production native owner admission policy using an existing JDK; no downloads."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def main():
    java, javac = shutil.which("java"), shutil.which("javac")
    compiler = [javac] if javac else None
    if java and compiler is None:
        try:
            probe = subprocess.run([java, "--describe-module", "jdk.compiler"],
                                   capture_output=True, timeout=10, check=False)
            if probe.returncode == 0:
                compiler = [java, "--module", "jdk.compiler/com.sun.tools.javac.Main"]
        except (OSError, subprocess.TimeoutExpired):
            pass
    if java is None or compiler is None:
        print("FAIL: existing JDK compiler/java required; owner admission policy tests NOT RUN.", file=sys.stderr)
        return 2
    android = Path(__file__).resolve().parents[1]
    sources = [
        android / "app/src/main/java/ai/nimmy/nimmy/security/OwnerAccessPolicy.java",
        android / "host-tests/OwnerAccessPolicyHostTest.java",
    ]
    if not all(path.is_file() for path in sources):
        print("FAIL: owner admission policy source/test missing.", file=sys.stderr)
        return 2
    try:
        with tempfile.TemporaryDirectory(prefix="nimmy-owner-policy-") as output:
            print("Compiling production owner admission policy with --release 17.", flush=True)
            subprocess.run([*compiler, "--release", "17", "-Xlint:all", "-Werror", "-d", output,
                            *(str(path) for path in sources)], check=True, timeout=30)
            subprocess.run([java, "-ea", "-Xmx64m", "-cp", output, "OwnerAccessPolicyHostTest"],
                           check=True, timeout=30)
    except (OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print(f"FAIL: owner admission policy compilation/execution ({type(error).__name__}).", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
