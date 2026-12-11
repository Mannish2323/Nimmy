"""Text-only provider streaming. No tools, memory reads, or mutations.

HTTP upstream cancellation follows cancellation of the consuming async generator.
All provider settings are operator-owned, not request parameters.
"""
from __future__ import annotations

import asyncio
from contextlib import aclosing
from dataclasses import dataclass, field
import json
import re
from typing import AsyncIterator, Any
from urllib.parse import urlsplit

import httpx


SYSTEM = (
    "You are Nimmy, a personal AI assistant. Answer general knowledge questions "
    "in the user's language. You cannot access the user's workspace, execute "
    "actions, browse the web, or verify current information in this mode. "
    "Do not claim you did. Be explicit about uncertainty."
)
MAX_OUTPUT_CHARS = 16000
MAX_EVENT_LINES = 4096
MAX_EVENT_CHARS = 1_000_000


class StreamFailure(Exception):
    def __init__(self, code: str, *, retryable: bool = False):
        super().__init__(code)
        self.code = code
        self.retryable = retryable


@dataclass(frozen=True)
class Provider:
    name: str
    model: str
    url: str
    key: str = field(default="", repr=False)
    token_field: str = "max_tokens"


def valid_gemini_model(model: str) -> bool:
    return bool(re.fullmatch(r"gemini-[a-z0-9][a-z0-9.\-]{0,100}", model)) and not (
        model.startswith("gemini-2.5-") or model.endswith("-latest")
    )


def _host(value: str, *, has_key: bool = False) -> str:
    value = value.strip().rstrip("/")
    try:
        parsed = urlsplit(value)
        _ = parsed.port  # Invalid or out-of-range ports are configuration errors.
    except ValueError as exc:
        raise StreamFailure("invalid_provider_configuration") from exc
    if (parsed.scheme not in {"https", "http"} or not parsed.hostname
            or parsed.username or parsed.password or parsed.query or parsed.fragment):
        raise StreamFailure("invalid_provider_configuration")
    if has_key and parsed.scheme != "https" and parsed.hostname not in {"127.0.0.1", "localhost", "::1"}:
        raise StreamFailure("invalid_provider_configuration")
    return value


def configured_providers(settings: Any) -> list[Provider]:
    mode = settings.NIMMY_LLM_PROVIDER
    if mode not in {"auto", "ollama", "openai_compat", "gemini", "local_nlu"}:
        raise StreamFailure("invalid_provider_configuration")
    result: list[Provider] = []
    if mode in {"auto", "ollama"} and settings.OLLAMA_HOST:
        model = settings.OLLAMA_MODEL.strip()
        if not model:
            raise StreamFailure("invalid_provider_configuration")
        result.append(Provider("ollama", model, _host(settings.OLLAMA_HOST) + "/api/chat"))
    if mode in {"auto", "openai_compat"} and settings.OPENAI_COMPAT_HOST:
        model = settings.OPENAI_COMPAT_MODEL.strip()
        if not model or model == "local-model":
            raise StreamFailure("invalid_provider_configuration")
        host = _host(settings.OPENAI_COMPAT_HOST, has_key=bool(settings.OPENAI_COMPAT_API_KEY))
        endpoint = host if host.endswith("/v1") else host + "/v1"
        token_field = getattr(settings, "OPENAI_COMPAT_TOKEN_FIELD", "max_tokens")
        if token_field not in {"max_tokens", "max_completion_tokens"}:
            raise StreamFailure("invalid_provider_configuration")
        result.append(Provider("openai_compat", model, endpoint + "/chat/completions",
                               settings.OPENAI_COMPAT_API_KEY, token_field))
    if mode in {"auto", "gemini"} and settings.GEMINI_API_KEY.strip():
        model = settings.GEMINI_MODEL.strip()
        if not valid_gemini_model(model):
            raise StreamFailure("invalid_provider_configuration")
        # Deliberately use one configured key, not arbitrary key rotation.
        key = settings.GEMINI_API_KEY.split(",", 1)[0].strip()
        if not key:
            raise StreamFailure("invalid_provider_configuration")
        result.append(Provider("gemini", model,
                               f"https://generativelanguage.googleapis.com/v1beta/models/{model}:streamGenerateContent?alt=sse", key))
    if not result:
        raise StreamFailure("not_configured")
    return result if mode == "auto" and settings.NIMMY_STREAM_FALLBACK else result[:1]


def _request(provider: Provider, prompt: str) -> tuple[dict, dict]:
    messages = [{"role": "system", "content": SYSTEM}, {"role": "user", "content": prompt}]
    if provider.name == "gemini":
        return {"x-goog-api-key": provider.key}, {
            "systemInstruction": {"parts": [{"text": SYSTEM}]},
            "contents": [{"role": "user", "parts": [{"text": prompt}]}],
            "generationConfig": {"temperature": 0.4, "maxOutputTokens": 900},
        }
    if provider.name == "ollama":
        return {}, {"model": provider.model, "messages": messages, "stream": True,
                    "options": {"temperature": 0.4, "num_predict": 900, "num_ctx": 8192}}
    if provider.name == "openai_compat":
        headers = {"Authorization": f"Bearer {provider.key}"} if provider.key else {}
        return headers, {"model": provider.model, "messages": messages, "stream": True,
                         provider.token_field: 900}
    raise StreamFailure("invalid_provider_configuration")


async def _sse(response: httpx.Response) -> AsyncIterator[str]:
    """Parse SSE event data, including multiple data lines, comments and CRLF."""
    data: list[str] = []
    size = 0
    async for line in response.aiter_lines():
        if not line:
            if data:
                yield "\n".join(data)
                data, size = [], 0
        elif line.startswith("data:"):
            part = line[5:]
            if part.startswith(" "):
                part = part[1:]
            size += len(part)
            if size > MAX_EVENT_CHARS or len(data) >= MAX_EVENT_LINES:
                raise StreamFailure("invalid_provider_response")
            data.append(part)
    if data:
        # No event terminator: treat the transport as truncated.
        raise StreamFailure("incomplete_stream", retryable=True)


def _parse(raw: str) -> dict:
    try:
        item = json.loads(raw)
    except ValueError as exc:
        raise StreamFailure("invalid_provider_response", retryable=True) from exc
    if not isinstance(item, dict):
        raise StreamFailure("invalid_provider_response", retryable=True)
    if item.get("error"):
        # Don't return upstream error bodies, which can include private data.
        raise StreamFailure("upstream_error")
    return item


def _finish(reason: str, *, normal: str, length: set[str]) -> bool:
    if not reason:
        return False
    if reason == normal:
        return True
    if reason in length:
        raise StreamFailure("output_limit")
    # Includes content filtering, tool calls, and safety blocks; do not bypass.
    raise StreamFailure("provider_stopped")


async def stream_provider(client: httpx.AsyncClient, provider: Provider, prompt: str) -> AsyncIterator[str]:
    headers, payload = _request(provider, prompt)
    headers["Accept"] = "application/x-ndjson" if provider.name == "ollama" else "text/event-stream"
    try:
        async with client.stream("POST", provider.url, headers=headers, json=payload) as response:
            if response.status_code != 200:
                status = response.status_code
                if status in {401, 403}:
                    raise StreamFailure("provider_auth_failed")
                raise StreamFailure("provider_unavailable", retryable=status in {404, 408, 429} or status >= 500)
            done = False
            if provider.name == "ollama":
                async for line in response.aiter_lines():
                    if not line.strip():
                        continue
                    item = _parse(line)
                    msg = item.get("message") or {}
                    if msg.get("tool_calls"):
                        raise StreamFailure("provider_stopped")
                    if item.get("done"):
                        done = _finish(item.get("done_reason") or "stop", normal="stop", length={"length"})
                    text = msg.get("content")
                    if isinstance(text, str) and text:
                        yield text
                    if done:
                        break
            else:
                terminal_marker = False
                async for raw in _sse(response):
                    if raw == "[DONE]":
                        terminal_marker = True
                        break
                    item = _parse(raw)
                    if provider.name == "gemini":
                        if (item.get("promptFeedback") or {}).get("blockReason"):
                            raise StreamFailure("provider_stopped")
                        candidates = item.get("candidates") or []
                        if not candidates:
                            continue
                        candidate = candidates[0]
                        done = _finish(candidate.get("finishReason") or "", normal="STOP", length={"MAX_TOKENS"})
                        for part in (candidate.get("content") or {}).get("parts", []):
                            if part.get("functionCall"):
                                raise StreamFailure("provider_stopped")
                            text = part.get("text")
                            if not part.get("thought") and isinstance(text, str) and text:
                                yield text
                        if done:
                            break
                    else:
                        choices = item.get("choices") or []
                        if not choices:
                            continue
                        if done:
                            # A usage-only chunk is allowed above; a new choice
                            # after the terminal finish reason is not.
                            raise StreamFailure("invalid_provider_response")
                        choice = choices[0]
                        delta = choice.get("delta") or {}
                        if delta.get("tool_calls") or delta.get("function_call"):
                            raise StreamFailure("provider_stopped")
                        if choice.get("finish_reason"):
                            done = _finish(choice["finish_reason"], normal="stop", length={"length"})
                        text = delta.get("content")
                        if isinstance(text, str) and text:
                            yield text
                if provider.name == "openai_compat":
                    done = done and terminal_marker
            if not done:
                raise StreamFailure("incomplete_stream", retryable=True)
    except httpx.InvalidURL as exc:
        raise StreamFailure("invalid_provider_configuration") from exc
    except httpx.HTTPError as exc:
        raise StreamFailure("provider_unavailable", retryable=True) from exc
    except (TypeError, KeyError, AttributeError, IndexError) as exc:
        raise StreamFailure("invalid_provider_response", retryable=True) from exc


async def answer_events(providers: list[Provider], prompt: str, *,
                        transport: httpx.AsyncBaseTransport | None = None,
                        timeout: float = 60.0) -> AsyncIterator[dict]:
    """Only fallback before visible output, only on retryable transport errors."""
    emitted = False
    nonblank = False
    size = 0
    last_error = "not_configured"
    try:
        async with asyncio.timeout(timeout):
            async with httpx.AsyncClient(transport=transport, timeout=httpx.Timeout(25, connect=5),
                                         trust_env=False, follow_redirects=False) as client:
                for provider in providers:
                    try:
                        async with aclosing(stream_provider(client, provider, prompt)) as chunks:
                            async for text in chunks:
                                size += len(text)
                                if size > MAX_OUTPUT_CHARS:
                                    raise StreamFailure("output_limit")
                                emitted = True
                                nonblank = nonblank or bool(text.strip())
                                yield {"type": "delta", "text": text}
                        if not nonblank:
                            raise StreamFailure("empty_response", retryable=not emitted)
                        yield {"type": "done", "provider": provider.name, "model": provider.model}
                        return
                    except StreamFailure as exc:
                        last_error = exc.code
                        if emitted or not exc.retryable:
                            break
    except TimeoutError:
        last_error = "timeout"
    # asyncio.CancelledError is not caught: disconnect closes upstream immediately.
    yield {"type": "error", "code": last_error, "partial": emitted}
