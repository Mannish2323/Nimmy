"""Offline tests for public build configuration validation."""
import base64
import json
import os
import unittest
from unittest.mock import patch

from build_cloud_apk import https_url, public_key


def sample_token(role):
    claims = base64.urlsafe_b64encode(json.dumps({"role": role}).encode()).decode().rstrip("=")
    return f"test.{claims}.test"


class CloudBuildConfigTests(unittest.TestCase):
    def test_https_origin_only(self):
        with patch.dict(os.environ, {"NIMMY_AI_BASE_URL": "https://nimmy.example.invalid/"}):
            self.assertEqual(https_url("NIMMY_AI_BASE_URL"), "https://nimmy.example.invalid")

    def test_no_cleartext_credentials_or_path(self):
        for bad in ["http://nimmy.example.invalid", "https://user:pass@nimmy.example.invalid", "https://nimmy.example.invalid/path", "https://nimmy.example.invalid?token=x"]:
            with self.subTest(bad=bad), patch.dict(os.environ, {"NIMMY_AI_BASE_URL": bad}):
                with self.assertRaises(SystemExit):
                    https_url("NIMMY_AI_BASE_URL")

    def test_publishable_key(self):
        with patch.dict(os.environ, {"SUPABASE_ANON_KEY": "sb_publishable_test_only"}):
            self.assertEqual(public_key(), "sb_publishable_test_only")

    def test_legacy_anon(self):
        token = sample_token("anon")
        with patch.dict(os.environ, {"SUPABASE_ANON_KEY": token}):
            self.assertEqual(public_key(), token)

    def test_service_role_and_secret_key_rejected(self):
        for value in [sample_token("service_role"), "sb_secret_test_only", "", "not-a-key"]:
            with self.subTest(value=value), patch.dict(os.environ, {"SUPABASE_ANON_KEY": value}):
                with self.assertRaises(SystemExit):
                    public_key()


if __name__ == "__main__":
    unittest.main()
