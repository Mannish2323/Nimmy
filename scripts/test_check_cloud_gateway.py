"""Smoke-gate regressions with isolated HTTP fixtures, never a paid provider."""

import json
import unittest
from http.client import BadStatusLine, IncompleteRead
from unittest.mock import MagicMock, patch
from urllib.request import Request

from check_cloud_gateway import NoRedirect, ProbeError, request_json, run_checks


def answer():
    return {"reply": "Private response text", "session_id": "nimmy-deployment-smoke",
            "tool_calls": [], "tool_proposals": [], "requires_confirmation": False,
            "metadata": {"provider": "gemini", "model": "test-only-model",
                         "actions_executed": False}}


class GatewayProbeTests(unittest.TestCase):
    def probe(self, **overrides):
        calls = []
        def request(origin, path, *, token=None, body=None):
            calls.append((path, token, body))
            if path == "/health":
                return overrides.get("health", (200, {"service": "nimmy-cloud-gateway"}))
            if path == "/ready":
                return overrides.get("ready", (200, {"status": "configured"}))
            if token == "private-owner-token":
                return overrides.get("owner", (200, answer()))
            if token == "private-other-token":
                return 403, {}
            return 401, {}
        return request, calls

    def test_live_pass_requires_owner_answer_and_records_boundaries(self):
        request, calls = self.probe()
        result = run_checks("https://nimmy.example.invalid", request=request,
                            owner_token="private-owner-token", wrong_owner_token="private-other-token")
        self.assertTrue(result["requested_checks_passed"])
        self.assertTrue(result["live_provider_verified"])
        self.assertTrue(result["other_owner_verified"])
        self.assertFalse(result["android_verified"])
        self.assertEqual(len(calls), 6)
        serialized = json.dumps(result)
        for private in ["private-owner-token", "private-other-token", "Private response text"]:
            self.assertNotIn(private, serialized)

    def test_public_mode_never_calls_provider_or_claims_live_success(self):
        request, calls = self.probe()
        result = run_checks("https://nimmy.example.invalid", request=request,
                            public_only=True, owner_token="private-owner-token",
                            wrong_owner_token="private-other-token")
        self.assertTrue(result["requested_checks_passed"])
        self.assertFalse(result["live_provider_verified"])
        self.assertFalse(result["other_owner_verified"])
        self.assertFalse(any(token in {"private-owner-token", "private-other-token"}
                             for _, token, _ in calls))

    def test_missing_owner_fails_full_verification(self):
        request, _ = self.probe()
        result = run_checks("https://nimmy.example.invalid", request=request)
        self.assertFalse(result["requested_checks_passed"])
        self.assertFalse(result["live_provider_verified"])

    def test_unready_deployment_never_receives_owner_token(self):
        request, calls = self.probe(ready=(503, {"status": "unconfigured"}))
        result = run_checks("https://nimmy.example.invalid", request=request,
                            owner_token="private-owner-token", wrong_owner_token="private-other-token")
        self.assertFalse(result["requested_checks_passed"])
        self.assertFalse(any(token in {"private-owner-token", "private-other-token"}
                             for _, token, _ in calls))

    def test_invalid_provider_payloads_do_not_pass(self):
        invalid = [None, {}, answer() | {"reply": ""}, answer() | {"reply": "x" * 4001},
                   answer() | {"tool_proposals": [{"tool_name": "create_task"}]},
                   answer() | {"metadata": {"provider": "gemini", "actions_executed": True}}]
        for value in invalid:
            with self.subTest(payload=value):
                request, _ = self.probe(owner=(200, value))
                result = run_checks("https://nimmy.example.invalid", request=request,
                                    owner_token="private-owner-token")
                self.assertFalse(result["requested_checks_passed"])
                self.assertFalse(result["live_provider_verified"])

    def test_network_failure_is_machine_readable_and_cannot_pass(self):
        def request(*args, **kwargs):
            raise ProbeError("network_unavailable")
        result = run_checks("https://nimmy.example.invalid", request=request, public_only=True)
        self.assertFalse(result["requested_checks_passed"])
        self.assertFalse(result["live_provider_verified"])
        self.assertEqual(result["checks"][0]["error"], "network_unavailable")

    def test_redirects_do_not_forward_bearer_token(self):
        request = Request("https://nimmy.example.invalid", headers={"Authorization": "Bearer private"})
        self.assertIsNone(NoRedirect().redirect_request(
            request, None, 307, "redirect", {}, "https://untrusted.example.invalid"))

    def test_malformed_http_status_does_not_expose_remote_data(self):
        opener = MagicMock()
        opener.open.side_effect = BadStatusLine("remote-private-status")
        with patch("check_cloud_gateway.build_opener", return_value=opener):
            with self.assertRaises(ProbeError) as error:
                request_json("https://nimmy.example.invalid", "/ready")
        self.assertEqual(str(error.exception), "network_unavailable")

    def test_incomplete_response_is_a_sanitized_failure(self):
        response = MagicMock()
        response.code = 200
        response.read.side_effect = IncompleteRead(b"private partial body")
        opener = MagicMock()
        opener.open.return_value = response
        with patch("check_cloud_gateway.build_opener", return_value=opener):
            with self.assertRaises(ProbeError) as error:
                request_json("https://nimmy.example.invalid", "/ready")
        self.assertEqual(str(error.exception), "response_unavailable")


if __name__ == "__main__":
    unittest.main(verbosity=2)
