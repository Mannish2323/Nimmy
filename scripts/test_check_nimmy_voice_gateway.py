import json
import unittest
from check_nimmy_voice_gateway import run_checks

class GatewayProbe(unittest.TestCase):
    def test_public_check_never_claims_owner_or_live_audio(self):
        def req(origin,path,token=None,post=False):
            if path=="/health":return 200,{"service":"nimmy-voice-gateway"}
            if path=="/ready":return 200,{"status":"configured"}
            return 401,{}
        report=run_checks("https://gateway.example.test",request=req)
        self.assertTrue(report["passed"])
        self.assertFalse(report["owner_token_verified"])
        self.assertFalse(report["live_audio_verified"])

    def test_owner_and_wrong_owner_checks_redact_tokens(self):
        def req(origin,path,token=None,post=False):
            if path=="/health":return 200,{"service":"nimmy-voice-gateway"}
            if path=="/ready":return 200,{"status":"configured"}
            if token=="owner-secret":
                return 200,dict(agent_name="Nimmy",token="a.secret.b",room="room",identity="id",expires_at="now",url="wss://x")
            return (403 if token=="other-secret" else 401),{}
        report=run_checks("https://gateway.example.test",request=req,owner_token="owner-secret",wrong_owner_token="other-secret")
        self.assertTrue(report["passed"])
        self.assertTrue(report["owner_token_verified"])
        self.assertFalse(report["live_audio_verified"])
        self.assertNotIn("secret",json.dumps(report))

    def test_bad_configuration_blocks_owner_probe(self):
        def req(origin,path,token=None,post=False):
            if path=="/health":return 200,{"service":"nimmy-voice-gateway"}
            if path=="/ready":return 503,{}
            self.assertIsNone(token)
            return 401,{}
        report=run_checks("https://gateway.example.test",request=req,owner_token="private")
        self.assertFalse(report["passed"])
        self.assertFalse(report["owner_token_verified"])

if __name__=="__main__":unittest.main()
