"""Offline tests for public build configuration validation."""
import base64
import json
import os
from pathlib import Path
import stat
import tempfile
import unittest
from unittest.mock import patch

from build_cloud_apk import https_url, public_key, public_configuration, write_public_configuration, main


def sample_token(role):
    claims = base64.urlsafe_b64encode(json.dumps({"role": role}).encode()).decode().rstrip("=")
    return f"test.{claims}.test"


class CloudBuildConfigTests(unittest.TestCase):
    def test_full_voice_is_explicit_and_keeps_commands_local(self):
        with patch.dict(os.environ, {
            "SUPABASE_URL": "https://owner.example.org",
            "SUPABASE_ANON_KEY": "sb_publishable_fixture",
            "NIMMY_AI_BASE_URL": "https://brain.example.org",
            "LIVEKIT_API_SECRET": "excluded",
        }):
            config = public_configuration(full_voice=True)
            self.assertEqual(config["NIMMY_AI_GATEWAY_MODE"], "full")
            self.assertEqual(config["NIMMY_VOICE_TRANSPORT"], "device")
            self.assertNotIn("excluded", json.dumps(config))
            self.assertEqual(public_configuration()["NIMMY_AI_GATEWAY_MODE"], "chat_only")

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

    def test_ci_writer_creates_private_file_without_running_build_or_requests(self):
        env = {
            "SUPABASE_URL": "https://owner.supabase.co",
            "SUPABASE_ANON_KEY": "sb_publishable_test_only",
            "NIMMY_AI_BASE_URL": "https://nimmy.example.invalid",
            "GEMINI_API_KEY": "must-never-enter-dart",
        }
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "public configuration.json"
            with patch.dict(os.environ, env), patch("sys.argv", ["build_cloud_apk.py", "--write-config", str(path)]), \
                    patch("build_cloud_apk.subprocess.run") as run, \
                    patch("build_cloud_apk.subprocess.check_output") as output:
                main()
                run.assert_not_called()
                output.assert_not_called()
            config = json.loads(path.read_text())
            self.assertEqual(config["NIMMY_AI_GATEWAY_MODE"], "chat_only")
            self.assertEqual(config["NIMMY_VOICE_TRANSPORT"], "device")
            self.assertNotIn("must-never-enter-dart", path.read_text())
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)

    def test_ci_writer_does_not_replace_existing_file_or_follow_symlink(self):
        with tempfile.TemporaryDirectory() as tmp:
            existing = Path(tmp) / "existing.json"
            existing.write_text("keep this file")
            link = Path(tmp) / "linked.json"
            link.symlink_to(existing)
            for path in (existing, link):
                with self.subTest(path=path), self.assertRaises(FileExistsError):
                    write_public_configuration(path, {"public": "value"})
            self.assertEqual(existing.read_text(), "keep this file")

    def test_ci_writer_rejects_server_key_before_creating_file(self):
        env = {
            "SUPABASE_URL": "https://owner.supabase.co",
            "SUPABASE_ANON_KEY": sample_token("service_role"),
            "NIMMY_AI_BASE_URL": "https://nimmy.example.invalid",
        }
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "public.json"
            with patch.dict(os.environ, env), patch("sys.argv", ["build_cloud_apk.py", "--write-config", str(path)]):
                with self.assertRaises(SystemExit):
                    main()
            self.assertFalse(path.exists())


if __name__ == "__main__":
    unittest.main()
