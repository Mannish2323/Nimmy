"""Base inference engine abstraction & schema helpers adapted from OpenJarvis."""

from __future__ import annotations

import json
from abc import ABC, abstractmethod
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Sequence


_QWEN_CONTROL_TOKENS = frozenset({"/think", "/no_think"})


def is_control_token_only_args(raw_args: Any) -> bool:
    """Drop degenerate Qwen3 `/think` or `/no_think` sole tool arguments."""
    parsed: Any = raw_args
    if isinstance(raw_args, str):
        try:
            parsed = json.loads(raw_args)
        except (json.JSONDecodeError, TypeError):
            parsed = raw_args

    if isinstance(parsed, str):
        return parsed.strip().lower() in _QWEN_CONTROL_TOKENS

    if not isinstance(parsed, dict) or not parsed:
        return False

    saw_token = False
    for value in parsed.values():
        if not isinstance(value, str):
            return False
        stripped = value.strip()
        if not stripped:
            continue
        if stripped.lower() in _QWEN_CONTROL_TOKENS:
            saw_token = True
        else:
            return False
    return saw_token


def _convert_schema_types(schema: Dict[str, Any]) -> Dict[str, Any]:
    """Convert Gemini uppercase JSON Schema types (`OBJECT`, `STRING`) to JSON Schema lowercase."""
    converted: Dict[str, Any] = {}
    for k, v in schema.items():
        if k == "type" and isinstance(v, str):
            converted[k] = v.lower()
        elif isinstance(v, dict):
            converted[k] = _convert_schema_types(v)
        else:
            converted[k] = v
    return converted


def to_openai_tools(declarations: Sequence[Dict[str, Any]]) -> List[Dict[str, Any]]:
    """Convert Nimmy's canonical tool declarations into OpenAI/Ollama tool schemas."""
    tools: List[Dict[str, Any]] = []
    for decl in declarations:
        params = decl.get("parameters") or {"type": "object", "properties": {}}
        tools.append(
            {
                "type": "function",
                "function": {
                    "name": decl["name"],
                    "description": decl.get("description", ""),
                    "parameters": _convert_schema_types(params),
                },
            }
        )
    return tools


def parse_tool_arguments(raw_args: Any) -> Dict[str, Any]:
    """Normalize dict or JSON-encoded string arguments into a dict."""
    if isinstance(raw_args, dict):
        return dict(raw_args)
    if isinstance(raw_args, str):
        try:
            parsed = json.loads(raw_args)
            if isinstance(parsed, dict):
                return parsed
        except (json.JSONDecodeError, TypeError):
            return {}
    return {}


@dataclass(slots=True)
class EngineResult:
    """Normalized completion result across local and cloud inference engines."""

    content: str
    tool_calls: List[Dict[str, Any]] = field(default_factory=list)
    usage: Dict[str, Any] = field(default_factory=dict)
    provider: str = ""
    model: str = ""
    raw_message: Optional[Dict[str, Any]] = None


class InferenceEngine(ABC):
    """Uniform async inference interface for Nimmy AI Brain."""

    engine_id: str = "base"
    is_cloud: bool = False

    @abstractmethod
    async def generate(
        self,
        messages: Sequence[Dict[str, Any]],
        *,
        model: str,
        tools: Optional[Sequence[Dict[str, Any]]] = None,
        temperature: float = 0.4,
        max_tokens: int = 900,
    ) -> EngineResult:
        """Execute a single chat completion round."""

    @abstractmethod
    async def health(self) -> bool:
        """Return True if the engine endpoint is reachable."""

    @abstractmethod
    async def list_models(self) -> List[str]:
        """Return available model identifiers on this engine."""
