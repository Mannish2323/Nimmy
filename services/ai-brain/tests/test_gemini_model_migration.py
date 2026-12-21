"""Buffered Gemini tool continuation migration contract, not live API acceptance."""
import httpx
from fastapi.testclient import TestClient

from app.config import settings
from app.main import app


def test_gemini_preserves_thought_signature_and_actual_function_call_id(monkeypatch):
    monkeypatch.setattr(settings, "NIMMY_LLM_PROVIDER", "gemini")
    monkeypatch.setattr(settings, "GEMINI_MODEL", "gemini-3.5-flash-lite")
    monkeypatch.setattr(settings, "GEMINI_API_KEY", "TEST-ONLY")
    parts = [{"functionCall": {"name": "search_memory", "args": {"query": "coffee"}, "id": "test-call"},
              "thoughtSignature": "dGVzdA=="}]
    captured = []

    class FakeResponse:
        def __init__(self, payload):
            self.payload = payload
        def raise_for_status(self):
            pass
        def json(self):
            return self.payload

    async def fake_post(self, url, *, headers, json):
        assert url.endswith("/gemini-3.5-flash-lite:generateContent")
        assert headers["x-goog-api-key"] == "TEST-ONLY"
        assert "TEST-ONLY" not in url
        assert "systemInstruction" in json
        captured.append(json.copy())
        if len(captured) == 1:
            return FakeResponse({"candidates": [{"finishReason": "STOP", "content": {"parts": parts}}]})
        assert json["contents"][-2]["parts"] == parts
        assert json["contents"][-1]["parts"][0]["functionResponse"]["id"] == "test-call"
        return FakeResponse({"candidates": [{"finishReason": "STOP", "content": {"parts": [
            {"text": "PRIVATE-THOUGHT", "thought": True}, {"text": "No matching saved memory."}
        ]}}]})

    monkeypatch.setattr(httpx.AsyncClient, "post", fake_post)
    response = TestClient(app).post("/api/v1/chat", json={"messages": [{"role": "user", "content": "Search memory for coffee"}]},
                                    headers={"X-Nimmy-Device-Id": "test-gemini"})
    assert response.status_code == 200
    result = response.json()
    assert len(captured) == 2 and result["metadata"]["provider"] == "gemini"
    assert result["reply"] == "No matching saved memory."
    assert result["tool_proposals"] == []
    assert "PRIVATE-THOUGHT" not in response.text
