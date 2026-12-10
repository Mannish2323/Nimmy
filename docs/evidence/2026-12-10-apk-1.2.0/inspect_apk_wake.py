#!/usr/bin/env python3
"""Inspect packaged Nimmy wake assets; never install, execute, or publish an APK.

The AAPT2/apksigner inspection is a separate prerequisite. This helper binds its
result to the exact APK bytes, checks approved source/host evidence, and emits a
schema-2-compatible wake_word only when every required static check passes.
"""

import argparse
from collections import Counter
import hashlib
import json
import math
from pathlib import Path
import re
import sys
import zipfile


ASSETS = (
    "wakeword/nimmy.onnx",
    "wakeword/nimmy.metadata.json",
    "wakeword/nimmy.golden.json",
    "melspectrogram.onnx",
    "embedding_model.onnx",
)
RUNTIME_LIBRARIES = ("libonnxruntime.so", "libonnxruntime4j_jni.so")
ELF_ABIS = {"armeabi-v7a": (1, 40), "arm64-v8a": (2, 183),
            "x86": (1, 3), "x86_64": (2, 62)}
LEGACY_CERTIFICATE = "5ddb98586c8a6afce9cfafa64c7d100ec44cabc8f36ec620c47560e1260c4316"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def file_sha256(path):
    with Path(path).open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def json_object(data):
    def unique(pairs):
        result = {}
        for key, value in pairs:
            require(key not in result, f"Duplicate JSON key: {key}")
            result[key] = value
        return result
    value = json.loads(data, object_pairs_hook=unique)
    require(isinstance(value, dict), "Expected a JSON object")
    return value


def inspect_elf(header, abi):
    require(len(header) >= 20 and header[:4] == b"\x7fELF", "Missing ELF header")
    require(abi in ELF_ABIS, f"Unknown native ABI: {abi}")
    require(header[5] in (1, 2), "Invalid ELF endianness")
    order = "little" if header[5] == 1 else "big"
    kind = int.from_bytes(header[16:18], order)
    machine = int.from_bytes(header[18:20], order)
    require((header[4], machine) == ELF_ABIS[abi], "ELF architecture differs from ABI path")
    require(kind == 3, "Native library is not an ELF shared object")
    return {"elf_class_bits": 32 if header[4] == 1 else 64,
            "elf_machine": machine, "elf_type": kind}


def validate_metadata(metadata, hashes, model_version):
    require(metadata.get("modelVersion") == model_version and
            isinstance(model_version, str) and
            re.fullmatch(r"[A-Za-z0-9._-]{1,80}", model_version), "Model version differs")
    require(metadata.get("experimental") is True, "Expected an experimental model")
    fixed = {"schemaVersion": 1, "sampleRate": 16000, "frameSamples": 1280,
             "warmupFrames": 25, "cooldownMs": 2500}
    for name, expected in fixed.items():
        require(type(metadata.get(name)) is int and metadata[name] == expected,
                f"Model contract differs: {name}")
    require(metadata.get("inputShape") == [1, 16, 96] and
            metadata.get("outputShape") == [1, 1], "Model tensor contract differs")
    require(metadata.get("phrases") == ["Hey Nimmy", "Nimmy"], "Wake phrases differ")
    threshold = metadata.get("threshold")
    require(type(threshold) in (int, float) and math.isfinite(threshold) and 0 < threshold < 1,
            "Invalid operating threshold")
    require(metadata.get("assets") == {name: value for name, value in hashes.items()
                                      if name != "wakeword/nimmy.metadata.json"},
            "Embedded asset digest manifest differs")
    evaluation = metadata.get("evaluation")
    gate = evaluation.get("experimental_integration_gate") if isinstance(evaluation, dict) else None
    require(isinstance(gate, dict) and gate.get("passed") is True,
            "Model has not passed its experimental integration quality gate")


def inspect(apk, approved_assets, host_evidence, apk_inspection,
            legacy_certificate=LEGACY_CERTIFICATE):
    apk = Path(apk).resolve(strict=True)
    approved_assets = Path(approved_assets).resolve(strict=True)
    require(apk.is_file(), "APK must be a regular file")
    require(re.fullmatch(r"[0-9a-f]{64}", legacy_certificate), "Invalid legacy certificate digest")
    apk_hash, apk_size = file_sha256(apk), apk.stat().st_size
    failures, warnings = [], []
    report = {
        "inspection_schema_version": 1,
        "scope": "Static APK asset and ELF-header inspection plus supplied verified-signature comparison. "
                 "No APK execution, installation, model inference, microphone, device or battery test.",
        "apk": str(apk), "apk_sha256": apk_hash, "apk_size_bytes": apk_size,
        "approved_assets": str(approved_assets),
        "assets": {}, "native_runtime": {}, "signer_comparison": None,
        "wake_word": None, "wake_inspection_passed": False,
        "inspection_failures": failures, "warnings": warnings,
    }

    def checked(action):
        try:
            return action()
        except (ValueError, KeyError, TypeError, OSError) as error:
            failures.append(str(error))
            return None

    def inspect_signature_record():
        require(apk_inspection.get("sha256") == apk_hash and
                apk_inspection.get("size_bytes") == apk_size,
                "Supplied AAPT2/apksigner inspection belongs to different APK bytes")
        require(apk_inspection.get("inspection_passed") is True and
                apk_inspection.get("inspection_failures") == [] and
                apk_inspection.get("signature_verifies") is True and
                apk_inspection.get("signature_verify_exit_code") == 0,
                "Supplied APK metadata/signature inspection did not pass")
        require(apk_inspection.get("package") == "ai.nimmy.nimmy", "Unexpected APK package")
        certificates = apk_inspection.get("certificate_sha256")
        require(isinstance(certificates, list) and len(certificates) == 1 and
                isinstance(certificates[0], str) and
                re.fullmatch(r"[0-9a-f]{64}", certificates[0]), "Expected one inspected APK signer")
        same = certificates[0] == legacy_certificate
        report["signer_comparison"] = {
            "legacy_1_1_0_certificate_sha256": legacy_certificate,
            "current_certificate_sha256": certificates[0],
            "same_current_certificate": same,
            "source": "Supplied successful apksigner inspection, bound to exact APK SHA-256 and size",
            "signing_rotation_lineage_checked": False,
            "installation_update_tested": False,
        }
        if not same:
            warnings.append("Current signing certificate differs from 1.1.0. Direct update compatibility "
                            "has not been established; signing rotation lineage and installation were not tested.")

    checked(inspect_signature_record)
    hashes = {}

    def inspect_approval():
        require(host_evidence.get("activationApproved") is True and
                host_evidence.get("exitCode") == 0, "Host evidence is not an approved successful run")
        command = host_evidence.get("command")
        require(isinstance(command, list) and command and
                any(isinstance(part, str) and part.endswith("verify_wake_runtime.py") for part in command) and
                not any(flag in command for flag in ("--gates-only", "--inspect-rejected-candidate")),
                "Host evidence must be the full default admission run")
        evidence_assets = host_evidence.get("assets")
        require(isinstance(evidence_assets, dict) and set(evidence_assets) == set(ASSETS),
                "Approved host asset evidence is incomplete")
        for name in ASSETS:
            source = approved_assets / name
            require(source.is_file() and source.stat().st_size > 0, f"Missing/empty approved source asset: {name}")
            source_hash, source_size = file_sha256(source), source.stat().st_size
            expected = evidence_assets[name]
            require(isinstance(expected, dict) and expected.get("sha256") == source_hash and
                    expected.get("sizeBytes") == source_size,
                    f"Approved source changed since successful host verification: {name}")
            hashes[name] = source_hash
        validate_metadata(json_object((approved_assets / "wakeword/nimmy.metadata.json").read_bytes()),
                          hashes, host_evidence.get("modelVersion"))

    checked(inspect_approval)
    with zipfile.ZipFile(apk) as bundle:
        names, counts = bundle.namelist(), Counter(bundle.namelist())
        flutter_abis = sorted({name.split("/")[1] for name in names
                               if re.fullmatch(r"lib/[^/]+/(?:libflutter|libapp)\.so", name)})
        native_abis = sorted({name.split("/")[1] for name in names
                              if re.fullmatch(r"lib/[^/]+/[^/]+\.so", name)})
        report["native_runtime"] = {"flutter_native_abis": flutter_abis, "native_abis": native_abis,
                                    "required_libraries_per_flutter_abi": list(RUNTIME_LIBRARIES),
                                    "libraries": []}
        if not flutter_abis:
            failures.append("APK contains no Flutter native ABI")
        if apk_inspection.get("flutter_native_abis") != flutter_abis:
            failures.append("Actual Flutter ABI set differs from supplied AAPT2 inspection")

        for name in ASSETS:
            def inspect_asset(name=name):
                member = "assets/" + name
                require(counts[member] == 1, f"Missing/duplicate packaged wake asset: {name}")
                data = bundle.read(member)
                actual = hashlib.sha256(data).hexdigest()
                require(len(data) > 0, f"Empty packaged wake asset: {name}")
                require(name in hashes and actual == hashes[name], f"Packaged asset differs from approved source: {name}")
                report["assets"][name] = {"apk_member": member, "size_bytes": len(data),
                                           "sha256": actual, "matches_approved_source": True}
            checked(inspect_asset)

        for abi in flutter_abis:
            for library in RUNTIME_LIBRARIES:
                def inspect_library(abi=abi, library=library):
                    member = f"lib/{abi}/{library}"
                    require(counts[member] == 1, f"Missing/duplicate native wake runtime: {member}")
                    info = bundle.getinfo(member)
                    require(info.file_size >= 20, f"Empty/truncated native wake runtime: {member}")
                    with bundle.open(member) as stream:
                        header = stream.read(64)
                    elf = inspect_elf(header, abi)
                    with bundle.open(member) as stream:
                        library_hash = hashlib.file_digest(stream, "sha256").hexdigest()
                    report["native_runtime"]["libraries"].append({
                        "apk_member": member, "abi": abi, "size_bytes": info.file_size,
                        "sha256": library_hash, **elf})
                checked(inspect_library)

        if not failures:
            metadata = json_object(bundle.read("assets/wakeword/nimmy.metadata.json"))
            checked(lambda: validate_metadata(metadata, hashes, host_evidence.get("modelVersion")))
            if not failures:
                report["wake_word"] = {
                    "trained": True, "experimental": True, "real_device_tested": False,
                    "activation_scope": "foreground_owner_unlocked",
                    "model_version": metadata["modelVersion"], "assets_sha256": hashes,
                }
                report["wake_inspection_passed"] = True
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk", type=Path)
    parser.add_argument("--approved-assets", type=Path, required=True)
    parser.add_argument("--approved-host-evidence", type=Path, required=True)
    parser.add_argument("--apk-inspection", type=Path, required=True)
    parser.add_argument("--legacy-certificate", default=LEGACY_CERTIFICATE)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    report = inspect(args.apk, args.approved_assets,
                     json_object(args.approved_host_evidence.read_bytes()),
                     json_object(args.apk_inspection.read_bytes()), args.legacy_certificate)
    report["inputs"] = {
        "approved_host_evidence": {"path": str(args.approved_host_evidence.resolve()),
                                   "sha256": file_sha256(args.approved_host_evidence)},
        "apk_inspection": {"path": str(args.apk_inspection.resolve()),
                           "sha256": file_sha256(args.apk_inspection)},
        "helper_sha256": file_sha256(Path(__file__)),
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps({"wake_inspection_passed": report["wake_inspection_passed"],
                      "wake_word": report["wake_word"], "signer_comparison": report["signer_comparison"],
                      "inspection_failures": report["inspection_failures"], "warnings": report["warnings"],
                      "report": str(args.out.resolve())}, indent=2))
    return 0 if report["wake_inspection_passed"] else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, TypeError, zipfile.BadZipFile, zipfile.LargeZipFile) as error:
        print("Wake APK inspection could not complete: " + str(error), file=sys.stderr)
        sys.exit(2)
