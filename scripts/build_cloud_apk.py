#!/usr/bin/env python3
"""Build a cloud-configured debug APK; only public configuration enters Dart."""
import argparse
import base64
import binascii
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
    try:
        parsed = urlsplit(value)
        valid_port = parsed.port is None or 1 <= parsed.port <= 65535
        hostname = parsed.hostname or ""
    except ValueError:
        raise SystemExit(f"{name} must be a valid HTTPS origin") from None
    if (parsed.scheme != "https" or not hostname or parsed.username or parsed.password
            or parsed.query or parsed.fragment or parsed.path not in {"", "/"}
            or not valid_port or not re.fullmatch(r"[A-Za-z0-9.-]+", hostname)
            or any(c.isspace() or ord(c) < 32 for c in value)):
        raise SystemExit(f"{name} must be an HTTPS origin, without credentials or path")
    return value


def public_key():
    key = os.environ.get("SUPABASE_ANON_KEY", "").strip()
    if re.fullmatch(r"sb_publishable_[A-Za-z0-9_-]+", key):
        return key
    try:
        parts = key.split(".")
        if len(parts) != 3 or not all(re.fullmatch(r"[A-Za-z0-9_-]+", p) for p in parts):
            raise ValueError("Invalid public key format")
        raw = parts[1] + "=" * (-len(parts[1]) % 4)
        claims = json.loads(base64.urlsafe_b64decode(raw))
        # Classification only, not JWT verification. Live Auth checks are separate.
        if isinstance(claims, dict) and claims.get("role") == "anon":
            return key
    except (ValueError, binascii.Error, TypeError, UnicodeDecodeError):
        pass
    raise SystemExit("SUPABASE_ANON_KEY must be a publishable or legacy anon key; never service_role")


def run(*args):
    subprocess.run(args, cwd=MOBILE, check=True)


def public_configuration(*, full_voice=False):
    """Select known public fields; never serialize the process environment."""
    return {
        "NIMMY_AI_BASE_URL": https_url("NIMMY_AI_BASE_URL"),
        "SUPABASE_URL": https_url("SUPABASE_URL"),
        "SUPABASE_ANON_KEY": public_key(),
        "NIMMY_AI_GATEWAY_MODE": "full" if full_voice else "chat_only",
        "NIMMY_TIMEZONE": "Asia/Kolkata",
        "NIMMY_VOICE_TRANSPORT": "device",
    }


def write_public_configuration(path, public):
    """Create the selected public Dart defines without replacing existing files."""
    # Exclusive creation avoids accidentally following a symlink in a shared
    # build directory. Server credentials are never read by this writer.
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(descriptor, "w", encoding="utf-8") as output:
        json.dump(public, output, sort_keys=True)
        output.write("\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--full-voice", action="store_true",
                        help="Use the full authenticated AI Brain for realtime calls")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check-config", action="store_true",
                      help="Validate public configuration without building or making requests")
    mode.add_argument("--write-config", type=Path, metavar="PATH",
                      help="Write validated public Dart defines for the verified CI build; no requests")
    args = parser.parse_args()
    public = public_configuration(full_voice=args.full_voice)
    gateway = public["NIMMY_AI_GATEWAY_MODE"]
    if args.check_config:
        print(f"Cloud build configuration valid: {gateway}; public values only.")
        return
    if args.write_config is not None:
        write_public_configuration(args.write_config, public)
        print(f"Cloud build configuration prepared: {gateway}; public values only.")
        return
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
        write_public_configuration(path, public)
        run("flutter", "--suppress-analytics", "build", "apk", "--debug", "--no-pub", f"--dart-define-from-file={path}")
    apk = MOBILE / "build/app/outputs/flutter-apk/app-debug.apk"
    with apk.open("rb") as file:
        checksum = hashlib.file_digest(file, "sha256").hexdigest()
    print(f"APK: {apk}\nSHA256: {checksum}\nGateway mode: {gateway}")
    print("Build result only; live owner sign-in, provider response and phone checks remain separate.")


if __name__ == "__main__":
    main()
