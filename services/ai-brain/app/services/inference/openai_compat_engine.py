"""OpenAI-compatible inference engine (llama.cpp, vLLM, LM Studio, OpenAI)."""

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


class OpenAICompatEngine(InferenceEngine):
    """Engine targeting `/v1/chat/completions` and `/v1/models`."""

    engine_id = "openai_compat"

    def __init__(
        self,
        host: str = "http://localhost:8080",
        *,
        api_key: Optional[str] = None,
        is_cloud: bool = False,
        timeout: float = 30.0,
        token_field: str = "max_tokens",
    ) -> None:
        self._host = (host or "http://localhost:8080").rstrip("/")
        self._api_key = (api_key or "").strip() or None
        self.is_cloud = is_cloud
        self._timeout = timeout
        if token_field not in {"max_tokens", "max_completion_tokens"}:
            raise ValueError("Unsupported OpenAI-compatible token field")
        self._token_field = token_field

    def _headers(self) -> Dict[str, str]:
        if self._api_key:
            return {"Authorization": f"Bearer {self._api_key}"}
        return {}

    def _endpoint(self, suffix: str) -> str:
        if self._host.endswith("/v1"):
            return f"{self._host}{suffix}"
        return f"{self._host}/v1{suffix}"

    async def health(self) -> bool:
        try:
            async with httpx.AsyncClient(timeout=2.0, headers=self._headers()) as client:
                resp = await client.get(self._endpoint("/models"))
                return resp.status_code == 200
        except httpx.HTTPError:
            return False

    async def list_models(self) -> List[str]:
        try:
            async with httpx.AsyncClient(timeout=3.0, headers=self._headers()) as client:
                resp = await client.get(self._endpoint("/models"))
                resp.raise_for_status()
                data = resp.json()
                return [m["id"] for m in data.get("data", []) if m.get("id")]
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
            self._token_field: max_tokens,
            "stream": False,
        }
        if self._token_field == "max_tokens":
            payload["temperature"] = temperature
        if tools:
            payload["tools"] = to_openai_tools(tools)
            payload["tool_choice"] = "auto"

        async with httpx.AsyncClient(timeout=self._timeout, headers=self._headers()) as client:
            resp = await client.post(self._endpoint("/chat/completions"), json=payload)
            resp.raise_for_status()
            data = resp.json()

        choices = data.get("choices") or []
        msg = choices[0].get("message", {}) if choices else {}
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

        usage_raw = data.get("usage") or {}
        prompt_tokens = int(usage_raw.get("prompt_tokens") or 0)
        completion_tokens = int(usage_raw.get("completion_tokens") or 0)
        total_tokens = int(usage_raw.get("total_tokens") or (prompt_tokens + completion_tokens))
        return EngineResult(
            content=str(msg.get("content") or ""),
            tool_calls=parsed_calls,
            usage={
                "prompt_tokens": prompt_tokens,
                "completion_tokens": completion_tokens,
                "total_tokens": total_tokens,
            },
            provider=self.engine_id,
            model=model,
            raw_message=msg,
        )
