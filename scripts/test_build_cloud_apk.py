"""Offline tests for public build configuration validation."""
import base64
import json
import os
import unittest
from unittest.mock import patch

from build_cloud_apk import https_url, public_key, public_configuration


def sample_token(role):
    claims = base64.urlsafe_b64encode(json.dumps({"role": role}).encode()).decode().rstrip("=")
    return f"test.{claims}.test"


class CloudBuildConfigTests(unittest.TestCase):
    def test_https_origin_only(self):
        with patch.dict(os.environ, {"NIMMY_AI_BASE_URL": "https://nimmy.example.invalid/"}):
            self.assertEqual(https_url("NIMMY_AI_BASE_URL"), "https://nimmy.example.invalid")

    def test_no_cleartext_credentials_or_path(self):
        for bad in ["http://nimmy.example.invalid", "https://user:pass@nimmy.example.invalid", "https://nimmy.example.invalid/path", "https://nimmy.example.invalid?token=x",
                    "https://nimmy.example.invalid:wrong", "https://nimmy.example.invalid:99999",
                    "https://nimmy.example.invalid/#secret", "https://bad host.invalid",
                    "https://nimmy.example.invalid\n.evil.invalid", "https://%65vil.invalid",
                    "https://[invalid", ""]:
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

    def test_malformed_key_payloads_fail_without_echoing_input(self):
        for claims in [[], None, "secret-marker", 13, {"role": "authenticated"}]:
            encoded = base64.urlsafe_b64encode(json.dumps(claims).encode()).decode().rstrip("=")
            key = f"test.{encoded}.signature"
            with self.subTest(claims=claims), patch.dict(os.environ, {"SUPABASE_ANON_KEY": key}):
                with self.assertRaises(SystemExit) as error:
                    public_key()
                self.assertNotIn(key, str(error.exception))

    def test_cloud_build_is_chat_only_and_excludes_server_secrets(self):
        env = {
            "SUPABASE_URL": "https://owner.supabase.co",
            "SUPABASE_ANON_KEY": "sb_publishable_test_only",
            "NIMMY_AI_BASE_URL": "https://nimmy.example.invalid",
            "GEMINI_API_KEY": "private-provider-key",
            "SUPABASE_SERVICE_ROLE_KEY": "private-server-key",
            "NIMMY_SMOKE_ACCESS_TOKEN": "private-owner-token",
            "NIMMY_AI_GATEWAY_MODE": "full",
        }
        with patch.dict(os.environ, env):
            config = public_configuration()
        self.assertEqual(config["NIMMY_AI_GATEWAY_MODE"], "chat_only")
        self.assertEqual(config["NIMMY_VOICE_TRANSPORT"], "device")
        for name in ["GEMINI_API_KEY", "SUPABASE_SERVICE_ROLE_KEY", "NIMMY_SMOKE_ACCESS_TOKEN"]:
            self.assertNotIn(name, config)
            self.assertNotIn(env[name], json.dumps(config))


if __name__ == "__main__":
    unittest.main()
