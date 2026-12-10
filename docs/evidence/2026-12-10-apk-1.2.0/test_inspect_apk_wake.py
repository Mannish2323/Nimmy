#!/usr/bin/env python3
"""Fixture-only static inspector regressions; these are not model/APK acceptance."""

import copy
import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
import warnings
import zipfile

import inspect_apk_wake as inspector


class ApkWakeInspection(unittest.TestCase):
    def setUp(self):
        self.work = tempfile.TemporaryDirectory(prefix="nimmy-wake-inspection-fixture-")
        self.addCleanup(self.work.cleanup)
        self.root = Path(self.work.name)
        self.source = self.root / "approved-assets"
        self.apk = self.root / "fixture-NOT-AN-INSTALLABLE-APK.zip"
        self.metadata = {
            "schemaVersion": 1, "modelVersion": "fixture-only-not-a-trained-model", "experimental": True,
            "sampleRate": 16000, "frameSamples": 1280, "warmupFrames": 25, "cooldownMs": 2500,
            "inputShape": [1, 16, 96], "outputShape": [1, 1], "phrases": ["Hey Nimmy", "Nimmy"],
            "threshold": 0.5, "evaluation": {"experimental_integration_gate": {"passed": True}},
        }
        self.asset_data = {name: ("STATIC TEST FIXTURE: " + name).encode() for name in inspector.ASSETS
                           if name != "wakeword/nimmy.metadata.json"}
        self.metadata["assets"] = {name: hashlib.sha256(data).hexdigest()
                                   for name, data in self.asset_data.items()}
        self.refresh_source()
        header = bytearray(64)
        header[:7] = b"\x7fELF\x02\x01\x01"
        header[16:18] = (3).to_bytes(2, "little")
        header[18:20] = (183).to_bytes(2, "little")
        self.entries = {"assets/" + name: data for name, data in self.asset_data.items()}
        self.entries["lib/arm64-v8a/libflutter.so"] = b"FIXTURE"
        for name in inspector.RUNTIME_LIBRARIES:
            self.entries["lib/arm64-v8a/" + name] = bytes(header)
        self.write_apk()

    def refresh_source(self):
        self.asset_data["wakeword/nimmy.metadata.json"] = json.dumps(self.metadata).encode()
        for name, data in self.asset_data.items():
            path = self.source / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        self.host = {"activationApproved": True, "exitCode": 0,
                     "modelVersion": self.metadata["modelVersion"],
                     "command": ["python3", "fixture/verify_wake_runtime.py"],
                     "scope": "UNIT TEST FIXTURE, not an actual model verification",
                     "assets": {name: {"sha256": hashlib.sha256(data).hexdigest(), "sizeBytes": len(data)}
                                for name, data in self.asset_data.items()}}

    def write_apk(self, entries=None, duplicate=None):
        with warnings.catch_warnings():
            warnings.simplefilter("ignore", UserWarning)
            with zipfile.ZipFile(self.apk, "w") as archive:
                for name, data in (entries if entries is not None else self.entries).items():
                    archive.writestr(name, data)
                if duplicate:
                    archive.writestr(duplicate, self.entries[duplicate])
        self.signature = {
            "sha256": inspector.file_sha256(self.apk), "size_bytes": self.apk.stat().st_size,
            "inspection_passed": True, "inspection_failures": [], "signature_verifies": True,
            "signature_verify_exit_code": 0, "package": "ai.nimmy.nimmy",
            "certificate_sha256": [inspector.LEGACY_CERTIFICATE], "flutter_native_abis": ["arm64-v8a"],
        }

    def inspect(self):
        return inspector.inspect(self.apk, self.source, self.host, self.signature)

    def assert_rejected(self, expected):
        report = self.inspect()
        self.assertFalse(report["wake_inspection_passed"])
        self.assertIsNone(report["wake_word"])
        self.assertTrue(any(expected in message for message in report["inspection_failures"]), report)

    def test_matching_fixture_has_publisher_compatible_object(self):
        report = self.inspect()
        self.assertTrue(report["wake_inspection_passed"], report)
        self.assertTrue(report["signer_comparison"]["same_current_certificate"])
        self.assertEqual(len(report["native_runtime"]["libraries"]), 2)
        publisher_path = Path(__file__).resolve().parent.parent / "nimmy-development/scripts/ci/publish_android_preview.py"
        spec = importlib.util.spec_from_file_location("publisher", publisher_path)
        publisher = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(publisher)
        publisher.validate_bundled_wake({"schema_version": 2, "wake_word": report["wake_word"]}, self.apk)

    def test_source_drift_since_approved_host_run_is_rejected(self):
        (self.source / "wakeword/nimmy.onnx").write_bytes(b"CHANGED SOURCE")
        self.assert_rejected("Approved source changed")

    def test_changed_apk_asset_is_rejected(self):
        self.write_apk(dict(self.entries, **{"assets/wakeword/nimmy.onnx": b"CHANGED PACKAGE"}))
        self.assert_rejected("Packaged asset differs")

    def test_duplicate_packaged_asset_is_rejected(self):
        self.write_apk(duplicate="assets/wakeword/nimmy.onnx")
        self.assert_rejected("Missing/duplicate packaged wake asset")

    def test_missing_or_wrong_architecture_runtime_is_rejected(self):
        key = "lib/arm64-v8a/libonnxruntime4j_jni.so"
        with self.subTest(case="missing"):
            self.write_apk({name: data for name, data in self.entries.items() if name != key})
            self.assert_rejected("Missing/duplicate native wake runtime")
        with self.subTest(case="wrong architecture"):
            header = bytearray(self.entries[key])
            header[18:20] = (62).to_bytes(2, "little")
            self.write_apk(dict(self.entries, **{key: bytes(header)}))
            self.assert_rejected("ELF architecture differs")

    def test_false_quality_gate_is_rejected_even_with_matching_hashes(self):
        self.metadata["evaluation"]["experimental_integration_gate"]["passed"] = False
        self.refresh_source()
        self.entries["assets/wakeword/nimmy.metadata.json"] = self.asset_data["wakeword/nimmy.metadata.json"]
        self.write_apk()
        self.assert_rejected("experimental integration quality gate")

    def test_signature_record_must_pass_and_bind_exact_apk_bytes(self):
        original = copy.deepcopy(self.signature)
        for update, error in (({"sha256": "0" * 64}, "different APK bytes"),
                              ({"signature_verifies": False}, "did not pass")):
            with self.subTest(update=update):
                self.signature = dict(original, **update)
                self.assert_rejected(error)

    def test_new_signer_is_reported_without_claiming_an_installation_test(self):
        self.signature["certificate_sha256"] = ["1" * 64]
        report = self.inspect()
        self.assertTrue(report["wake_inspection_passed"], report)
        self.assertFalse(report["signer_comparison"]["same_current_certificate"])
        self.assertFalse(report["signer_comparison"]["installation_update_tested"])
        self.assertTrue(report["warnings"])

    def test_offline_inspection_evidence_cannot_authorize_packaged_model(self):
        self.host["command"].append("--inspect-rejected-candidate")
        self.assert_rejected("full default admission run")


if __name__ == "__main__":
    unittest.main(verbosity=2)
