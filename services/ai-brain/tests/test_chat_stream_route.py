"""Integration gates for the real FastAPI app; no credentials or live calls."""
import json
from datetime import datetime, timezone, timedelta

import pytest
from fastapi.testclient import TestClient
from jose import jwt

from app.config import settings
from app.main import app
from app.routers import chat_stream
from app.schemas import ChatResponse


@pytest.fixture(autouse=True)
def reset_stream_rate_limit():
    chat_stream._limiter.reset()


def headers(monkeypatch, subject="owner-test"):
    monkeypatch.setattr(settings, "JWT_SECRET", "test-only-integration-signing-value")
    monkeypatch.setattr(settings, "NIMMY_OWNER_SUBJECTS", (subject,))
    token = jwt.encode({"sub": subject, "exp": datetime.now(timezone.utc) + timedelta(minutes=2)},
                       settings.JWT_SECRET, algorithm="HS256")
    return {"Authorization": f"Bearer {token}"}


def payload(text):
    return {"messages": [{"role": "user", "content": text}], "session_id": "test-stream"}


def test_stream_rejects_device_namespace_even_when_enabled():
    response = TestClient(app).post("/api/v1/chat/stream", json=payload("Explain gravity"),
                                    headers={"X-Nimmy-Device-Id": "test-device"})
    assert response.status_code == 401


@pytest.mark.auth_required
def test_invalid_bearer_and_unapproved_owner_fail_closed(monkeypatch):
    client = TestClient(app)
    valid = headers(monkeypatch)
    assert client.post("/api/v1/chat/stream", json=payload("Explain gravity"),
                       headers={"Authorization": "Bearer invalid"}).status_code == 401
    monkeypatch.setattr(settings, "NIMMY_OWNER_SUBJECTS", ("another-owner",))
    assert client.post("/api/v1/chat/stream", json=payload("Explain gravity"), headers=valid).status_code == 403


@pytest.mark.auth_required
def test_stream_requires_explicit_owner_policy(monkeypatch):
    valid = headers(monkeypatch)
    monkeypatch.setattr(settings, "NIMMY_OWNER_SUBJECTS", ())
    response = TestClient(app).post("/api/v1/chat/stream", json=payload("Explain gravity"),
                                    headers=valid)
    assert response.status_code == 503


@pytest.mark.auth_required
def test_general_stream_has_no_tool_proposals_or_private_context(monkeypatch):
    def config(_):
        return [object()]
    async def fake_events(providers, prompt):
        assert prompt == "Explain gravity"
        yield {"type": "delta", "text": "Gravity"}
        yield {"type": "done", "provider": "ollama", "model": "test"}
    monkeypatch.setattr(chat_stream, "configured_providers", config)
    monkeypatch.setattr(chat_stream, "answer_events", fake_events)
    body = payload("Explain gravity")
    body["context"] = {"retrieved_memories": [{"content": "PRIVATE-TEST"}]}
    response = TestClient(app).post("/api/v1/chat/stream", json=body, headers=headers(monkeypatch))
    assert response.status_code == 200
    events = [json.loads(line) for line in response.text.splitlines()]
    assert [event["type"] for event in events] == ["delta", "done"]
    assert "PRIVATE-TEST" not in response.text


@pytest.mark.auth_required
def test_personal_action_retains_controlled_chat_response(monkeypatch):
    async def controlled(body, auth):
        assert auth.user_id == "owner-test"
        assert body.messages[-1].content == "Remind me tomorrow"
        return ChatResponse(reply="What time?", intent="reminder_creation", session_id="test-stream",
                            clarification="What time?")
    monkeypatch.setattr(chat_stream, "handle_chat", controlled)
    response = TestClient(app).post("/api/v1/chat/stream", json=payload("Remind me tomorrow"),
                                    headers=headers(monkeypatch))
    event = json.loads(response.text)
    assert event["type"] == "final" and event["response"]["clarification"] == "What time?"


@pytest.mark.auth_required
def test_no_configuration_reports_real_failure(monkeypatch):
    response = TestClient(app).post("/api/v1/chat/stream", json=payload("Explain gravity"),
                                    headers=headers(monkeypatch))
    assert json.loads(response.text) == {"type": "error", "code": "not_configured", "partial": False}
