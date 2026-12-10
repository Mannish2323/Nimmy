"""
Comprehensive Cognitive OS, Tool Gate, Security, Persistence, and NLU Tests
for Nimmy AI Brain.
"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from unittest.mock import AsyncMock, patch

import pytest
from fastapi.testclient import TestClient
from jose import jwt

from app.config import settings
from app.main import app
from app.services.storage_store import nimmy_store


@pytest.fixture(autouse=True)
def isolated_db(tmp_path):
    db_file = tmp_path / "test_nimmy.db"
    nimmy_store.reconfigure(str(db_file))
    yield db_file


client = TestClient(app)


def test_chat_proposes_reminder_requires_confirmation_and_executes_idempotently():
    headers = {"X-Nimmy-Device-Id": "device_alpha_01"}
    chat_res = client.post(
        "/api/v1/chat",
        json={"messages": [{"role": "user", "content": "Remind me tomorrow at 9 AM to review Nimmy PR"}]},
        headers=headers,
    )
    assert chat_res.status_code == 200
    body = chat_res.json()
    assert body["intent"] == "reminder_creation"
    assert body["requires_confirmation"] is True
    assert len(body["tool_proposals"]) == 1

    prop = body["tool_proposals"][0]
    assert prop["tool_name"] == "create_reminder"

    # Before confirmation: nothing persisted in agenda
    agenda_before = client.get("/api/v1/tools/agenda", headers=headers).json()
    assert len(agenda_before["reminders"]) == 0

    # Unconfirmed execution MUST be denied
    unconfirmed = client.post(
        "/api/v1/tools/execute",
        json={
            "request_id": prop["request_id"],
            "tool_name": prop["tool_name"],
            "arguments": prop["arguments"],
            "confirmed": False,
        },
        headers=headers,
    )
    assert unconfirmed.status_code == 200
    assert unconfirmed.json()["success"] is False

    # Host review now needs the immutable argument hash and bound nonce.
    approval = client.post(
        f"/api/v1/tools/proposals/{prop['request_id']}/approve",
        json={"arguments_hash": prop["arguments_hash"]}, headers=headers,
    )
    assert approval.status_code == 200
    approval_token = approval.json()["approval_token"]

    # Confirmed execution persists and writes audit trail
    confirmed = client.post(
        "/api/v1/tools/execute",
        json={
            "request_id": prop["request_id"],
            "tool_name": prop["tool_name"],
            "arguments": prop["arguments"],
            "confirmed": True,
            "approval_token": approval_token,
        },
        headers=headers,
    )
    assert confirmed.status_code == 200
    exec_data = confirmed.json()
    assert exec_data["success"] is True
    assert exec_data["was_duplicate"] is False
    assert exec_data["record_id"] is not None

    # Duplicate retry with same request_id is idempotent
    dup = client.post(
        "/api/v1/tools/execute",
        json={
            "request_id": prop["request_id"],
            "tool_name": prop["tool_name"],
            "arguments": prop["arguments"],
            "confirmed": True,
            "approval_token": approval_token,
        },
        headers=headers,
    )
    assert dup.json()["was_duplicate"] is True

    agenda_after = client.get("/api/v1/tools/agenda", headers=headers).json()
    assert len(agenda_after["reminders"]) == 1
    assert agenda_after["reminders"][0]["title"] == "Review Nimmy PR"

    audits = client.get("/api/v1/tools/audit", headers=headers).json()
    statuses = [a["status"] for a in audits]
    assert "proposed" in statuses
    assert "confirmed" in statuses
    assert "executed" in statuses


def test_hinglish_nlu_and_ambiguous_time_clarification():
    headers = {"X-Nimmy-Device-Id": "device_hinglish_01"}

    # Ambiguous AM/PM asks for clarification instead of guessing
    ambig = client.post(
        "/api/v1/chat",
        json={"messages": [{"role": "user", "content": "Remind me tomorrow at 9 to call Aman"}]},
        headers=headers,
    )
    assert ambig.status_code == 200
    assert ambig.json()["clarification"] is not None
    assert "AM or PM" in ambig.json()["clarification"]

    # Hinglish reminder with period ('kal subah 9 baje')
    hi_rem = client.post(
        "/api/v1/chat",
        json={"messages": [{"role": "user", "content": "Nimmy mujhe yaad dilao kal subah 9 baje paani peena"}]},
        headers=headers,
    )
    assert hi_rem.status_code == 200
    assert hi_rem.json()["intent"] == "reminder_creation"
    assert len(hi_rem.json()["tool_proposals"]) == 1

    # Hinglish urgent task creation
    hi_task = client.post(
        "/api/v1/chat",
        json={"messages": [{"role": "user", "content": "Task banao deploy FastAPI urgently"}]},
        headers=headers,
    )
    assert hi_task.status_code == 200
    prop = hi_task.json()["tool_proposals"][0]
    assert prop["tool_name"] == "create_task"
    assert prop["arguments"]["priority"] == "urgent"


def test_self_correction_turn_updates_previous_proposal_and_learns():
    headers = {"X-Nimmy-Device-Id": "device_corr_01"}

    # Turn 1: User creates reminder proposal at 8 PM
    r1 = client.post(
        "/api/v1/chat",
        json={
            "session_id": "sess-corr",
            "messages": [{"role": "user", "content": "Remind me tomorrow at 8 PM to take medicine"}],
        },
        headers=headers,
    )
    assert r1.status_code == 200
    orig_time = r1.json()["tool_proposals"][0]["arguments"]["scheduled_at"]

    # Turn 2: User corrects time in next turn ("No, tomorrow at 9 PM")
    r2 = client.post(
        "/api/v1/chat",
        json={
            "session_id": "sess-corr",
            "messages": [
                {"role": "user", "content": "Remind me tomorrow at 8 PM to take medicine"},
                {"role": "assistant", "content": r1.json()["reply"]},
                {"role": "user", "content": "No, tomorrow at 9 PM"},
            ],
        },
        headers=headers,
    )
    assert r2.status_code == 200
    b2 = r2.json()
    assert b2["intent"] == "correction"
    assert b2["requires_confirmation"] is True
    new_time = b2["tool_proposals"][0]["arguments"]["scheduled_at"]
    assert new_time != orig_time


def test_what_happened_returns_empty_truthfully_then_real_persisted_items():
    headers = {"X-Nimmy-Device-Id": "device_timeline_01"}

    # Before any action: NO fake hardcoded engineering events!
    empty_tl = client.post(
        "/api/v1/intelligence/what-happened",
        json={"target_date": "today"},
        headers=headers,
    )
    assert empty_tl.status_code == 200
    assert empty_tl.json()["total_events"] == 0
    assert "No recorded" in empty_tl.json()["summary"]

    # Create a real task & confirm it
    t_res = client.post(
        "/api/v1/tasks",
        json={"title": "Verify real timeline", "priority": "high"},
        headers=headers,
    )
    assert t_res.status_code == 200

    # Now timeline shows the real task
    real_tl = client.post(
        "/api/v1/intelligence/what-happened",
        json={"target_date": "today"},
        headers=headers,
    )
    assert real_tl.status_code == 200
    data = real_tl.json()
    assert data["total_events"] >= 1
    titles = [ev["title"] for ev in data["events"]]
    assert "Verify real timeline" in titles


def test_recording_extraction_and_7_day_retention_true_deletion():
    headers = {"X-Nimmy-Device-Id": "device_rec_01"}
    ext = client.post(
        "/api/v1/intelligence/recording/extract-candidates",
        json={
            "title": "Product Sync",
            "transcript": "We decided to ship phase 5 today. We need to submit tests by Friday. What if we add Hindi voice tips?",
            "retention_status": "temporary",
        },
        headers=headers,
    )
    assert ext.status_code == 200
    body = ext.json()
    assert body["recording_id"] is not None
    assert body["retention_status"] == "temporary"
    assert body["expires_at"] is not None
    assert all(c["requires_user_confirmation"] is True for c in body["candidates"])

    # Nothing created in tasks automatically from recording transcript!
    assert len(client.get("/api/v1/tasks", headers=headers).json()) == 0

    # Simulate expiry > 7 days and verify true DB deletion
    future_cutoff = (datetime.now(timezone.utc) + timedelta(days=8)).isoformat()
    deleted = nimmy_store.purge_expired_recordings(user_id="local-device_rec_01", now_iso=future_cutoff)
    assert deleted == 1
    assert len(nimmy_store.list_recordings("local-device_rec_01")) == 0


def test_security_user_isolation_and_invalid_tokens(monkeypatch):
    # 1. Cross-device isolation even if client tries to forge user_id in JSON body
    user_a = {"X-Nimmy-Device-Id": "device_user_A"}
    user_b = {"X-Nimmy-Device-Id": "device_user_B"}

    m = client.post(
        "/api/v1/memory",
        json={"category": "preference", "content": "User A secret preference: tea at 4 PM"},
        headers=user_a,
    )
    assert m.status_code == 200
    mem_id = m.json()["id"]

    # User B cannot see or delete User A's memory, even passing user_id in chat body
    b_list = client.get("/api/v1/memory", headers=user_b).json()
    assert all(item["id"] != mem_id for item in b_list)

    b_del = client.delete(f"/api/v1/memory/{mem_id}", headers=user_b)
    assert b_del.status_code == 404

    b_chat = client.post(
        "/api/v1/chat",
        json={
            "user_id": "local-device_user_A",
            "messages": [{"role": "user", "content": "What do you know about tea?"}],
        },
        headers=user_b,
    )
    assert b_chat.status_code == 200
    assert "User A secret preference" not in b_chat.json()["reply"]

    # 2. Invalid Bearer token always rejected with 401
    bad_token = client.post(
        "/api/v1/chat",
        json={"messages": [{"role": "user", "content": "Hello"}]},
        headers={"Authorization": "Bearer not.a.valid.jwt"},
    )
    assert bad_token.status_code == 401

    # 3. Valid JWT scopes strictly to `sub` claim
    monkeypatch.setattr(settings, "JWT_SECRET", "test-secret-for-unit-tests-only")
    valid_jwt = jwt.encode({"sub": "auth-user-999"}, settings.JWT_SECRET, algorithm="HS256")
    jwt_headers = {"Authorization": f"Bearer {valid_jwt}"}
    jwt_mem = client.post(
        "/api/v1/memory",
        json={"category": "goal", "content": "Run a 10K marathon"},
        headers=jwt_headers,
    )
    assert jwt_mem.status_code == 200
    assert jwt_mem.json()["user_id"] == "auth-user-999"

    # 4. Fail-closed when NIMMY_ALLOW_LOCAL_BRAIN is disabled
    monkeypatch.setattr(settings, "NIMMY_ALLOW_LOCAL_BRAIN", False)
    anon = client.get("/api/v1/memory")
    assert anon.status_code == 401


def test_ai_inference_cannot_be_stored_as_fact_without_confirmation():
    res = client.post(
        "/api/v1/memory",
        json={
            "category": "knowledge",
            "content": "Unverified AI guess",
            "source_type": "external_knowledge",
            "confidence": 0.30,
            "user_confirmed": False,
        },
        headers={"X-Nimmy-Device-Id": "device_inf_01"},
    )
    assert res.status_code == 400


@pytest.mark.anyio
async def test_gemini_function_calling_read_only_and_proposal_flow(monkeypatch):
    monkeypatch.setattr(settings, "NIMMY_LLM_PROVIDER", "gemini")
    monkeypatch.setattr(settings, "GEMINI_MODEL", "gemini-3.5-flash-lite")
    monkeypatch.setattr(settings, "GEMINI_API_KEY", "fake-test-gemini-key")
    headers = {"X-Nimmy-Device-Id": "device_gem_01"}

    # Seed a confirmed memory for this user
    client.post(
        "/api/v1/memory",
        json={"category": "preference", "content": "User prefers green tea in the morning"},
        headers=headers,
    )

    # Mock Gemini HTTP responses: first a read-only search_memory call, then a state-changing create_reminder call
    mock_responses = [
        {
            "candidates": [
                {
                    "content": {
                        "parts": [
                            {"functionCall": {"name": "search_memory", "args": {"query": "tea"}}}
                        ]
                    }
                }
            ]
        },
        {
            "candidates": [
                {
                    "content": {
                        "parts": [
                            {
                                "functionCall": {
                                    "name": "create_reminder",
                                    "args": {
                                        "title": "Drink green tea",
                                        "scheduled_at": (datetime.now(timezone.utc) + timedelta(hours=3)).isoformat(),
                                    },
                                }
                            },
                            {"text": "I checked your tea preference and prepared a reminder to drink green tea. Please confirm."},
                        ]
                    }
                }
            ]
        },
    ]

    call_idx = {"i": 0}

    class FakeResp:
        def __init__(self, payload):
            self._payload = payload

        def raise_for_status(self):
            return None

        def json(self):
            return self._payload

    async def fake_post(self, url, json=None, **kwargs):
        idx = call_idx["i"]
        call_idx["i"] += 1
        return FakeResp(mock_responses[idx])

    with patch("httpx.AsyncClient.post", new=fake_post):
        res = client.post(
            "/api/v1/chat",
            json={"messages": [{"role": "user", "content": "Remind me to have my preferred morning drink in 3 hours"}]},
            headers=headers,
        )

    assert res.status_code == 200
    data = res.json()
    assert data["metadata"]["provider"] == "gemini"
    assert data["requires_confirmation"] is True
    assert data["tool_proposals"][0]["tool_name"] == "create_reminder"
    assert data["tool_proposals"][0]["arguments"]["title"] == "Drink green tea"
    # Verify Gemini did NOT write directly to reminders table before user confirmation
    assert len(client.get("/api/v1/tools/agenda", headers=headers).json()["reminders"]) == 0
