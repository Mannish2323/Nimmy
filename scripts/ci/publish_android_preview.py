#!/usr/bin/env python3
"""Promote a reviewed Actions APK without rebuilding or replacing release assets."""

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from urllib.parse import quote
import zipfile


REPOSITORY = "Mannish2323/Nimmy"
ALLOWED_REFS = {"refs/heads/main", "refs/heads/codex/nimmy-foundation-roadmap"}


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def command(*args, output=None):
    result = subprocess.run(args, stdout=output or subprocess.PIPE, stderr=subprocess.PIPE)
    if result.returncode:
        raise RuntimeError(f"{args[0]} failed ({result.returncode}): {result.stderr.decode(errors='replace')}")
    return result.stdout.decode().strip() if output is None else None


def api(endpoint, allow_missing=False, *, method="GET", data=None):
    args = ["gh", "api", endpoint, "--method", method]
    if data is not None:
        args += ["--input", "-"]
    result = subprocess.run(args, input=json.dumps(data) if data is not None else None,
                            capture_output=True, text=True)
    if result.returncode:
        if allow_missing and "HTTP 404" in result.stderr:
            return None
        raise RuntimeError(f"GitHub API request failed: {result.stderr.strip()}")
    return json.loads(result.stdout)


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def find_release(base, tag):
    # The collection includes authorized draft releases before their tag exists.
    page = 1
    while True:
        releases = api(f"{base}/releases?per_page=100&page={page}")
        matches = [item for item in releases if item["tag_name"] == tag]
        require(len(matches) <= 1, "Multiple releases use the requested tag")
        if matches:
            return matches[0]
        if len(releases) < 100:
            return None
        page += 1


def release_endpoint(base, release):
    require(isinstance(release, dict) and type(release.get("id")) is int and release["id"] > 0,
            "GitHub did not return a release ID; refusing to create or publish another release")
    return f"{base}/releases/{release['id']}"


def upload_asset(release, path):
    # Address the created draft by ID; collection/tag lookups can lag a write.
    release_id = release["id"]
    endpoint = (f"https://uploads.github.com/repos/{REPOSITORY}/releases/{release_id}/assets"
                f"?name={quote(path.name, safe='')}")
    asset = json.loads(command("gh", "api", endpoint, "--method", "POST",
                               "--header", "Content-Type: application/octet-stream", "--input", str(path)))
    require(asset["name"] == path.name and asset["state"] == "uploaded" and
            asset["size"] == path.stat().st_size and asset["digest"] == f"sha256:{digest(path)}",
            f"Uploaded asset differs: {path.name}")
    return asset


def download_asset(base, asset, path):
    require(type(asset.get("id")) is int and asset["id"] > 0, "GitHub did not return an asset ID")
    with path.open("wb") as output:
        command("gh", "api", f"{base}/releases/assets/{asset['id']}",
                "--header", "Accept: application/octet-stream", output=output)


def validate_manifest(manifest):
    require(manifest["schema_version"] == 1, "Unsupported release manifest version")
    require(manifest["repository"] == REPOSITORY, "Unexpected repository")
    for key in ("source_commit", "mobile_tree"):
        require(re.fullmatch(r"[0-9a-f]{40}", manifest[key]), f"Invalid {key}")
    for key in ("zip_sha256", "apk_sha256", "certificate_sha256"):
        require(re.fullmatch(r"[0-9a-f]{64}", manifest[key]), f"Invalid {key}")
    for key in ("workflow_run", "run_attempt", "artifact_id", "zip_size_bytes", "apk_size_bytes",
                "version_code", "min_sdk", "target_sdk"):
        require(type(manifest[key]) is int and manifest[key] > 0, f"Invalid {key}")
    version = manifest["version_name"]
    require(re.fullmatch(r"\d+\.\d+\.\d+", version), "Invalid version name")
    require(re.fullmatch(rf"v{re.escape(version)}-preview\.[1-9]\d*", manifest["tag"]), "Invalid preview tag")
    require(manifest["apk_file_name"] == f"NIMMY-{version}-Android-debug.apk", "Unexpected APK filename")
    require(manifest["artifact_name"] == f"nimmy-primary-debug-{manifest['workflow_run']}-{manifest['run_attempt']}",
            "Artifact name does not match the selected run attempt")
    require(manifest["package"] == "ai.nimmy.nimmy" and manifest["debuggable"] is True,
            "This publisher only promotes Nimmy debug previews")
    require(re.fullmatch(r"docs/evidence/\d{4}-\d{2}-\d{2}-apk/apk-inspection\.json", manifest["inspection_path"]),
            "Inspection must be a committed APK evidence record")


def validate_inspection(manifest, inspection):
    fields = {"apk_size_bytes": "size_bytes", "apk_sha256": "sha256", "package": "package",
              "version_name": "version_name", "version_code": "version_code", "min_sdk": "min_sdk",
              "target_sdk": "target_sdk", "debuggable": "debuggable"}
    for manifest_key, inspection_key in fields.items():
        require(str(manifest[manifest_key]) == str(inspection[inspection_key]),
                f"Manifest differs from the recorded APK inspection: {manifest_key}")
    require(inspection["certificate_sha256"] == [manifest["certificate_sha256"]], "Recorded APK signer differs")
    require(inspection["inspection_passed"] is True and inspection["signature_verifies"] is True and
            inspection["signature_verify_exit_code"] == 0 and inspection["inspection_failures"] == [],
            "APK signature inspection did not pass")


def validate_source(manifest, run, artifact):
    require(run["id"] == manifest["workflow_run"] and run["run_attempt"] == manifest["run_attempt"],
            "Unexpected build run attempt")
    require(run["status"] == "completed" and run["conclusion"] == "success", "Build attempt did not pass")
    require(run["path"] == ".github/workflows/android-primary.yml", "Unexpected build workflow")
    require(run["head_sha"] == manifest["source_commit"], "Build source changed")
    require(run["repository"]["full_name"] == REPOSITORY and run["head_repository"]["full_name"] == REPOSITORY,
            "Build does not belong to the owned repository")
    require(artifact["id"] == manifest["artifact_id"] and artifact["name"] == manifest["artifact_name"],
            "Unexpected artifact")
    require(artifact["expired"] is False, "Source artifact has expired; select a newly verified build")
    require(artifact["workflow_run"]["id"] == manifest["workflow_run"] and
            artifact["workflow_run"]["head_sha"] == manifest["source_commit"], "Artifact source mismatch")
    require(artifact["size_in_bytes"] == manifest["zip_size_bytes"], "Artifact size changed")
    require(artifact["digest"] == f"sha256:{manifest['zip_sha256']}", "Artifact digest changed")


def extract_verified_apk(manifest, archive, destination):
    require(archive.stat().st_size == manifest["zip_size_bytes"], "Downloaded ZIP size mismatch")
    require(digest(archive) == manifest["zip_sha256"], "Downloaded ZIP digest mismatch")
    with zipfile.ZipFile(archive) as bundle:
        require(bundle.namelist() == ["app-debug.apk"], "Artifact must contain exactly app-debug.apk")
        require(bundle.getinfo("app-debug.apk").file_size == manifest["apk_size_bytes"], "Archived APK size mismatch")
        # Copy one fixed member; never extract arbitrary paths from an archive.
        with bundle.open("app-debug.apk") as source, destination.open("wb") as output:
            shutil.copyfileobj(source, output)
    require(digest(destination) == manifest["apk_sha256"], "APK digest mismatch")


def write_metadata(manifest, release_commit, directory):
    provenance = dict(manifest, release_commit=release_commit,
                      release_source_policy="Publishing commit has the same apps/mobile Git tree as source_commit",
                      physical_install_tested=False, live_provider_tested=False,
                      cloud_ai_configured=False, trained_wake_word_included=False)
    path = directory / "PROVENANCE.json"
    path.write_text(json.dumps(provenance, indent=2, sort_keys=True) + "\n")
    (directory / "SHA256SUMS").write_text(
        f"{manifest['apk_sha256']}  {manifest['apk_file_name']}\n{digest(path)}  PROVENANCE.json\n")
    return provenance


def verify_assets(manifest, release, directory):
    names = {manifest["apk_file_name"], "SHA256SUMS", "PROVENANCE.json"}
    assets = {item["name"]: item for item in release["assets"]}
    require(set(assets) == names, "Release asset set does not match the manifest")
    for name in sorted(names):
        item, local = assets[name], directory / name
        require(item["state"] == "uploaded", f"Incomplete asset: {name}")
        require(item["size"] == local.stat().st_size, f"Release asset size mismatch: {name}")
        require(item["digest"] == f"sha256:{digest(local)}", f"Release asset digest mismatch: {name}")


def main():
    require(os.environ.get("GITHUB_REPOSITORY") == REPOSITORY, "Run this publisher in the owned repository workflow")
    require(os.environ.get("GITHUB_EVENT_NAME") in {"push", "workflow_dispatch"}, "Publishing is disabled for PR events")
    require(os.environ.get("GITHUB_REF") in ALLOWED_REFS, "Publishing is disabled on this ref")
    manifest = json.loads(Path("releases/android-preview.json").read_text())
    validate_manifest(manifest)
    validate_inspection(manifest, json.loads(Path(manifest["inspection_path"]).read_text()))
    current = command("git", "rev-parse", "HEAD")
    require(current == os.environ.get("GITHUB_SHA"), "Checkout does not match the triggering commit")
    for commit in (current, manifest["source_commit"]):
        require(command("git", "rev-parse", f"{commit}:apps/mobile") == manifest["mobile_tree"],
                "Mobile source changed: rebuild and review a new APK before publishing")

    base = f"repos/{REPOSITORY}"
    tag = manifest["tag"]
    release = find_release(base, tag)
    release_commit = release["target_commitish"] if release else current
    require(re.fullmatch(r"[0-9a-f]{40}", release_commit), "Release target must be a full commit SHA")
    require(command("git", "rev-parse", f"{release_commit}:apps/mobile") == manifest["mobile_tree"],
            "Existing release target has different mobile source")
    if release:
        require(release["prerelease"] is True and release["tag_name"] == tag, "Refusing to change an unrelated release")
    ref = api(f"{base}/git/ref/tags/{tag}", allow_missing=True)
    if ref:
        require(ref["object"]["type"] == "commit" and ref["object"]["sha"] == release_commit,
                "Existing tag targets another commit; refusing to move it")
    elif release and not release["draft"]:
        raise RuntimeError("Published release is missing its Git tag")

    with tempfile.TemporaryDirectory(prefix="nimmy-preview-") as work:
        directory = Path(work)
        apk = directory / manifest["apk_file_name"]
        write_metadata(manifest, release_commit, directory)
        if release and not release["draft"]:
            # Published assets remain verifiable after the source Actions artifact expires.
            existing = {item["name"]: item for item in release["assets"]}
            require(manifest["apk_file_name"] in existing, "Published release is missing its APK")
            download_asset(base, existing[manifest["apk_file_name"]], apk)
            require(digest(apk) == manifest["apk_sha256"], "Existing release APK differs from the reviewed build")
            verify_assets(manifest, release, directory)
            print(f"Existing release verified without changes: {release['html_url']}")
        else:
            run = api(f"{base}/actions/runs/{manifest['workflow_run']}/attempts/{manifest['run_attempt']}")
            artifact = api(f"{base}/actions/artifacts/{manifest['artifact_id']}")
            validate_source(manifest, run, artifact)
            archive = directory / "source-artifact.zip"
            with archive.open("wb") as output:
                command("gh", "api", f"{base}/actions/artifacts/{manifest['artifact_id']}/zip", output=output)
            extract_verified_apk(manifest, archive, apk)
            notes = f"""## Android preview for personal testing

Download **{manifest['apk_file_name']}** from Assets and install it on Android 7.0 or newer.
Version **{manifest['version_name']} ({manifest['version_code']})**; package `{manifest['package']}`; universal debug APK, {manifest['apk_size_bytes']:,} bytes.

This preview includes the interactive microdroplet orb, local tools, owner lock and reviewed actions. The default build has no cloud AI endpoint configured and no trained Nimmy wake-word model. Use tap-to-talk or text; device speech recognition may require a network connection. Physical-phone installation, permissions and audio behavior still need testing.

This is a debug-signed development preview. The preserved APK uses certificate SHA-256 `{manifest['certificate_sha256']}`. Future builds with another signing key cannot update it in place; preserve personal data before changing installations.

## Build provenance

- APK build source: [`{manifest['source_commit']}`](https://github.com/{REPOSITORY}/commit/{manifest['source_commit']}).
- Successful build: [run {manifest['workflow_run']}, attempt {manifest['run_attempt']}](https://github.com/{REPOSITORY}/actions/runs/{manifest['workflow_run']}/attempts/{manifest['run_attempt']}).
- Release tag points to publishing commit `{release_commit}`. Its `apps/mobile` tree is identical to the APK build source: `{manifest['mobile_tree']}`. Delivery-only changes do not rebuild the APK.
- APK SHA-256: `{manifest['apk_sha256']}`.
- `PROVENANCE.json` records the exact source, artifact and inspected package metadata. `SHA256SUMS` covers both the APK and provenance file.

The artifact bytes and prior APK signature inspection are verified. This does not certify the unfinished production features or a physical-device test.
"""
            if release is None:
                release = api(f"{base}/releases", method="POST", data={
                    "tag_name": tag, "target_commitish": release_commit,
                    "name": f"NIMMY {manifest['version_name']} — Android preview", "body": notes,
                    "prerelease": True, "draft": True, "make_latest": "false",
                })
            endpoint = release_endpoint(base, release)
            require(release["tag_name"] == tag and release["target_commitish"] == release_commit and
                    release["draft"] is True and release["prerelease"] is True, "Unexpected draft creation response")
            existing = {item["name"]: item for item in release["assets"]}
            names = {manifest["apk_file_name"], "SHA256SUMS", "PROVENANCE.json"}
            require(set(existing) <= names, "Draft contains unrelated assets; refusing to modify it")
            for name in sorted(names):
                path = directory / name
                if name in existing:
                    require(existing[name]["state"] == "uploaded" and existing[name]["size"] == path.stat().st_size and
                            existing[name]["digest"] == f"sha256:{digest(path)}", f"Existing draft asset differs: {name}")
                else:
                    upload_asset(release, path)
            release = api(endpoint)
            verify_assets(manifest, release, directory)
            downloaded = directory / "download-check"
            downloaded.mkdir()
            for asset in release["assets"]:
                name = asset["name"]
                download_asset(base, asset, downloaded / name)
                require(digest(downloaded / name) == digest(directory / name), f"Downloaded asset differs: {name}")
            release = api(endpoint, method="PATCH", data={"draft": False, "prerelease": True, "make_latest": "false"})
            require(release["draft"] is False and release["prerelease"] is True, "Release was not published as a prerelease")
            ref = api(f"{base}/git/ref/tags/{tag}")
            require(ref["object"]["sha"] == release_commit, "Published tag source mismatch")
            verify_assets(manifest, release, directory)
            print(f"Published verified preview: {release['html_url']}")

        url = f"https://github.com/{REPOSITORY}/releases/download/{tag}/{manifest['apk_file_name']}"
        summary = f"## Verified Android preview\n\n[Download APK]({url})\n\nSHA-256: `{manifest['apk_sha256']}`\n"
        print(summary)
        if os.environ.get("GITHUB_STEP_SUMMARY"):
            with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as output:
                output.write(summary)


if __name__ == "__main__":
    main()
