"""Voice token issuance tests.

These tests do not need LiveKit credentials. The JWT construction test is
skipped automatically when the optional ``livekit-api`` package is absent.
"""

from __future__ import annotations

import base64
import json

import pytest

from app.services.livekit_tokens import (
    InvalidIdentityError,
    TokenRateLimiter,
    VoiceNotConfigured,
    VoiceTokenConfig,
    build_voice_token,
    resolve_identity,
)


def config(**overrides):
    values = {
        "url": "wss://example.livekit.cloud",
        "api_key": "test-key",
        "api_secret": "test-secret-that-is-long-enough-for-hs256",
        "agent_name": "nimmy-voice",
        "ttl_seconds": 600,
    }
    values.update(overrides)
    return VoiceTokenConfig(**values)


def test_authenticated_identity_is_opaque_and_sanitized():
    assert resolve_identity(
        user_id="8f14e45f-ea1d-4b2e-9d2d-1234567890ab", device_id=None
    ) == "user-8f14e45f-ea1d-4b2e-9d2d-1234567890ab"
    assert resolve_identity(user_id="a/b c", device_id=None) == "user-abc"


def test_local_identity_requires_valid_device_id():
    assert resolve_identity(user_id=None, device_id="device_1234") == "local-device_1234"
    with pytest.raises(InvalidIdentityError):
        resolve_identity(user_id=None, device_id="short")
    with pytest.raises(InvalidIdentityError):
        resolve_identity(user_id=None, device_id=None)


def test_missing_livekit_settings_fail_closed():
    with pytest.raises(VoiceNotConfigured):
        config(api_secret="").validate()
    with pytest.raises(VoiceNotConfigured):
        config(ttl_seconds=30).validate()


def test_rate_limiter_is_a_sliding_window():
    now = [1000.0]
    limiter = TokenRateLimiter(limit=2, window_seconds=60, clock=lambda: now[0])

    assert limiter.allow("user-a") is True
    assert limiter.allow("user-a") is True
    assert limiter.allow("user-a") is False
    assert limiter.allow("user-b") is True

    now[0] += 61
    assert limiter.allow("user-a") is True


def test_token_contains_scoped_grant_and_agent_dispatch():
    pytest.importorskip("livekit")
    issued = build_voice_token(config(), user_id="abc123", device_id=None)

    assert issued.identity == "user-abc123"
    assert issued.room.startswith("nimmy-user-abc123-")
    assert issued.agent_name == "nimmy-voice"

    payload = json.loads(
        base64.urlsafe_b64decode(issued.token.split(".")[1] + "==")
    )
    assert payload["video"]["room"] == issued.room
    assert payload["video"]["roomJoin"] is True
    assert payload["sub"] == issued.identity
    # Room-agent dispatch is embedded in the token; the exact JSON field name
    # is owned by livekit-api, so assert the dispatch payload is present.
    encoded_claims = json.dumps(payload)
    assert "nimmy-voice" in encoded_claims
    assert "nimmy-mobile" in encoded_claims


def test_realtime_never_issues_local_room():
    with pytest.raises(InvalidIdentityError):
        build_voice_token(config(agent_name="Nimmy"), user_id=None, device_id="device_1234")


def test_realtime_dispatch_is_voice_only():
    pytest.importorskip("livekit")
    issued = build_voice_token(config(agent_name="Nimmy"), user_id="owner")
    payload = json.loads(base64.urlsafe_b64decode(issued.token.split(".")[1] + "=="))
    assert payload["video"]["room"] == issued.room
    assert payload["video"]["canPublishSources"] == ["microphone"]
    assert payload["video"]["canPublishData"] is False
    assert payload["roomConfig"]["agents"][0]["agentName"] == "Nimmy"
    assert issued.identity == "user-owner"
