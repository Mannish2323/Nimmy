"""No external network, no paid audio: mock identity only, mint real scoped JWT."""
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
import importlib.util
import jwt
import httpx
from fastapi.testclient import TestClient

import app as gateway
from livekit_tokens import TokenRateLimiter

SUB = "f2b473c7-1111-4040-8888-aabbccddeeff"
OTHER = "a2b473c7-1111-4040-8888-aabbccddeeff"
ENV = {"SUPABASE_URL":"https://example.supabase.co",
       "SUPABASE_PUBLISHABLE_KEY":"sb_publishable_test",
       "NIMMY_OWNER_EMAIL":"owner@example.test",
       "NIMMY_OWNER_SUBJECT":SUB,
       "LIVEKIT_URL":"wss://example.livekit.cloud",
       "LIVEKIT_API_KEY":"test-key",
       "LIVEKIT_API_SECRET":"dummy-secret-for-local-tests-only-123456789",
       "NIMMY_VOICE_TOKEN_TTL_SECONDS":"300"}
ROUTE = "/api/v1/voice/token?mode=realtime"
OWNER = {"id":SUB,"email":"owner@example.test","email_confirmed_at":"2026-12-01T12:00:00Z",
         "role":"authenticated","is_anonymous":False}
HEADERS = {"Authorization":"Bearer fixture-token"}

class VoiceGateway(unittest.TestCase):
    def setUp(self):
        self.config = patch.dict(os.environ,ENV,clear=True)
        self.config.start()
        self.addCleanup(self.config.stop)
        self.client = TestClient(gateway.app)
        self.addCleanup(self.client.close)
        gateway.app.state.rate_limit = TokenRateLimiter(limit=6)
        self.return_status = 200
        self.user = OWNER.copy()
        self.seen = []
        def respond(req):
            self.seen.append((str(req.url),req.headers.get("authorization")))
            return httpx.Response(self.return_status,json=self.user)
        gateway.app.state.test_transport = httpx.MockTransport(respond)
        self.addCleanup(lambda: delattr(gateway.app.state,"test_transport"))

    def test_health_and_readiness_are_not_live_call_evidence(self):
        self.assertEqual(self.client.get("/health").json()["status"],"ok")
        response = self.client.get("/ready")
        self.assertEqual(response.status_code,200)
        self.assertFalse(response.json()["live_verified"])
        self.assertEqual(response.headers["Cache-Control"],"no-store")

    def test_missing_and_wrong_scheme_rejected_without_upstream(self):
        self.assertEqual(self.client.post(ROUTE).status_code,401)
        self.assertEqual(self.client.post(ROUTE,headers={"Authorization":"Basic test"}).status_code,401)
        self.assertEqual(self.seen,[])

    def test_missing_signing_env_fails_closed(self):
        with patch.dict(os.environ,{"LIVEKIT_API_SECRET":""}):
            self.assertEqual(self.client.get("/ready").status_code,503)
            self.assertEqual(self.client.post(ROUTE,headers=HEADERS).status_code,503)
            self.assertEqual(self.seen,[])

    def test_wrong_mode_cannot_dispatch_command_worker(self):
        self.assertEqual(self.client.post("/api/v1/voice/token",headers=HEADERS).status_code,400)
        self.assertEqual(self.seen,[])

    def test_invalid_token_and_upstream_outage_are_distinct(self):
        self.return_status = 401
        self.assertEqual(self.client.post(ROUTE,headers=HEADERS).status_code,401)
        self.return_status = 503
        self.assertEqual(self.client.post(ROUTE,headers=HEADERS).status_code,503)

    def test_redirect_does_not_forward_authorization(self):
        gateway.app.state.test_transport = httpx.MockTransport(
            lambda req: httpx.Response(302,headers={"location":"https://untrusted.example.test"}))
        self.assertEqual(self.client.post(ROUTE,headers=HEADERS).status_code,503)

    def test_rejects_other_owner_even_if_request_claims_owner(self):
        self.user.update(id=OTHER,email="other@example.test")
        response = self.client.post(ROUTE,headers=HEADERS,json={"user_id":SUB,"email":"owner@example.test"})
        self.assertEqual(response.status_code,403)

    def test_rejects_subject_swap_unconfirmed_and_anonymous(self):
        for change in ({"id":OTHER},{"email_confirmed_at":None},{"is_anonymous":True},
                       {"role":"anon"},{"email":"other@example.test"}):
            self.user = {**OWNER, **change}
            self.assertEqual(self.client.post(ROUTE,headers=HEADERS).status_code,403)

    def test_verified_owner_gets_unique_room_scoped_real_signed_jwt(self):
        first = self.client.post(ROUTE,headers=HEADERS)
        second = self.client.post(ROUTE,headers=HEADERS)
        self.assertEqual(first.status_code,200,first.text)
        self.assertEqual(second.status_code,200)
        result = first.json()
        self.assertNotEqual(second.json()["room"],result["room"])
        self.assertEqual(result["agent_name"],"Nimmy")
        self.assertEqual(result["identity"],"user-"+SUB)
        self.assertEqual(first.headers["cache-control"],"no-store")
        self.assertNotIn(ENV["LIVEKIT_API_SECRET"],first.text)
        payload = jwt.decode(result["token"],ENV["LIVEKIT_API_SECRET"],
            algorithms=["HS256"],issuer=ENV["LIVEKIT_API_KEY"])
        self.assertEqual(payload["sub"],result["identity"])
        self.assertEqual(payload["video"]["room"],result["room"])
        self.assertTrue(payload["video"]["roomJoin"])
        self.assertFalse(payload["video"]["canPublishData"])
        self.assertEqual(payload["video"]["canPublishSources"],["microphone"])
        self.assertEqual(len(payload["roomConfig"]["agents"]),1)
        self.assertEqual(payload["roomConfig"]["agents"][0]["agentName"],"Nimmy")
        self.assertEqual(payload["exp"]-payload["nbf"],300)

    def test_in_process_token_limit_is_enforced(self):
        for _ in range(6):
            self.assertEqual(self.client.post(ROUTE,headers=HEADERS).status_code,200)
        self.assertEqual(self.client.post(ROUTE,headers=HEADERS).status_code,429)

    def test_non_public_supabase_key_rejected(self):
        with patch.dict(os.environ,{"SUPABASE_PUBLISHABLE_KEY":"sb_secret_test"}):
            self.assertEqual(self.client.get("/ready").status_code,503)

    def test_bad_livekit_origin_rejected(self):
        with patch.dict(os.environ,{"LIVEKIT_URL":"ws://example.test"}):
            self.assertEqual(self.client.get("/ready").status_code,503)

if __name__ == "__main__":
    unittest.main()
