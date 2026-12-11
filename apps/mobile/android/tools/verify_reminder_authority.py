#!/usr/bin/env python3
"""Compile and test the production reminder registry with a local JDK 17+.

Uses only the existing JDK compiler/java and Python's standard library. No installation, network,
download, Android SDK, Gradle or Flutter is used. A missing compiler is a failed
verification, never a skipped or passing test. Android delivery still needs its
own build and device checks.
"""
from __future__ import annotations

from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def main() -> int:
    javac = shutil.which("javac")
    java = shutil.which("java")
    compiler = [javac] if javac else None
    if java and compiler is None:
        # Some environments contain the real JDK compiler module without its
        # small javac launcher. This invokes that same local compiler; no jar
        # download, substitute parser, or skipped compilation is allowed.
        try:
            module = subprocess.run(
                [java, "--describe-module", "jdk.compiler"],
                capture_output=True,
                text=True,
                timeout=10,
                check=False,
            )
            if module.returncode == 0:
                compiler = [java, "--module", "jdk.compiler/com.sun.tools.javac.Main"]
        except (OSError, subprocess.TimeoutExpired):
            pass
    missing = [name for name, value in (("JDK compiler (javac/jdk.compiler)", compiler), ("java", java)) if value is None]
    if missing:
        print(
            "FAIL: a local JDK 17+ is required; missing " + ", ".join(missing) + ". "
            "Reminder authority compilation and tests NOT RUN. No dependencies were installed or downloaded.",
            file=sys.stderr,
        )
        return 2

    android = Path(__file__).resolve().parents[1]
    sources = [
        android / "app/src/main/java/ai/nimmy/nimmy/reminders/ReminderAuthority.java",
        android / "host-tests/ReminderAuthorityHostTest.java",
    ]
    for source in sources:
        if not source.is_file():
            print(f"FAIL: required source is missing: {source}", file=sys.stderr)
            return 2

    try:
        with tempfile.TemporaryDirectory(prefix="nimmy-reminder-authority-") as classes:
            print("Compiling production ReminderAuthority and host tests with the local JDK compiler (--release 17).", flush=True)
            subprocess.run(
                [*compiler, "--release", "17", "-Xlint:all", "-Werror", "-d", classes, *(str(source) for source in sources)],
                check=True,
                timeout=30,
            )
            subprocess.run(
                [java, "-ea", "-Xmx128m", "-cp", classes, "ReminderAuthorityHostTest"],
                check=True,
                timeout=30,
            )
    except subprocess.TimeoutExpired:
        print("FAIL: reminder authority compilation or execution exceeded its 30-second bound.", file=sys.stderr)
        return 1
    except subprocess.CalledProcessError as error:
        print(f"FAIL: reminder authority compiler/test process exited with code {error.returncode}.", file=sys.stderr)
        return 1
    except OSError as error:
        print(f"FAIL: local Java tooling could not be started ({type(error).__name__}).", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
