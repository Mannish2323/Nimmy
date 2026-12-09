"""Tests for query complexity scoring, trace recording/FTS search, and telemetry stats."""

from __future__ import annotations

from fastapi.testclient import TestClient

from app.main import app
from app.services.traces import score_complexity


client = TestClient(app)


def test_score_complexity_classifies_trivial_vs_complex_queries():
    simple = score_complexity("Hello Nimmy")
    assert simple.tier == "trivial"
    assert simple.score <= 0.12

    complex_q = score_complexity(
        "Step 1: explain and compare `def sync_memories():` vs `class LocalStore:` "
        "and calculate the trade-offs step-by-step and analyze probability."
    )
    assert complex_q.tier in ("complex", "very_complex")
    assert complex_q.signals["has_code"] is True
    assert complex_q.signals["has_reasoning"] is True
    assert complex_q.signals["has_math"] is True


def test_chat_records_user_scoped_trace_with_secret_redaction_and_stats():
    user_a = {"X-Nimmy-Device-Id": "trace_user_a"}
    user_b = {"X-Nimmy-Device-Id": "trace_user_b"}

    r1 = client.post(
        "/api/v1/chat",
        json={
            "session_id": "tr-1",
            "messages": [{"role": "user", "content": "Remind me tomorrow at 8 AM to test marathon key AIzaSyD1234567890abcdefGHIJKLMNOpqrstuv"}],
        },
        headers=user_a,
    )
    assert r1.status_code == 200
    meta = r1.json()["metadata"]
    assert "complexity_tier" in meta
    assert meta["latency_ms"] >= 0.0

    # User A sees trace via FTS5 search without raw API key
    traces_a = client.get("/api/v1/intelligence/traces?q=marathon", headers=user_a)
    assert traces_a.status_code == 200
    body_a = traces_a.json()
    assert body_a["count"] == 1
    assert "AIzaSy" not in body_a["traces"][0]["query"]
    assert "[REDACTED:google_api_key]" in body_a["traces"][0]["query"]

    # User B cannot see User A's traces
    traces_b = client.get("/api/v1/intelligence/traces?q=marathon", headers=user_b)
    assert traces_b.status_code == 200
    assert traces_b.json()["count"] == 0

    stats_a = client.get("/api/v1/intelligence/traces/stats", headers=user_a).json()
    assert stats_a["total_traces"] == 1
    assert len(stats_a["by_provider"]) == 1
