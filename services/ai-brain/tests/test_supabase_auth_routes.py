"""API and voice routes must share the same fail-closed identity boundary."""

import httpx
import pytest
from fastapi.testclient import TestClient

from app.config import settings
from app.main import app
from app.routers import voice

pytestmark = pytest.mark.auth_required


@pytest.fixture
def configured_auth(monkeypatch):
    monkeypatch.setattr(settings, "SUPABASE_URL", "https://fixture.supabase.co")
    monkeypatch.setattr(settings, "SUPABASE_ANON_KEY", "fixture-public-key")
    monkeypatch.setattr(settings, "NIMMY_OWNER_SUBJECTS", ("fixture-owner",))
    monkeypatch.setattr(settings, "NIMMY_ALLOW_LOCAL_BRAIN", True)
    monkeypatch.setattr(settings, "NIMMY_VOICE_ALLOW_LOCAL", True)
    monkeypatch.setattr(settings, "LIVEKIT_URL", "wss://fixture.livekit.cloud")
    monkeypatch.setattr(settings, "LIVEKIT_API_KEY", "fixture-key")
    monkeypatch.setattr(settings, "LIVEKIT_API_SECRET", "fixture-secret")

    def must_not_mint(*_args, **_kwargs):
        pytest.fail("Rejected identity must not mint a voice token")

    monkeypatch.setattr(voice, "build_voice_token", must_not_mint)


@pytest.mark.parametrize("path", ["/telemetry", "/api/v1/voice/token"])
@pytest.mark.parametrize(
    "upstream_status,identity,expected,code",
    [
        (200, [], 502, "auth_bad_response"),
        (200, {"id": None}, 502, "auth_bad_response"),
        (200, {"id": "fixture-owner", "is_anonymous": True}, 403, "anonymous_not_allowed"),
        (200, {"id": "other-owner"}, 403, "owner_not_allowed"),
        (401, {}, 401, "invalid_access_token"),
        (403, {}, 401, "invalid_access_token"),
        (429, {}, 503, "auth_unreachable"),
        (503, {}, 503, "auth_unreachable"),
    ],
)
def test_auth_failure_never_falls_back_to_local_mode(
    monkeypatch, configured_auth, path, upstream_status, identity, expected, code
):
    async def fake_upstream(*_args, **_kwargs):
        return httpx.Response(upstream_status, json=identity)

    monkeypatch.setattr(httpx.AsyncClient, "get", fake_upstream)
    client = TestClient(app)
    response = client.request(
        "POST" if path.endswith("/token") else "GET",
        path,
        headers={"Authorization": "Bearer fixture-token", "X-Nimmy-Device-Id": "fixture-device"},
    )
    assert response.status_code == expected
    assert response.json()["detail"]["code"] == code


def test_valid_owner_reaches_api(monkeypatch, configured_auth):
    async def fake_upstream(*_args, **_kwargs):
        return httpx.Response(200, json={"id": "fixture-owner", "is_anonymous": False})

    monkeypatch.setattr(httpx.AsyncClient, "get", fake_upstream)
    response = TestClient(app).get("/telemetry", headers={"Authorization": "Bearer fixture-token"})
    assert response.status_code == 200
    assert response.json()["user_scope"] == "fixture-owner"
    assert response.json()["auth_mode"] == "supabase"
