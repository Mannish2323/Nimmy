#!/usr/bin/env python3
"""Verify transport data and optionally create two exact Git blobs. No ref writes."""
from __future__ import annotations

import argparse
import base64
import hashlib
import io
import json
import lzma
import os
from pathlib import Path
import re
import subprocess
import sys
import tarfile
import urllib.error
import urllib.request

REPOSITORY = "Mannish2323/Nimmy"
BRANCH = "transport/purple-model-20261211"
BASE_COMMIT = "d8131141ca7307cb590dfd72dea521fcf3e59f2e"
MANIFEST_SHA256 = "5b82dbe9902e86ea08442116d493e4f6357e63924b1721d9642ae04d89b19102"
ENDPOINT = "https://api.github.com/repos/Mannish2323/Nimmy/git/blobs"
PART_LIMIT = 262144
OBJECTS = (
    {
        "name": "nimmy-purple-ai.glb",
        "archive_path": "objects/nimmy-purple-ai.glb",
        "bytes": 6140260,
        "sha256": "c97da14054c156b805e82119aa866d90232af0c9784d33c72a69b1642890ae42",
        "git_blob_sha1": "8bca50243005bf1655a2b086176c15bff62c3f77",
    },
    {
        "name": "viewer.js",
        "archive_path": "objects/viewer.js",
        "bytes": 639315,
        "sha256": "07ad4dc377f775c67a2e9d4c45d3264d1e2bd859cd96ef0ff91f64f7782cc690",
        "git_blob_sha1": "4fc23b60b43a94390c2851fe861abec47323e95f",
    },
)


class ImportFailure(Exception):
    """Messages in this exception are controlled, non-sensitive diagnostics."""


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ImportFailure(message)


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def git_blob_sha(data: bytes) -> str:
    return hashlib.sha1(b"blob " + str(len(data)).encode("ascii") + b"\0" + data).hexdigest()


def verify_payload(transport: Path) -> list[tuple[dict, bytes]]:
    manifest_path = transport / "manifest.json"
    require(manifest_path.is_file() and not manifest_path.is_symlink(), "Manifest missing or not a regular file")
    manifest_bytes = manifest_path.read_bytes()
    require(digest(manifest_bytes) == MANIFEST_SHA256, "Pinned manifest checksum mismatch")
    manifest = json.loads(manifest_bytes)
    require(manifest["repository"] == REPOSITORY and manifest["branch"] == BRANCH, "Transport target mismatch")
    require(manifest["base_commit"] == BASE_COMMIT, "Transport base mismatch")
    require(manifest["objects"] == list(OBJECTS), "Expected object identities changed")
    archive = manifest["archive"]
    require(archive["format"] == "ustar+xz" and archive["preset"] == 6, "Unsupported archive format")
    parts = manifest["parts"]
    require(0 < len(parts) <= 40, "Invalid part count")
    blocks = []
    for index, part in enumerate(parts):
        expected_path = f"parts/{index:03d}.xzpart"
        require(part["path"] == expected_path, "Unexpected part path or order")
        require(type(part["bytes"]) is int and 0 < part["bytes"] <= PART_LIMIT, "Invalid part length")
        part_path = transport / expected_path
        require(part_path.is_file() and not part_path.is_symlink(), f"Part missing: {index:03d}")
        require(part_path.stat().st_size == part["bytes"], f"Part length mismatch: {index:03d}")
        data = part_path.read_bytes()
        require(digest(data) == part["sha256"], f"Part checksum mismatch: {index:03d}")
        blocks.append(data)
    compressed = b"".join(blocks)
    require(len(compressed) == archive["bytes"], "Archive length mismatch")
    require(digest(compressed) == archive["sha256"], "Archive checksum mismatch")
    expected_tar_bytes = archive["uncompressed_bytes"]
    require(type(expected_tar_bytes) is int and expected_tar_bytes <= 8 * 1024 * 1024, "Invalid archive expansion bound")
    decoder = lzma.LZMADecompressor(format=lzma.FORMAT_XZ, memlimit=128 * 1024 * 1024)
    unpacked = decoder.decompress(compressed, max_length=expected_tar_bytes + 1)
    require(decoder.eof and not decoder.unused_data, "Incomplete or concatenated XZ stream")
    require(len(unpacked) == expected_tar_bytes, "Uncompressed archive length mismatch")
    require(digest(unpacked) == archive["uncompressed_sha256"], "Uncompressed archive checksum mismatch")
    verified = []
    with tarfile.open(fileobj=io.BytesIO(unpacked), mode="r:") as contents:
        members = contents.getmembers()
        require([member.name for member in members] == [item["archive_path"] for item in OBJECTS], "Unexpected archive member")
        for item, member in zip(OBJECTS, members):
            require(member.isfile() and not member.issym() and not member.islnk(), "Only regular archive members are allowed")
            require(member.size == item["bytes"], "Archive member length mismatch")
            stream = contents.extractfile(member)
            require(stream is not None, "Archive member missing")
            # Never extract paths to disk or execute the transported JavaScript.
            with stream:
                data = stream.read(item["bytes"] + 1)
            require(len(data) == item["bytes"], "Object length mismatch")
            require(digest(data) == item["sha256"], "Object SHA-256 mismatch")
            require(git_blob_sha(data) == item["git_blob_sha1"], "Object Git SHA-1 mismatch")
            verified.append((item, data))
    return verified


def validate_job_context(transport: Path) -> str:
    require(os.environ.get("GITHUB_ACTIONS") == "true", "Upload requires the scoped Actions job")
    require(os.environ.get("GITHUB_EVENT_NAME") == "push", "Upload requires a push event")
    require(os.environ.get("GITHUB_REPOSITORY") == REPOSITORY, "Upload repository mismatch")
    require(os.environ.get("GITHUB_REF") == f"refs/heads/{BRANCH}", "Upload branch mismatch")
    commit = os.environ.get("GITHUB_SHA", "")
    require(re.fullmatch(r"[0-9a-f]{40}", commit) is not None, "Missing transport commit")
    repo_root = transport.parents[1]
    def git(*arguments: str) -> str:
        result = subprocess.run(["git", *arguments], cwd=repo_root, check=False,
                                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        require(result.returncode == 0, "Could not verify checked-out transport commit")
        return result.stdout.strip()
    require(git("rev-parse", "HEAD") == commit, "Checkout does not match triggering commit")
    require(git("rev-parse", "HEAD^") == BASE_COMMIT, "Transport commit must directly descend from the reviewed base")
    token = os.environ.get("NIMMY_BLOB_TOKEN", "")
    require(bool(token) and "\r" not in token and "\n" not in token, "Missing valid ephemeral Actions token")
    return token


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, new_url):
        return None


def create_exact_blob(item: dict, data: bytes, token: str) -> dict:
    require(len(data) == item["bytes"] and digest(data) == item["sha256"] and
            git_blob_sha(data) == item["git_blob_sha1"], "Upload object changed after verification")
    payload = json.dumps({"content": base64.b64encode(data).decode("ascii"), "encoding": "base64"},
                         separators=(",", ":")).encode("ascii")
    request = urllib.request.Request(ENDPOINT, data=payload, method="POST", headers={
        "Authorization": f"Bearer {token}",
        "Accept": "application/vnd.github+json",
        "Content-Type": "application/json",
        "X-GitHub-Api-Version": "2026-03-10",
    })
    # Redirects are refused, so authorization is never forwarded to another URL.
    opener = urllib.request.build_opener(NoRedirect())
    try:
        with opener.open(request, timeout=30) as response:
            require(response.status == 201, "Unexpected GitHub create-blob status")
            result_bytes = response.read(16385)
    except urllib.error.HTTPError as error:
        raise ImportFailure(f"GitHub blob creation returned HTTP {error.code}") from None
    except urllib.error.URLError:
        raise ImportFailure("GitHub blob creation network failure") from None
    require(len(result_bytes) <= 16384, "Unexpectedly large GitHub response")
    try:
        result = json.loads(result_bytes)
    except (ValueError, UnicodeError):
        raise ImportFailure("GitHub response was not valid JSON") from None
    require(isinstance(result, dict) and result.get("sha") == item["git_blob_sha1"], "GitHub returned an unexpected blob identity")
    return {**item, "github_blob_sha": result["sha"], "http_status": 201}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--upload", action="store_true", help="Create the verified objects only from the scoped Actions job")
    parser.add_argument("--receipt", type=Path, required=True)
    args = parser.parse_args()
    transport = Path(__file__).resolve().parent
    receipt = {
        "schema_version": 1,
        "mode": "actions-blob-upload" if args.upload else "local-verification",
        "status": "IN_PROGRESS",
        "repository": REPOSITORY,
        "branch": BRANCH,
        "base_commit": BASE_COMMIT,
        "transport_commit": os.environ.get("GITHUB_SHA"),
        "manifest_sha256": MANIFEST_SHA256,
        "verified_objects": [],
        "uploaded_objects": [],
        "tree_commit_ref_mutations": False,
    }
    status = 0
    try:
        verified = verify_payload(transport)
        receipt["verified_objects"] = [item for item, _ in verified]
        if args.upload:
            token = validate_job_context(transport)
            for item, data in verified:
                receipt["uploaded_objects"].append(create_exact_blob(item, data, token))
        receipt["status"] = "VERIFIED"
    except ImportFailure as error:
        status = 1
        receipt["status"] = "BLOCKED"
        receipt["error"] = str(error)
    except Exception:
        status = 1
        receipt["status"] = "BLOCKED"
        receipt["error"] = "Transport import failed before a verified receipt; inspect the fixed checks and input files"
    args.receipt.parent.mkdir(parents=True, exist_ok=True)
    encoded = json.dumps(receipt, indent=2) + "\n"
    args.receipt.write_text(encoded, encoding="utf-8")
    print("NIMMY_TRANSPORT_RECEIPT_BEGIN")
    print(encoded, end="")
    print("NIMMY_TRANSPORT_RECEIPT_END")
    return status


if __name__ == "__main__":
    raise SystemExit(main())
