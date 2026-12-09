"""Tests for OpenJarvis-derived local-first inference engines (Ollama & OpenAI-compat)."""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from unittest.mock import patch

import httpx
import pytest
from fastapi.testclient import TestClient

from app.config import settings
from app.main import app
from app.services.inference import OllamaEngine, OpenAICompatEngine, to_openai_tools
from app.services.inference.base import is_control_token_only_args


client = TestClient(app)


def test_to_openai_tools_and_qwen_control_token_filter():
    converted = to_openai_tools(
        [
            {
                "name": "create_reminder",
                "description": "Create reminder",
                "parameters": {
                    "type": "OBJECT",
                    "properties": {"title": {"type": "STRING"}},
                    "required": ["title"],
                },
            }
        ]
    )
    assert converted[0]["type"] == "function"
    assert converted[0]["function"]["parameters"]["type"] == "object"
    assert converted[0]["function"]["parameters"]["properties"]["title"]["type"] == "string"

    assert is_control_token_only_args({"command": "/no_think"}) is True
    assert is_control_token_only_args('{"command": "/think"}') is True
    assert is_control_token_only_args({"title": "Drink water"}) is False


@pytest.mark.anyio
async def test_ollama_engine_read_only_then_proposal_without_db_mutation(monkeypatch):
    monkeypatch.setattr(settings, "NIMMY_LLM_PROVIDER", "ollama")
    monkeypatch.setattr(settings, "OLLAMA_HOST", "http://127.0.0.1:11434")
    monkeypatch.setattr(settings, "OLLAMA_MODEL", "qwen3:8b")
    headers = {"X-Nimmy-Device-Id": "device_ollama_01"}

    client.post(
        "/api/v1/memory",
        json={"category": "preference", "content": "User prefers black coffee before standup"},
        headers=headers,
    )

    future_ts = (datetime.now(timezone.utc) + timedelta(hours=2)).isoformat()
    mock_payloads = [
        {
            "message": {
                "role": "assistant",
                "content": "",
                "tool_calls": [
                    {"function": {"name": "search_memory", "arguments": {"query": "coffee"}}},
                    {"function": {"name": "search_memory", "arguments": {"query": "/no_think"}}},
                ],
            },
            "prompt_eval_count": 40,
            "eval_count": 12,
        },
        {
            "message": {
                "role": "assistant",
                "content": "I prepared your coffee reminder. Please confirm.",
                "tool_calls": [
                    {
                        "function": {
                            "name": "create_reminder",
                            "arguments": {"title": "Black coffee", "scheduled_at": future_ts},
                        }
                    }
                ],
            },
            "prompt_eval_count": 65,
            "eval_count": 20,
        },
    ]
    idx = {"i": 0}

    class FakeResp:
        def __init__(self, payload):
            self._payload = payload

        def raise_for_status(self):
            return None

        def json(self):
            return self._payload

    async def fake_post(self, url, json=None, **kwargs):
        assert url == "http://127.0.0.1:11434/api/chat"
        payload = mock_payloads[idx["i"]]
        idx["i"] += 1
        return FakeResp(payload)

    with patch("httpx.AsyncClient.post", new=fake_post):
        resp = client.post(
            "/api/v1/chat",
            json={"messages": [{"role": "user", "content": "Remind me for my standup drink"}]},
            headers=headers,
        )

    assert resp.status_code == 200
    data = resp.json()
    assert data["metadata"]["provider"] == "ollama"
    assert data["metadata"]["model"] == "qwen3:8b"
    assert data["requires_confirmation"] is True
    assert data["tool_proposals"][0]["tool_name"] == "create_reminder"
    assert data["tool_proposals"][0]["arguments"]["title"] == "Black coffee"
    # Reminder must not exist before confirmation
    assert len(client.get("/api/v1/tools/agenda", headers=headers).json()["reminders"]) == 0


@pytest.mark.anyio
async def test_openai_compat_engine_parses_json_string_args_and_falls_back_on_error(monkeypatch):
    monkeypatch.setattr(settings, "NIMMY_LLM_PROVIDER", "openai_compat")
    monkeypatch.setattr(settings, "OPENAI_COMPAT_HOST", "http://127.0.0.1:8080")
    monkeypatch.setattr(settings, "OPENAI_COMPAT_MODEL", "llama-3.2-3b")
    headers = {"X-Nimmy-Device-Id": "device_oai_01"}

    class FakeResp:
        def raise_for_status(self):
            return None

        def json(self):
            return {
                "choices": [
                    {
                        "message": {
                            "role": "assistant",
                            "content": "Should I save that preference?",
                            "tool_calls": [
                                {
                                    "id": "call_1",
                                    "type": "function",
                                    "function": {
                                        "name": "save_memory",
                                        "arguments": '{"content": "Prefers 7am runs", "category": "preference"}',
                                    },
                                }
                            ],
                        }
                    }
                ],
                "usage": {"prompt_tokens": 30, "completion_tokens": 15, "total_tokens": 45},
            }

    async def fake_post(self, url, json=None, **kwargs):
        assert url == "http://127.0.0.1:8080/v1/chat/completions"
        return FakeResp()

    with patch("httpx.AsyncClient.post", new=fake_post):
        resp = client.post(
            "/api/v1/chat",
            json={"messages": [{"role": "user", "content": "Remember I prefer 7am runs"}]},
            headers=headers,
        )

    assert resp.status_code == 200
    data = resp.json()
    assert data["metadata"]["provider"] == "openai_compat"
    assert data["metadata"]["usage"]["total_tokens"] == 45
    assert data["requires_confirmation"] is True
    assert data["tool_proposals"][0]["tool_name"] == "save_memory"

    # When local endpoint is unreachable, engine falls back gracefully to deterministic NLU
    async def failing_post(self, url, json=None, **kwargs):
        raise httpx.ConnectError("Connection refused")

    with patch("httpx.AsyncClient.post", new=failing_post):
        fb = client.post(
            "/api/v1/chat",
            json={"messages": [{"role": "user", "content": "Remind me tomorrow at 9 AM to drink filter coffee"}]},
            headers=headers,
        )
    assert fb.status_code == 200
    assert fb.json()["metadata"]["provider"] == "offline_cognitive_engine"
    assert fb.json()["tool_proposals"][0]["tool_name"] == "create_reminder"
