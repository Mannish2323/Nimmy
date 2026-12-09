"""Local Ollama inference engine backend adapted from OpenJarvis."""

from __future__ import annotations

from typing import Any, Dict, List, Optional, Sequence

import httpx

from .base import (
    EngineResult,
    InferenceEngine,
    is_control_token_only_args,
    parse_tool_arguments,
    to_openai_tools,
)


class OllamaEngine(InferenceEngine):
    """Ollama backend using `/api/chat` and `/api/tags`."""

    engine_id = "ollama"
    is_cloud = False

    def __init__(
        self,
        host: str = "http://localhost:11434",
        *,
        num_ctx: int = 16384,
        timeout: float = 30.0,
    ) -> None:
        self._host = (host or "http://localhost:11434").rstrip("/")
        self._num_ctx = num_ctx
        self._timeout = timeout

    async def health(self) -> bool:
        try:
            async with httpx.AsyncClient(timeout=2.0) as client:
                resp = await client.get(f"{self._host}/api/tags")
                return resp.status_code == 200
        except httpx.HTTPError:
            return False

    async def list_models(self) -> List[str]:
        try:
            async with httpx.AsyncClient(timeout=3.0) as client:
                resp = await client.get(f"{self._host}/api/tags")
                resp.raise_for_status()
                data = resp.json()
                return [m["name"] for m in data.get("models", []) if m.get("name")]
        except (httpx.HTTPError, ValueError, KeyError):
            return []

    async def generate(
        self,
        messages: Sequence[Dict[str, Any]],
        *,
        model: str,
        tools: Optional[Sequence[Dict[str, Any]]] = None,
        temperature: float = 0.4,
        max_tokens: int = 900,
    ) -> EngineResult:
        payload: Dict[str, Any] = {
            "model": model,
            "messages": list(messages),
            "stream": False,
            "options": {
                "temperature": temperature,
                "num_predict": max_tokens,
                "num_ctx": self._num_ctx,
            },
        }
        if tools:
            payload["tools"] = to_openai_tools(tools)

        async with httpx.AsyncClient(timeout=self._timeout) as client:
            resp = await client.post(f"{self._host}/api/chat", json=payload)
            resp.raise_for_status()
            data = resp.json()

        msg = data.get("message") or {}
        raw_calls = msg.get("tool_calls") or []
        parsed_calls: List[Dict[str, Any]] = []
        for idx, tc in enumerate(raw_calls):
            fn = tc.get("function") or {}
            name = str(fn.get("name") or "").strip()
            raw_args = fn.get("arguments")
            if not name or is_control_token_only_args(raw_args):
                continue
            parsed_calls.append(
                {
                    "id": tc.get("id") or f"call_{idx}",
                    "name": name,
                    "args": parse_tool_arguments(raw_args),
                }
            )

        prompt_tokens = int(data.get("prompt_eval_count") or 0)
        completion_tokens = int(data.get("eval_count") or 0)
        return EngineResult(
            content=str(msg.get("content") or ""),
            tool_calls=parsed_calls,
            usage={
                "prompt_tokens": prompt_tokens,
                "completion_tokens": completion_tokens,
                "total_tokens": prompt_tokens + completion_tokens,
            },
            provider=self.engine_id,
            model=model,
            raw_message=msg,
        )
