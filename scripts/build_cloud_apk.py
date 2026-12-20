#!/usr/bin/env python3
"""Build a cloud-configured debug APK; only public configuration enters Dart."""
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
MOBILE = ROOT / "apps/mobile"


def https_url(name):
    value = os.environ.get(name, "").strip().rstrip("/")
    parsed = urlsplit(value)
    if (parsed.scheme != "https" or not parsed.hostname or parsed.username or parsed.password
            or parsed.query or parsed.fragment or parsed.path not in {"", "/"}):
        raise SystemExit(f"{name} must be an HTTPS origin, without credentials or path")
    return value


def public_key():
    key = os.environ.get("SUPABASE_ANON_KEY", "").strip()
    if re.fullmatch(r"sb_publishable_[A-Za-z0-9_-]+", key):
        return key
    try:
        parts = key.split(".")
        assert len(parts) == 3
        raw = parts[1] + "=" * (-len(parts[1]) % 4)
        if json.loads(base64.urlsafe_b64decode(raw)).get("role") == "anon":
            return key
    except (ValueError, AssertionError, TypeError, UnicodeDecodeError):
        pass
    raise SystemExit("SUPABASE_ANON_KEY must be a publishable or legacy anon key; never service_role")


def run(*args):
    subprocess.run(args, cwd=MOBILE, check=True)


def main():
    public = {"NIMMY_AI_BASE_URL": https_url("NIMMY_AI_BASE_URL"),
              "SUPABASE_URL": https_url("SUPABASE_URL"), "SUPABASE_ANON_KEY": public_key(),
              "NIMMY_TIMEZONE": "Asia/Kolkata", "NIMMY_VOICE_TRANSPORT": "device"}
    version = json.loads(subprocess.check_output(["flutter", "--version", "--machine"], text=True))
    if version.get("frameworkVersion") != "3.47.2" or version.get("frameworkRevision") != "d3b14c876900e553bc736ca19295fc09e3853e8e":
        raise SystemExit("Use the Flutter SDK version and revision pinned in android-primary.yml")
    java = subprocess.run(["java", "-version"], capture_output=True, text=True, check=True)
    if not re.search(r'version "17(?:[.\"]|$)', java.stderr):
        raise SystemExit("Use Java 17")
    run("flutter", "--suppress-analytics", "pub", "get", "--enforce-lockfile")
    run("git", "diff", "--exit-code", "--", "pubspec.lock")
    run("flutter", "--suppress-analytics", "analyze", "--no-pub")
    run("python3", "android/tools/verify_wake_runtime.py")
    run("flutter", "--suppress-analytics", "test", "--no-pub")
    with tempfile.TemporaryDirectory(prefix="nimmy-public-config-") as tmp:
        path = Path(tmp) / "public.json"
        path.write_text(json.dumps(public), encoding="utf-8")
        path.chmod(0o600)
        run("flutter", "--suppress-analytics", "build", "apk", "--debug", "--no-pub", f"--dart-define-from-file={path}")
    apk = MOBILE / "build/app/outputs/flutter-apk/app-debug.apk"
    with apk.open("rb") as file:
        checksum = hashlib.file_digest(file, "sha256").hexdigest()
    print(f"APK: {apk}\nSHA256: {checksum}")


if __name__ == "__main__":
    main()
