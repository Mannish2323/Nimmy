"""Provider protocol tests: no network and no paid credentials required."""
import asyncio
from contextlib import aclosing
import importlib.util
import json
from pathlib import Path
import sys
from types import SimpleNamespace

import httpx
import pytest

# Load the real adapter in isolation: it intentionally has no app/DB imports.
_path = Path(__file__).resolve().parents[1] / "app/services/inference/answer_stream.py"
_spec = importlib.util.spec_from_file_location("nimmy_answer_stream_contract", _path)
mod = importlib.util.module_from_spec(_spec)
sys.modules[_spec.name] = mod
_spec.loader.exec_module(mod)


_ORIGINAL_SEND = httpx.AsyncClient.send


@pytest.fixture(autouse=True)
def _permit_mock_transport_only(monkeypatch):
    # The repository conftest denies AsyncClient.send globally. Every call in
    # this file explicitly supplies MockTransport; restore the real dispatcher.
    monkeypatch.setattr(httpx.AsyncClient, "send", _ORIGINAL_SEND)


def sse(*items):
    return "".join("data: " + (item if isinstance(item, str) else json.dumps(item)) + "\r\n\r\n" for item in items)


def collect(providers, handler, **kwargs):
    async def run():
        return [event async for event in mod.answer_events(providers, "Explain gravity", transport=httpx.MockTransport(handler), **kwargs)]
    return asyncio.run(run())


G = mod.Provider("gemini", "gemini-3.5-flash-lite", "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent?alt=sse", "TEST-ONLY")
O = mod.Provider("ollama", "qwen3:8b", "http://127.0.0.1:11434/api/chat")
C = mod.Provider("openai_compat", "configured-test-model", "https://example.invalid/v1/chat/completions", "TEST-ONLY")


def test_gemini_sse_and_thoughts_not_exposed():
    def handler(request):
        body = json.loads(request.content)
        assert request.url.params["alt"] == "sse"
        assert request.headers["x-goog-api-key"] == "TEST-ONLY"
        assert "TEST-ONLY" not in str(request.url)
        assert "tools" not in body and "systemInstruction" in body
        return httpx.Response(200, text=sse(
            {"candidates": [{"content": {"parts": [{"text": "internal", "thought": True}, {"text": "Namaste"}]}}]},
            {"candidates": [{"content": {"parts": [{"text": " ji"}]}, "finishReason": "STOP"}]},
        ))
    assert collect([G], handler) == [
        {"type": "delta", "text": "Namaste"}, {"type": "delta", "text": " ji"},
        {"type": "done", "provider": "gemini", "model": G.model},
    ]


def test_ollama_ndjson_and_no_thinking():
    def handler(request):
        body = json.loads(request.content)
        assert request.url.path == "/api/chat" and body["stream"] is True
        assert "tools" not in body
        return httpx.Response(200, text='{"message":{"thinking":"private","content":"Hi"},"done":false}\n{"message":{"content":"!"},"done":true,"done_reason":"stop"}\n')
    assert collect([O], handler)[-1] == {"type": "done", "provider": "ollama", "model": O.model}


def test_openai_compatible_sse_and_done():
    def handler(request):
        body = json.loads(request.content)
        assert request.headers["authorization"] == "Bearer TEST-ONLY"
        assert body["stream"] and "tools" not in body and body["max_tokens"] == 900
        return httpx.Response(200, text=sse({"choices": [{"delta": {"content": "Hi"}, "finish_reason": None}]},
                                           {"choices": [{"delta": {}, "finish_reason": "stop"}]}, "[DONE]"))
    assert collect([C], handler)[-1]["provider"] == "openai_compat"


def test_retryable_failure_before_first_delta_falls_back():
    seen = []
    def handler(request):
        seen.append(request.url.host)
        if len(seen) == 1:
            return httpx.Response(429, text="sensitive upstream body")
        return httpx.Response(200, text='{"message":{"content":"ok"},"done":true}\n')
    result = collect([G, O], handler)
    assert result[-1]["provider"] == "ollama" and len(seen) == 2
    assert "sensitive" not in str(result)


@pytest.mark.parametrize("status", [400, 401, 403])
def test_no_fallback_for_rejected_credentials_or_bad_request(status):
    seen = []
    def handler(request):
        seen.append(request.url.host)
        return httpx.Response(status, text="do not expose")
    result = collect([G, O], handler)
    assert len(seen) == 1 and result[-1]["type"] == "error"
    assert "do not expose" not in str(result)


def test_no_fallback_after_partial_response():
    seen = []
    def handler(request):
        seen.append(request.url.host)
        return httpx.Response(200, text='{"message":{"content":"partial"},"done":false}\n')
    result = collect([O, G], handler)
    assert len(seen) == 1
    assert result == [{"type": "delta", "text": "partial"}, {"type": "error", "code": "incomplete_stream", "partial": True}]


def test_safety_block_does_not_try_alternate_provider():
    seen = []
    def handler(request):
        seen.append(request.url.host)
        return httpx.Response(200, text=sse({"promptFeedback": {"blockReason": "SAFETY"}}))
    assert collect([G, O], handler) == [{"type": "error", "code": "provider_stopped", "partial": False}]
    assert len(seen) == 1


def test_unexpected_tool_call_is_never_forwarded():
    def handler(request):
        return httpx.Response(200, text=sse({"choices": [{"delta": {"tool_calls": [{"function": {"name": "delete_memory"}}]}}]}))
    assert collect([C], handler)[-1]["code"] == "provider_stopped"


def test_missing_openai_done_marker_is_not_success():
    def handler(request):
        return httpx.Response(200, text=sse({"choices": [{"delta": {"content": "partial"}, "finish_reason": "stop"}]}))
    assert collect([C], handler)[-1] == {"type": "error", "code": "incomplete_stream", "partial": True}


def test_cancellation_closes_upstream_socket_without_fallback():
    class Blocking(httpx.AsyncByteStream):
        def __init__(self):
            self.closed = False
        async def __aiter__(self):
            yield b'{"message":{"content":"first"},"done":false}\n'
            await asyncio.Event().wait()
        async def aclose(self):
            self.closed = True
    stream = Blocking()
    seen = []
    def handler(request):
        seen.append(request.url.host)
        return httpx.Response(200, stream=stream)
    async def run():
        ready = asyncio.Event()
        async def consume():
            async with aclosing(mod.answer_events([O, G], "test", transport=httpx.MockTransport(handler))) as events:
                async for event in events:
                    assert event["type"] == "delta"
                    ready.set()
        task = asyncio.create_task(consume())
        await asyncio.wait_for(ready.wait(), timeout=1)
        task.cancel()
        with pytest.raises(asyncio.CancelledError):
            await task
    asyncio.run(run())
    assert stream.closed and len(seen) == 1


def test_total_deadline_has_terminal_error():
    async def handler(request):
        await asyncio.sleep(10)
        return httpx.Response(200)
    assert collect([O], handler, timeout=0.01) == [{"type": "error", "code": "timeout", "partial": False}]


def test_configuration_requires_explicit_model_and_opt_in_fallback():
    cfg = SimpleNamespace(NIMMY_LLM_PROVIDER="auto", OLLAMA_HOST="http://localhost:11434", OLLAMA_MODEL="qwen3:8b",
        OPENAI_COMPAT_HOST="", OPENAI_COMPAT_MODEL="", OPENAI_COMPAT_API_KEY="", GEMINI_API_KEY="TEST-ONLY",
        GEMINI_MODEL="gemini-2.5-flash", NIMMY_STREAM_FALLBACK=False)
    with pytest.raises(mod.StreamFailure, match="invalid_provider_configuration"):
        mod.configured_providers(cfg)
    cfg.GEMINI_MODEL = "gemini-3.5-flash-lite"
    assert [p.name for p in mod.configured_providers(cfg)] == ["ollama"]
    cfg.NIMMY_STREAM_FALLBACK = True
    assert [p.name for p in mod.configured_providers(cfg)] == ["ollama", "gemini"]
    cfg.NIMMY_LLM_PROVIDER = "gemini"
    assert [p.name for p in mod.configured_providers(cfg)] == ["gemini"]
    cfg.GEMINI_MODEL = ""
    with pytest.raises(mod.StreamFailure):
        mod.configured_providers(cfg)


def test_no_provider_credentials_in_repr():
    assert "TEST-ONLY" not in repr(G)
    assert "TEST-ONLY" not in repr(C)


@pytest.mark.parametrize("host", ["https://user:pass@example.invalid", "http://[broken", "https://example.invalid:99999", "http://remote.example.invalid/v1"])
def test_invalid_or_credential_bearing_openai_host_rejected(host):
    cfg = SimpleNamespace(NIMMY_LLM_PROVIDER="openai_compat", OLLAMA_HOST="", OLLAMA_MODEL="",
        OPENAI_COMPAT_HOST=host, OPENAI_COMPAT_MODEL="test-model", OPENAI_COMPAT_API_KEY="TEST-ONLY",
        GEMINI_API_KEY="", GEMINI_MODEL="", NIMMY_STREAM_FALLBACK=False)
    with pytest.raises(mod.StreamFailure, match="invalid_provider_configuration"):
        mod.configured_providers(cfg)


def test_openai_rejects_text_after_finish_reason():
    def handler(request):
        return httpx.Response(200, text=sse(
            {"choices": [{"delta": {"content": "First"}, "finish_reason": "stop"}]},
            {"choices": [{"delta": {"content": "unexpected"}}]}, "[DONE]"))
    assert collect([C], handler) == [
        {"type": "delta", "text": "First"},
        {"type": "error", "code": "invalid_provider_response", "partial": True},
    ]


def test_openai_usage_only_chunk_after_finish_is_supported():
    def handler(request):
        return httpx.Response(200, text=sse(
            {"choices": [{"delta": {"content": "First"}, "finish_reason": "stop"}]},
            {"choices": [], "usage": {"total_tokens": 4}}, "[DONE]"))
    assert collect([C], handler)[-1]["type"] == "done"


def test_whitespace_only_answer_is_not_success():
    def handler(request):
        return httpx.Response(200, text=sse(
            {"choices": [{"delta": {"content": "  "}, "finish_reason": "stop"}]}, "[DONE]"))
    assert collect([C], handler)[-1] == {"type": "error", "code": "empty_response", "partial": True}


def test_sse_event_cannot_accumulate_unbounded_empty_data_lines(monkeypatch):
    monkeypatch.setattr(mod, "MAX_EVENT_LINES", 4, raising=False)
    def handler(request):
        return httpx.Response(200, text="data:\n" * 5 + sse({"choices": [{"delta": {"content": "ok"}, "finish_reason": "stop"}]}, "[DONE]"))
    assert collect([C], handler) == [{"type": "error", "code": "invalid_provider_response", "partial": False}]
