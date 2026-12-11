"""
🟣 NIMMY AI Brain — Advanced Cognitive & Tool Orchestration Engine
====================================================================
Orchestrates:
1. Knowledge routing + real user context assembly (memories, tasks, reminders,
   calendar events, confirmed correction rules, and multi-turn conversation history)
2. Native Google Gemini function-calling with grounded read-only execution and
   controlled state-changing `ToolProposal` emission (never mutates DB directly)
3. Full multilingual (English / Hindi / Hinglish) offline cognitive & NLU engine
   with natural date/time parsing, self-correction resolution, day planning,
   retrospective timeline synthesis, and prioritization.
"""

from __future__ import annotations

import json
import logging
import re
import time
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional, Tuple

import httpx

from ..config import settings
from ..schemas import ChatMessage, ChatResponse, ToolCall, ToolProposal
from .inference import InferenceEngine, OllamaEngine, OpenAICompatEngine
from .inference.answer_stream import valid_gemini_model
from .intelligence.correction_engine import correction_engine
from .intelligence.knowledge_router import knowledge_router
from .intelligence.what_happened_engine import what_happened_engine
from .memory_vault import memory_vault
from .nlp_datetime import get_zone, parse_schedule_expression, resolve_app_package
from .security import injection_scanner, redact_sensitive_text
from .storage_store import NimmyStore, nimmy_store
from .tool_engine import ToolEngine, requires_confirmation, tool_engine
from .traces import rank_providers_for_complexity, score_complexity

from .action_contracts import MOBILE_ACTION_MODELS, MODEL_READ_TOOLS
from .auth_guard import AuthContext
from .runtime_policy import (build_runtime_instruction, client_reference_data,
                             trusted_runtime_context, normalize_timezone)

logger = logging.getLogger(__name__)


def _log_provider_failure(provider: str, exc: Exception) -> None:
    """Keep diagnostics without exception text, URLs, headers or prompt bodies."""
    safe_provider = provider if provider in {"gemini", "ollama", "openai_compat"} else "other"
    status = exc.response.status_code if isinstance(exc, httpx.HTTPStatusError) else None
    logger.warning(
        "LLM provider call failed: provider=%s error_type=%s status=%s",
        safe_provider,
        type(exc).__name__,
        status,
    )

_GEMINI_TOOL_DECLARATIONS: List[Dict[str, Any]] = [
    {
        "name": "search_memory",
        "description": "Search the user's saved personal memory vault (read-only).",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "query": {"type": "STRING", "description": "Search keywords or topic"},
                "limit": {"type": "INTEGER", "description": "Max items to return"},
            },
            "required": ["query"],
        },
    },
    {
        "name": "search_tasks",
        "description": "List or search the user's tasks (read-only).",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "query": {"type": "STRING", "description": "Optional search keyword"},
                "status": {"type": "STRING", "description": "todo | in_progress | done | cancelled"},
            },
        },
    },
    {
        "name": "what_happened",
        "description": "Synthesize a retrospective timeline of tasks, events, reminders, notes, and memories for a date (read-only).",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "target_date": {"type": "STRING", "description": "'today', 'yesterday', or 'YYYY-MM-DD'"},
            },
        },
    },
    {
        "name": "plan_day",
        "description": "Generate an organized schedule from the user's tasks, reminders, and events (read-only).",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "date": {"type": "STRING", "description": "Target YYYY-MM-DD date or omitted for today"},
            },
        },
    },
    {
        "name": "create_reminder",
        "description": "Propose creating a scheduled reminder (requires user confirmation).",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "title": {"type": "STRING"},
                "scheduled_at": {"type": "STRING", "description": "Future ISO-8601 timestamp"},
                "timezone": {"type": "STRING"},
                "recurrence": {"type": "STRING"},
                "notes": {"type": "STRING"},
            },
            "required": ["title", "scheduled_at"],
        },
    },
    {
        "name": "create_task",
        "description": "Propose creating a productivity task (requires user confirmation).",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "title": {"type": "STRING"},
                "priority": {"type": "STRING", "description": "low | medium | high | urgent"},
                "due_date": {"type": "STRING", "description": "Optional ISO-8601 due date"},
                "description": {"type": "STRING"},
            },
            "required": ["title"],
        },
    },
    {
        "name": "complete_task",
        "description": "Propose marking an existing task completed (requires user confirmation).",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "task_id": {"type": "STRING"},
                "title_query": {"type": "STRING", "description": "Title match if task_id is unknown"},
            },
        },
    },
    {
        "name": "reschedule_task",
        "description": "Propose rescheduling an existing task's due date (requires user confirmation).",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "task_id": {"type": "STRING"},
                "title_query": {"type": "STRING"},
                "new_due_date": {"type": "STRING", "description": "ISO-8601 due date"},
                "reason": {"type": "STRING"},
            },
            "required": ["new_due_date"],
        },
    },
    {
        "name": "create_calendar_event",
        "description": "Propose scheduling a calendar event or meeting (requires user confirmation).",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "title": {"type": "STRING"},
                "start_time": {"type": "STRING", "description": "ISO-8601 timestamp"},
                "end_time": {"type": "STRING", "description": "Optional ISO-8601 timestamp"},
                "event_type": {"type": "STRING", "description": "meeting | reminder | deadline | personal"},
                "location": {"type": "STRING"},
            },
            "required": ["title", "start_time"],
        },
    },
    {
        "name": "save_memory",
        "description": "Propose saving an explicit user preference, goal, project, profile, or knowledge memory (requires user confirmation).",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "content": {"type": "STRING"},
                "category": {"type": "STRING", "description": "profile | preference | goal | project | knowledge | event | idea"},
            },
            "required": ["content"],
        },
    },
    {
        "name": "create_note",
        "description": "Propose saving a quick note (requires user confirmation).",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "title": {"type": "STRING"},
                "content": {"type": "STRING"},
            },
            "required": ["content"],
        },
    },
    {
        "name": "launch_app",
        "description": "Propose launching an installed Android application on the device (requires user confirmation).",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "app_name": {"type": "STRING"},
                "package_name": {"type": "STRING"},
            },
            "required": ["app_name", "package_name"],
        },
    },
]

def _model_parameter_schema(schema: Dict[str, Any]) -> Dict[str, Any]:
    definitions = schema.get("$defs", {})
    def project(value):
        if "$ref" in value:
            return project(definitions[value["$ref"].split("/")[-1]])
        if "anyOf" in value:
            value = next((v for v in value["anyOf"] if v.get("type") != "null"), {"type": "string"})
        out = {}
        for key in ("description", "enum", "required"):
            if key in value:
                out[key] = value[key]
        if "type" in value:
            out["type"] = value["type"].upper()
        if "properties" in value:
            out["properties"] = {k: project(v) for k, v in value["properties"].items()}
        if "items" in value:
            out["items"] = project(value["items"])
        return out
    return project(schema)

_GEMINI_TOOL_DECLARATIONS = [d for d in _GEMINI_TOOL_DECLARATIONS if d["name"] in MODEL_READ_TOOLS] + [
    {"name": name, "description": "Propose " + name.replace("_", " ") + "; explicit host review is required.",
     "parameters": _model_parameter_schema(model.model_json_schema())}
    for name, model in MOBILE_ACTION_MODELS.items()
]

_INTENT_MAP = {
    "create_reminder": "reminder_creation",
    "reschedule_reminder": "reminder_reschedule",
    "create_task": "task_creation",
    "complete_task": "task_completion",
    "reschedule_task": "task_reschedule",
    "create_calendar_event": "calendar_scheduling",
    "save_memory": "memory_storage",
    "create_note": "note_creation",
    "launch_app": "launch_app",
    "search_memory": "memory_recall",
    "search_tasks": "task_search",
    "what_happened": "timeline_query",
    "plan_day": "plan_day",
}


class LLMEngine:
    def __init__(
        self,
        *,
        store: Optional[NimmyStore] = None,
        tools: Optional[ToolEngine] = None,
    ) -> None:
        self._store = store or nimmy_store
        self._tools = tools or tool_engine
        self._current_key_index = 0

    @property
    def api_keys(self) -> List[str]:
        if not valid_gemini_model(settings.GEMINI_MODEL):
            return []
        raw = settings.GEMINI_API_KEY.strip()
        return [k.strip() for k in raw.split(",") if k.strip()]

    @property
    def model(self) -> str:
        return settings.GEMINI_MODEL

    @property
    def current_api_key(self) -> Optional[str]:
        keys = self.api_keys
        if not keys:
            return None
        return keys[self._current_key_index % len(keys)]

    def _rotate_key(self) -> None:
        keys = self.api_keys
        if len(keys) > 1:
            self._current_key_index = (self._current_key_index + 1) % len(keys)

    def _assemble_context(
        self,
        *,
        user_id: str,
        session_id: str,
        query: str,
        tz_name: str,
        client_context: Optional[Dict[str, Any]],
        auth: Optional[AuthContext] = None,
    ) -> Dict[str, Any]:
        route_info = knowledge_router.route_query(query)
        memories = memory_vault.search(query, limit=5, user_id=user_id)
        if not memories:
            memories = memory_vault.list_all(limit=5, user_id=user_id)

        db_tasks = self._store.list_tasks(user_id, limit=25)
        db_reminders = self._store.list_reminders(user_id, limit=25)
        db_events = self._store.list_events(user_id, limit=25)

        client_ctx = client_reference_data(client_context)
        extra_memories = client_ctx.get("retrieved_memories") or client_ctx.get("memories") or []
        extra_tasks = client_ctx.get("tasks") or []
        extra_reminders = client_ctx.get("reminders") or []
        extra_events = client_ctx.get("events") or []

        confirmed_rules = [
            {"original": r.original_data, "preferred": r.corrected_data, "context": r.context_entity}
            for r in correction_engine.get_confirmed_rules(user_id=user_id)
        ]
        recent_turns = self._store.list_turns(user_id, session_id, limit=8)

        tz_name = normalize_timezone(tz_name)
        zone = get_zone(tz_name)
        now_local = datetime.now(zone)

        return {
            "server_runtime_context": trusted_runtime_context(auth or AuthContext(user_id, False, "local"), tz_name),
            "server_action_records": self._tools.ledger.runtime_action_records(user_id),
            "route": route_info,
            "timezone": tz_name,
            "local_now": now_local.isoformat(),
            "memories": [m.model_dump() for m in memories] + list(extra_memories),
            "tasks": db_tasks if db_tasks else list(extra_tasks),
            "reminders": db_reminders if db_reminders else list(extra_reminders),
            "events": db_events if db_events else list(extra_events),
            "confirmed_rules": confirmed_rules,
            "recent_turns": recent_turns,
        }

    async def generate_response(
        self,
        messages: List[ChatMessage],
        session_id: str = "default",
        context: Optional[Dict[str, Any]] = None,
        *,
        user_id: str = "local-default",
        tz_name: str = "Asia/Kolkata",
        source: str = "text",
        auth: Optional[AuthContext] = None,
    ) -> ChatResponse:
        if auth is not None:
            user_id = auth.user_id
        tz_name = normalize_timezone(tz_name)
        last_query = messages[-1].content.strip() if messages else "Hello"
        sanitized_query = redact_sensitive_text(last_query)
        inj_scan = injection_scanner.scan(last_query)
        if not inj_scan.is_clean:
            self._store.append_audit(
                user_id=user_id,
                request_id=f"sec-{session_id}-{len(messages)}",
                action_type="security_injection_flag",
                tool_name="guardrails",
                source=source,
                status="flagged",
                metadata={
                    "highest_threat": inj_scan.highest_threat.value,
                    "patterns": [f.pattern_name for f in inj_scan.findings],
                },
            )

        assembled = self._assemble_context(
            user_id=user_id,
            session_id=session_id,
            query=sanitized_query,
            tz_name=tz_name,
            client_context=context,
            auth=auth,
        )

        # Record user turn first (never store raw secrets)
        self._store.append_turn(
            user_id=user_id,
            session_id=session_id,
            role="user",
            content=sanitized_query,
        )

        started = time.perf_counter()
        complexity = score_complexity(sanitized_query)
        response: Optional[ChatResponse] = None
        provider_mode = (settings.NIMMY_LLM_PROVIDER or "auto").strip().lower()

        if provider_mode != "local_nlu":
            candidates = [
                (eng.engine_id, eng, mname)
                for eng, mname in self._resolve_local_engines(provider_mode)
            ]
            ordered = rank_providers_for_complexity(candidates, complexity)
            for _kind, engine, model_name in ordered:
                try:
                    response = await self._call_inference_engine(
                        engine=engine,
                        model_name=model_name,
                        messages=messages,
                        session_id=session_id,
                        user_id=user_id,
                        tz_name=tz_name,
                        source=source,
                        assembled=assembled,
                    )
                    break
                except Exception as exc:
                    _log_provider_failure(engine.engine_id, exc)

        keys = self.api_keys
        if response is None and provider_mode in ("auto", "gemini") and keys:
            for _ in range(len(keys)):
                active_key = self.current_api_key
                if not active_key:
                    break
                try:
                    response = await self._call_gemini_api(
                        messages=messages,
                        session_id=session_id,
                        user_id=user_id,
                        tz_name=tz_name,
                        source=source,
                        assembled=assembled,
                        key=active_key,
                    )
                    break
                except Exception as exc:
                    _log_provider_failure("gemini", exc)
                    self._rotate_key()

        if response is None:
            response = self._heuristic_reasoning(
                messages=messages,
                session_id=session_id,
                user_id=user_id,
                tz_name=tz_name,
                source=source,
                assembled=assembled,
            )

        latency_ms = round((time.perf_counter() - started) * 1000.0, 2)
        response.metadata = {
            **(response.metadata or {}),
            "complexity_tier": complexity.tier,
            "complexity_score": complexity.score,
            "latency_ms": latency_ms,
        }
        usage = response.metadata.get("usage") or {}
        self._store.append_trace(
            user_id=user_id,
            session_id=session_id,
            query=sanitized_query,
            intent=response.intent,
            provider=str(response.metadata.get("provider", "offline_cognitive_engine")),
            model=str(response.metadata.get("model", "deterministic")),
            complexity_tier=complexity.tier,
            complexity_score=complexity.score,
            latency_ms=latency_ms,
            total_tokens=int(usage.get("total_tokens", 0)),
            proposal_count=len(response.tool_proposals),
            reply_preview=redact_sensitive_text(response.reply),
            outcome="clarification"
            if any(p.clarification_needed for p in response.tool_proposals)
            else "ok",
        )

        self._store.append_turn(
            user_id=user_id,
            session_id=session_id,
            role="assistant",
            content=response.reply,
            intent=response.intent,
            tool_proposals=[p.model_dump() for p in response.tool_proposals],
            metadata=response.metadata,
        )
        return response

    def _resolve_local_engines(self, provider_mode: str) -> List[Tuple[InferenceEngine, str]]:
        """Build ordered `(engine, model)` candidates based on configuration."""
        candidates: List[Tuple[InferenceEngine, str]] = []
        if provider_mode == "ollama" or (provider_mode == "auto" and settings.OLLAMA_HOST):
            host = settings.OLLAMA_HOST or "http://localhost:11434"
            candidates.append((OllamaEngine(host=host), settings.OLLAMA_MODEL or "qwen3:8b"))
        if provider_mode == "openai_compat" or (provider_mode == "auto" and settings.OPENAI_COMPAT_HOST):
            host = settings.OPENAI_COMPAT_HOST or "http://localhost:8080"
            candidates.append(
                (
                    OpenAICompatEngine(
                        host=host,
                        api_key=settings.OPENAI_COMPAT_API_KEY or None,
                        token_field=settings.OPENAI_COMPAT_TOKEN_FIELD,
                    ),
                    settings.OPENAI_COMPAT_MODEL or "local-model",
                )
            )
        return candidates

    def _partition_tool_calls(
        self,
        *,
        fn_calls: List[Dict[str, Any]],
        user_id: str,
        tz_name: str,
        source: str,
        detected_intent: str,
        proposals: List[ToolProposal],
        tool_calls: List[ToolCall],
    ) -> Tuple[str, List[Tuple[str, str, Dict[str, Any]]]]:
        """Execute read-only tool calls and convert mutations into `ToolProposal`s."""
        read_only_obs: List[Tuple[str, str, Dict[str, Any]]] = []
        for idx, fc in enumerate(fn_calls):
            fn_name = str(fc.get("name", "")).strip()
            fn_args = dict(fc.get("args") or {})
            call_id = str(fc.get("id") or f"call_{idx}")
            detected_intent = _INTENT_MAP.get(fn_name, detected_intent)

            if fn_name in MODEL_READ_TOOLS:
                try:
                    obs = self._tools.execute_read_only(
                        user_id=user_id,
                        tool_name=fn_name,
                        arguments=fn_args,
                    )
                except Exception as exc:
                    obs = {"error": "Read unavailable", "error_type": type(exc).__name__}
                read_only_obs.append((call_id, fn_name, obs))
            else:
                if fn_name not in MOBILE_ACTION_MODELS:
                    raise ValueError("The model proposed an unavailable tool")
                if proposals:
                    break
                if fn_name == "create_reminder" and "timezone" not in fn_args:
                    fn_args["timezone"] = tz_name
                summary = self._summarize_proposal(fn_name, fn_args)
                prop = self._tools.build_proposal(
                    user_id=user_id,
                    tool_name=fn_name,
                    intent=detected_intent,
                    arguments=fn_args,
                    summary=summary,
                    source=source,
                )
                proposals.append(prop)
                tool_calls.append(ToolCall(name=fn_name, arguments=prop.arguments))
                break  # Further mutations need a separate reviewed turn.
        return detected_intent, read_only_obs

    async def _call_inference_engine(
        self,
        *,
        engine: InferenceEngine,
        model_name: str,
        messages: List[ChatMessage],
        session_id: str,
        user_id: str,
        tz_name: str,
        source: str,
        assembled: Dict[str, Any],
    ) -> ChatResponse:
        system_text = redact_sensitive_text(self._build_system_instruction(assembled))
        chat_messages: List[Dict[str, Any]] = [{"role": "system", "content": system_text}]
        for m in messages[-12:]:
            role = "user" if m.role == "user" else "assistant"
            chat_messages.append({"role": role, "content": redact_sensitive_text(m.content)})

        proposals: List[ToolProposal] = []
        tool_calls: List[ToolCall] = []
        detected_intent = "general_conversation"

        for _ in range(3):
            result = await engine.generate(
                chat_messages,
                model=model_name,
                tools=_GEMINI_TOOL_DECLARATIONS,
                temperature=0.4,
                max_tokens=900,
            )
            if not result.tool_calls:
                reply = result.content.strip() or "How can I help you next?"
                return ChatResponse(
                    reply=reply,
                    role="assistant",
                    intent=detected_intent,
                    tool_calls=tool_calls,
                    tool_proposals=proposals,
                    knowledge_route=str(assembled["route"]["route"].value),
                    retrieved_memories=assembled["memories"][:5],
                    requires_confirmation=any(p.requires_confirmation for p in proposals),
                    metadata={
                        "provider": engine.engine_id,
                        "model": model_name,
                        "usage": result.usage,
                    },
                    session_id=session_id,
                )

            detected_intent, read_only_obs = self._partition_tool_calls(
                fn_calls=result.tool_calls,
                user_id=user_id,
                tz_name=tz_name,
                source=source,
                detected_intent=detected_intent,
                proposals=proposals,
                tool_calls=tool_calls,
            )

            if proposals:
                reply = f"I prepared one proposal: {proposals[0].summary}. Please review and confirm. Any additional changes need separate review."
                return ChatResponse(
                    reply=reply,
                    role="assistant",
                    intent=detected_intent,
                    tool_calls=tool_calls,
                    tool_proposals=proposals,
                    knowledge_route=str(assembled["route"]["route"].value),
                    retrieved_memories=assembled["memories"][:5],
                    requires_confirmation=True,
                    metadata={
                        "provider": engine.engine_id,
                        "model": model_name,
                        "usage": result.usage,
                    },
                    session_id=session_id,
                )

            if read_only_obs:
                assistant_msg = result.raw_message or {
                    "role": "assistant",
                    "content": result.content or "",
                }
                chat_messages.append(assistant_msg)
                for call_id, fn_name, obs in read_only_obs:
                    chat_messages.append(
                        {
                            "role": "tool",
                            "tool_call_id": call_id,
                            "name": fn_name,
                            "content": json.dumps(obs, default=str),
                        }
                    )
                continue

            break

        raise RuntimeError(f"{engine.engine_id} produced no usable response")

    def _build_system_instruction(self, assembled: Dict[str, Any]) -> str:
        return build_runtime_instruction(assembled)

    async def _call_gemini_api(
        self,
        *,
        messages: List[ChatMessage],
        session_id: str,
        user_id: str,
        tz_name: str,
        source: str,
        assembled: Dict[str, Any],
        key: str,
    ) -> ChatResponse:
        url = f"https://generativelanguage.googleapis.com/v1beta/models/{self.model}:generateContent"

        contents: List[Dict[str, Any]] = []
        for m in messages[-12:]:
            role = "user" if m.role == "user" else "model"
            contents.append({"role": role, "parts": [{"text": redact_sensitive_text(m.content)}]})

        system_instruction = {
            "parts": [{"text": redact_sensitive_text(self._build_system_instruction(assembled))}]
        }
        proposals: List[ToolProposal] = []
        tool_calls: List[ToolCall] = []
        detected_intent = "general_conversation"

        async with httpx.AsyncClient(timeout=20.0) as client:
            for _ in range(3):
                payload = {
                    "contents": contents,
                    "systemInstruction": system_instruction,
                    "tools": [{"functionDeclarations": _GEMINI_TOOL_DECLARATIONS}],
                    "generationConfig": {
                        "temperature": 0.4,
                        "maxOutputTokens": 900,
                    },
                }
                resp = await client.post(url, headers={"x-goog-api-key": key}, json=payload)
                resp.raise_for_status()
                data = resp.json()
                candidates = data.get("candidates", [])
                if not candidates:
                    break

                candidate = candidates[0]
                if candidate.get("finishReason") not in (None, "STOP"):
                    raise RuntimeError("Gemini did not complete the response")
                parts = candidate.get("content", {}).get("parts", [])
                if not isinstance(parts, list) or any(not isinstance(p, dict) for p in parts):
                    raise RuntimeError("Invalid Gemini response parts")
                fn_calls = [p["functionCall"] for p in parts if "functionCall" in p]
                text_parts = [
                    p["text"] for p in parts
                    if isinstance(p.get("text"), str) and p["text"] and not p.get("thought")
                ]

                if not fn_calls:
                    reply = "\n".join(text_parts).strip()
                    if not reply:
                        raise RuntimeError("Gemini returned no visible answer")
                    return ChatResponse(
                        reply=reply,
                        role="assistant",
                        intent=detected_intent,
                        tool_calls=tool_calls,
                        tool_proposals=proposals,
                        knowledge_route=str(assembled["route"]["route"].value),
                        retrieved_memories=assembled["memories"][:5],
                        requires_confirmation=any(p.requires_confirmation for p in proposals),
                        metadata={"provider": "gemini", "model": self.model},
                        session_id=session_id,
                    )

                # Separate read-only calls (execute immediately & feed back) vs state-changing calls (emit proposals)
                detected_intent, read_only_obs = self._partition_tool_calls(
                    fn_calls=fn_calls,
                    user_id=user_id,
                    tz_name=tz_name,
                    source=source,
                    detected_intent=detected_intent,
                    proposals=proposals,
                    tool_calls=tool_calls,
                )
                # Echo actual Gemini call IDs when present; never invent one.
                call_ids = {str(fc["id"]) for fc in fn_calls if fc.get("id")}
                read_only_responses: List[Dict[str, Any]] = [
                    {"functionResponse": {"name": fn_name, "response": obs,
                        **({"id": call_id} if call_id in call_ids else {})}}
                    for call_id, fn_name, obs in read_only_obs
                ]

                if proposals:
                    reply = f"I prepared one proposal: {proposals[0].summary}. Please review and confirm. Any additional changes need separate review."
                    return ChatResponse(
                        reply=reply,
                        role="assistant",
                        intent=detected_intent,
                        tool_calls=tool_calls,
                        tool_proposals=proposals,
                        knowledge_route=str(assembled["route"]["route"].value),
                        retrieved_memories=assembled["memories"][:5],
                        requires_confirmation=True,
                        metadata={"provider": "gemini", "model": self.model},
                        session_id=session_id,
                    )

                if read_only_responses:
                    contents.append({"role": "model", "parts": parts})
                    contents.append({"role": "user", "parts": read_only_responses})
                    continue

                break

        raise RuntimeError("Gemini produced no usable candidate response")

    def _summarize_proposal(self, tool_name: str, args: Dict[str, Any]) -> str:
        if tool_name == "create_reminder":
            return f"Remind '{args.get('title', '')}' at {args.get('scheduled_at', '')}"
        if tool_name == "create_task":
            return f"Create {args.get('priority', 'medium')} priority task '{args.get('title', '')}'"
        if tool_name == "complete_task":
            return f"Mark task '{args.get('title_query') or args.get('task_id', '')}' as done"
        if tool_name == "reschedule_task":
            return f"Reschedule task to {args.get('new_due_date', '')}"
        if tool_name == "create_calendar_event":
            return f"Schedule event '{args.get('title', '')}' at {args.get('start_time', '')}"
        if tool_name == "save_memory":
            return f"Save {args.get('category', 'knowledge')} memory: {args.get('content', '')}"
        if tool_name == "create_note":
            return f"Save note: {args.get('content', '')[:80]}"
        if tool_name == "launch_app":
            return f"Open {args.get('app_name', 'app')}"
        return f"Execute {tool_name}"

    # ── Upgraded Multilingual Offline Cognitive Engine ────────────────────────

    def _heuristic_reasoning(
        self,
        *,
        messages: List[ChatMessage],
        session_id: str,
        user_id: str,
        tz_name: str,
        source: str,
        assembled: Dict[str, Any],
    ) -> ChatResponse:
        raw_text = messages[-1].content.strip() if messages else ""
        cleaned = re.sub(r"^\s*(?:hey\s+)?nimmy\s*[,:-]?\s*", "", raw_text, flags=re.I).strip()
        lower = cleaned.lower()
        route = str(assembled["route"]["route"].value)
        base_kwargs = {
            "session_id": session_id,
            "knowledge_route": route,
            "retrieved_memories": assembled["memories"][:5],
            "metadata": {"provider": "offline_cognitive_engine"},
        }

        # 1. Self-Correction Turn ("No, 9 PM", "Nahi, 9 baje", "Nimmy galat hai...")
        correction_resp = self._try_handle_correction(
            cleaned=cleaned,
            lower=lower,
            user_id=user_id,
            tz_name=tz_name,
            source=source,
            assembled=assembled,
            base_kwargs=base_kwargs,
        )
        if correction_resp is not None:
            return correction_resp

        # 2. "What happened?" / "Kal kya hua?"
        if any(
            p in lower
            for p in (
                "what happened",
                "kal kya hua",
                "aaj kya hua",
                "what did i do",
                "timeline",
            )
        ):
            target = "yesterday" if ("yesterday" in lower or "kal" in lower) else "today"
            timeline = what_happened_engine.synthesize_timeline(
                target_date=target,
                user_id=user_id,
            )
            if timeline.events:
                lines = [f"• [{e.time}] ({e.source}) {e.title}" for e in timeline.events[:6]]
                reply = f"{timeline.summary}\n" + "\n".join(lines)
            else:
                reply = timeline.summary
            return ChatResponse(
                reply=reply,
                intent="timeline_query",
                metadata={**base_kwargs["metadata"], "timeline": timeline.model_dump()},
                session_id=session_id,
                knowledge_route=route,
                retrieved_memories=base_kwargs["retrieved_memories"],
            )

        # 3. "What should I do now?" / "Abhi kya karu?"
        if any(
            p in lower
            for p in (
                "what should i do now",
                "what should i do next",
                "abhi kya karu",
                "aage kya karu",
                "what to focus on",
            )
        ):
            return self._recommend_next_action(user_id=user_id, base_kwargs=base_kwargs)

        # 4. "Plan my day" / "Aaj ka plan" / "Daily briefing"
        if any(p in lower for p in ("plan my day", "today's plan", "aaj ka plan", "mera plan", "schedule my day")):
            plan = self._tools.build_day_plan(user_id=user_id)
            blocks_txt = "\n".join(f"• {b['time']} — [{b['type']}] {b['title']}" for b in plan["blocks"][:6])
            reply = f"{plan['summary']}" + (f"\n{blocks_txt}" if blocks_txt else "")
            return ChatResponse(
                reply=reply,
                intent="plan_day",
                metadata={**base_kwargs["metadata"], "plan": plan},
                session_id=session_id,
                knowledge_route=route,
                retrieved_memories=base_kwargs["retrieved_memories"],
            )

        if any(p in lower for p in ("daily briefing", "morning briefing", "evening briefing", "aaj ka briefing")):
            brief = self._tools.build_daily_briefing(user_id=user_id)
            reply = f"{brief['greeting']} {brief['task_summary']} {brief['reminder_alert']}"
            return ChatResponse(
                reply=reply,
                intent="daily_briefing",
                metadata={**base_kwargs["metadata"], "briefing": brief},
                session_id=session_id,
                knowledge_route=route,
                retrieved_memories=base_kwargs["retrieved_memories"],
            )

        # 5. Memory Recall ("What do you know about...", "Kya yaad hai...")
        if any(
            p in lower
            for p in (
                "what do you know about",
                "recall ",
                "what did i say about",
                "search memory",
                "kya yaad hai",
                "mere baare mein kya yaad",
                "dhundho",
            )
        ):
            q = re.sub(
                r"^(what\s+do\s+you\s+know\s+about|recall|what\s+did\s+i\s+say\s+about|search\s+memory(?:\s+for)?|kya\s+yaad\s+hai(?:\s+about)?)\s*:?\s*",
                "",
                cleaned,
                flags=re.I,
            ).strip()
            res = self._tools.execute_read_only(
                user_id=user_id,
                tool_name="search_memory",
                arguments={"query": q or cleaned, "limit": 5},
            )
            found = res["memories"]
            if found:
                facts = "\n".join(f"• [{m['category']}] {m['content']}" for m in found)
                reply = f"Here is what I found in your memory:\n{facts}"
            else:
                reply = f"I checked your memory vault for \"{q or cleaned}\", and nothing matching is saved yet."
            return ChatResponse(
                reply=reply,
                intent="memory_recall",
                tool_calls=[ToolCall(name="search_memory", arguments={"query": q or cleaned})],
                **base_kwargs,
            )

        # 6. Memory Storage ("Remember this...", "Yaad rakhna...")
        if any(
            p in lower
            for p in (
                "remember this",
                "remember that",
                "save memory",
                "store memory",
                "yaad rakh",
                "yaad kar",
                "save this as",
            )
        ) or lower.startswith("i prefer "):
            content = re.sub(
                r"^(?:please\s+)?(?:remember\s+(?:this|that)|save\s+memory|store\s+memory|yaad\s+rakhna|yaad\s+rakh|yaad\s+kar|save\s+this\s+as\s+(?:an?\s+)?note)\s*:?\s*",
                "",
                cleaned,
                flags=re.I,
            ).strip()
            if not content:
                return ChatResponse(
                    reply="What would you like me to remember?",
                    intent="memory_storage",
                    clarification="What would you like me to remember?",
                    **base_kwargs,
                )
            cat = (
                "preference"
                if any(k in lower for k in ("prefer", "like", "pasand"))
                else "goal"
                if "goal" in lower
                else "project"
                if "project" in lower
                else "knowledge"
            )
            args = {"content": content, "category": cat}
            prop = self._tools.build_proposal(
                user_id=user_id,
                tool_name="save_memory",
                intent="memory_storage",
                arguments=args,
                summary=self._summarize_proposal("save_memory", args),
                source=source,
            )
            return ChatResponse(
                reply=f"I prepared a memory to save ({cat}): \"{content}\". Please confirm to store it.",
                intent="memory_storage",
                tool_calls=[ToolCall(name="save_memory", arguments=args)],
                tool_proposals=[prop],
                requires_confirmation=True,
                **base_kwargs,
            )

        # 7. Reminder Creation ("Remind me...", "Mujhe yaad dilao...")
        if any(
            p in lower
            for p in (
                "remind me",
                "set a reminder",
                "create reminder",
                "mujhe remind",
                "reminder lagao",
                "yaad dilao",
                "yaad dilana",
            )
        ):
            body = re.sub(
                r"^(?:please\s+)?(?:remind\s+me(?:\s+to\b)?|set\s+a\s+reminder(?:\s+to\b|\s+for\b)?|create\s+reminder(?:\s+for\b)?|mujhe\s+remind\s+karo|reminder\s+lagao|mujhe\s+yaad\s+dilao)\s*:?\s*",
                "",
                cleaned,
                flags=re.I,
            ).strip()
            parsed = parse_schedule_expression(body, tz_name=tz_name)
            if parsed.clarification:
                return ChatResponse(
                    reply=parsed.clarification,
                    intent="reminder_creation",
                    clarification=parsed.clarification,
                    **base_kwargs,
                )
            if not parsed.scheduled_at_utc:
                msg = "I understood the reminder, but I need a time such as 'tomorrow at 9 AM' or 'in 30 minutes'."
                return ChatResponse(
                    reply=msg,
                    intent="reminder_creation",
                    clarification=msg,
                    **base_kwargs,
                )
            title = re.sub(r"^(?:to|ki)\s+", "", parsed.cleaned_title, flags=re.I).strip(" .!?") or body
            args = {
                "title": title[:1].upper() + title[1:] if title else "Reminder",
                "scheduled_at": parsed.scheduled_at_utc,
                "timezone": tz_name,
                **({"recurrence": parsed.recurrence} if parsed.recurrence else {}),
            }
            prop = self._tools.build_proposal(
                user_id=user_id,
                tool_name="create_reminder",
                intent="reminder_creation",
                arguments=args,
                summary=self._summarize_proposal("create_reminder", args),
                source=source,
            )
            return ChatResponse(
                reply=f"I prepared a reminder for \"{args['title']}\". Please confirm to schedule it.",
                intent="reminder_creation",
                tool_calls=[ToolCall(name="create_reminder", arguments=args)],
                tool_proposals=[prop],
                requires_confirmation=True,
                **base_kwargs,
            )

        # 8. Complete Task ("Mark X done", "Complete task X", "X ho gaya")
        complete_match = re.match(
            r"^(?:mark|complete|finish|done)\s+(?:task\s+)?(.+?)(?:\s+as\s+(?:done|complete|completed))?$",
            cleaned,
            re.I,
        ) or re.match(r"^(.+?)\s+(?:ho\s+gaya|kar\s+liya|complete\s+karo)$", cleaned, re.I)
        if complete_match and any(k in lower for k in ("mark ", "complete ", "finish ", "ho gaya", "kar liya")):
            query_title = complete_match.group(1).strip(" .!?")
            eligible = [t for t in self._store.list_tasks(user_id, limit=2000) if t["status"] != "done"]
            exact = [t for t in eligible if query_title and t["title"].strip().casefold() == query_title.casefold()]
            matches = exact or [t for t in eligible if query_title and query_title.casefold() in t["title"].casefold()]
            if len(matches) != 1:
                question = "Which existing task do you mean? Please select the exact task."
                return ChatResponse(reply=question, intent="task_completion", clarification=question, **base_kwargs)
            task = matches[0]
            args = {"task_id": task["id"]}
            prop = self._tools.build_proposal(
                user_id=user_id,
                tool_name="complete_task",
                intent="task_completion",
                arguments=args,
                summary=self._summarize_proposal("complete_task", args),
                source=source,
            )
            label = task["title"] if task else query_title
            return ChatResponse(
                reply=f"Ready to mark '{label}' as completed. Please confirm.",
                intent="task_completion",
                tool_calls=[ToolCall(name="complete_task", arguments=args)],
                tool_proposals=[prop],
                requires_confirmation=True,
                **base_kwargs,
            )

        # 9. Task Creation ("Create task...", "Task banao...", "Kaam add karo...")
        if any(
            p in lower
            for p in (
                "create task",
                "create a task",
                "add task",
                "add a task",
                "new task",
                "task:",
                "todo:",
                "task banao",
                "kaam add",
                "yeh karna hai",
            )
        ):
            title_body = re.sub(
                r"^(?:please\s+)?(?:create|add|new)\s+(?:a\s+)?task(?:\s+to)?\s*:?\s*|^(?:task|todo)\s*:?\s*|^(?:task\s+banao|kaam\s+add\s+karo)\s*:?\s*",
                "",
                cleaned,
                flags=re.I,
            ).strip()
            priority = "medium"
            if re.search(r"\b(?:urgent(?:ly)?|critical|asap|jaldi|foran)\b", lower):
                priority = "urgent"
            elif re.search(r"\b(?:high\s+priority|important|zaroori)\b", lower):
                priority = "high"
            elif re.search(r"\b(?:low\s+priority|minor)\b", lower):
                priority = "low"

            sched = parse_schedule_expression(title_body, tz_name=tz_name)
            if sched.clarification:
                return ChatResponse(reply=sched.clarification, intent="task_creation", clarification=sched.clarification, **base_kwargs)
            title = re.sub(
                r"\b(?:with\s+)?(?:urgent|critical|high\s+priority|low\s+priority|important)\b",
                "",
                sched.cleaned_title or title_body,
                flags=re.I,
            ).strip(" .!?")
            if not title:
                return ChatResponse(
                    reply="What should the task title be?",
                    intent="task_creation",
                    clarification="What should the task title be?",
                    **base_kwargs,
                )
            args = {
                "title": title[:1].upper() + title[1:],
                "priority": priority,
                **({"due_date": sched.scheduled_at_utc} if sched.scheduled_at_utc else {}),
            }
            prop = self._tools.build_proposal(
                user_id=user_id,
                tool_name="create_task",
                intent="task_creation",
                arguments=args,
                summary=self._summarize_proposal("create_task", args),
                source=source,
            )
            return ChatResponse(
                reply=f"I prepared a {priority} priority task: \"{args['title']}\". Please confirm to add it.",
                intent="task_creation",
                tool_calls=[ToolCall(name="create_task", arguments=args)],
                tool_proposals=[prop],
                requires_confirmation=True,
                **base_kwargs,
            )

        # 10. Calendar Event Scheduling ("Schedule meeting...", "Meeting rakho...")
        if any(
            p in lower
            for p in (
                "schedule ",
                "add event",
                "new event",
                "calendar:",
                "meeting rakho",
                "schedule karo",
            )
        ):
            ev_body = re.sub(
                r"^(?:schedule(?:\s+(?:a|an))?(?:\s+event(?:\s+for)?)?|add\s+event|new\s+event|calendar|meeting\s+rakho|schedule\s+karo)\s*:?\s*",
                "",
                cleaned,
                flags=re.I,
            ).strip()
            sched = parse_schedule_expression(ev_body, tz_name=tz_name)
            if sched.clarification:
                return ChatResponse(
                    reply=sched.clarification,
                    intent="calendar_scheduling",
                    clarification=sched.clarification,
                    **base_kwargs,
                )
            start_iso = sched.scheduled_at_utc
            if not start_iso:
                question = "What date and time should I use for that event?"
                return ChatResponse(reply=question, intent="calendar_scheduling", clarification=question, **base_kwargs)
            start_dt = datetime.fromisoformat(start_iso)
            end_iso = (start_dt + timedelta(hours=1)).isoformat()
            ev_title = (sched.cleaned_title or ev_body).strip(" .!?") or "Scheduled Event"
            ev_type = "meeting" if "meeting" in lower else "deadline" if "deadline" in lower else "personal"
            args = {
                "title": ev_title[:1].upper() + ev_title[1:],
                "start_time": start_iso,
                "end_time": end_iso,
                "event_type": ev_type,
            }
            prop = self._tools.build_proposal(
                user_id=user_id,
                tool_name="create_calendar_event",
                intent="calendar_scheduling",
                arguments=args,
                summary=self._summarize_proposal("create_calendar_event", args),
                source=source,
            )
            return ChatResponse(
                reply=f"I prepared a calendar event: \"{args['title']}\". Please confirm to schedule it.",
                intent="calendar_scheduling",
                tool_calls=[ToolCall(name="create_calendar_event", arguments=args)],
                tool_proposals=[prop],
                requires_confirmation=True,
                **base_kwargs,
            )

        # 11. Quick Note ("Make a note...", "Note karo...")
        if any(p in lower for p in ("make a note", "write this down", "quick note", "note karo", "likh do", "likh lo")):
            content = re.sub(
                r"^(?:make\s+a\s+note|write\s+this\s+down|quick\s+note|note\s+karo|likh\s+do|likh\s+lo)\s*:?\s*",
                "",
                cleaned,
                flags=re.I,
            ).strip()
            if not content:
                return ChatResponse(
                    reply="What would you like me to write in the note?",
                    intent="note_creation",
                    clarification="What would you like me to write in the note?",
                    **base_kwargs,
                )
            args = {"title": "Quick Note", "content": content}
            prop = self._tools.build_proposal(
                user_id=user_id,
                tool_name="create_note",
                intent="note_creation",
                arguments=args,
                summary=self._summarize_proposal("create_note", args),
                source=source,
            )
            return ChatResponse(
                reply="I prepared a quick note. Please confirm to save it.",
                intent="note_creation",
                tool_calls=[ToolCall(name="create_note", arguments=args)],
                tool_proposals=[prop],
                requires_confirmation=True,
                **base_kwargs,
            )

        # 12. App Launch ("Open YouTube", "WhatsApp kholo")
        if re.match(r"^(?:open|launch|start|khol|kholo|ouvre)\s+", lower) or lower.endswith((" kholo", " khol do")):
            app_raw = re.sub(r"^(?:open|launch|start|khol|kholo|ouvre)\s+(?:the\s+)?", "", cleaned, flags=re.I)
            app_raw = re.sub(r"\s+(?:kholo|khol\s+do|chalu\s+karo)$", "", app_raw, flags=re.I).strip(" .!?")
            if app_raw:
                display_name, pkg = resolve_app_package(app_raw)
                args = {"app_name": display_name, "package_name": pkg}
                prop = self._tools.build_proposal(
                    user_id=user_id,
                    tool_name="launch_app",
                    intent="launch_app",
                    arguments=args,
                    summary=self._summarize_proposal("launch_app", args),
                    source=source,
                )
                return ChatResponse(
                    reply=f"Ready to open {display_name}. Please confirm.",
                    intent="launch_app",
                    tool_calls=[ToolCall(name="launch_app", arguments=args)],
                    tool_proposals=[prop],
                    requires_confirmation=True,
                    **base_kwargs,
                )

        # 13. Task Listing ("Show my tasks", "Mere tasks dikhao")
        if any(p in lower for p in ("show my tasks", "list tasks", "what are my tasks", "mere tasks", "pending tasks")):
            res = self._tools.execute_read_only(user_id=user_id, tool_name="search_tasks", arguments={})
            tasks = [t for t in res["tasks"] if t.get("status") != "done"]
            if tasks:
                lines = "\n".join(f"• [{t['priority'].upper()}] {t['title']}" for t in tasks[:6])
                reply = f"You have {len(tasks)} pending task(s):\n{lines}"
            else:
                reply = "You have no pending tasks right now."
            return ChatResponse(reply=reply, intent="task_search", **base_kwargs)

        # 14. General Conversational / Hinglish-aware response
        task_count = len([t for t in assembled["tasks"] if t.get("status") != "done"])
        rem_count = len([r for r in assembled["reminders"] if r.get("status") == "pending"])
        mem_count = len(assembled["memories"])
        if any(g in lower for g in ("hello", "hi", "hey", "namaste", "kaise ho")):
            reply = (
                f"Hello! I am Nimmy. You currently have {task_count} pending task(s), "
                f"{rem_count} reminder(s), and {mem_count} saved memor{'y' if mem_count == 1 else 'ies'}. "
                "Tell me what to remind, schedule, remember, or plan."
            )
        elif assembled["route"]["requires_external_search"] and not self.api_keys:
            reply = (
                "That requires live external information or a configured Gemini API key. "
                "Right now I am running in local mode — add GEMINI_API_KEY in `.env` for live AI answers, "
                "or ask me about your tasks, reminders, memories, notes, or daily plan."
            )
        else:
            reply = (
                "I heard you. Try commands like 'Remind me tomorrow at 9 AM to...', "
                "'Create urgent task...', 'Remember this: ...', 'Plan my day', or 'What happened today?'. "
                "(Tip: add GEMINI_API_KEY in `.env` to unlock full generative reasoning.)"
            )
        return ChatResponse(reply=reply, intent="general_conversation", **base_kwargs)

    def _try_handle_correction(
        self,
        *,
        cleaned: str,
        lower: str,
        user_id: str,
        tz_name: str,
        source: str,
        assembled: Dict[str, Any],
        base_kwargs: Dict[str, Any],
    ) -> Optional[ChatResponse]:
        is_correction = any(
            lower.startswith(prefix)
            for prefix in ("no,", "no ", "nahi", "galat", "wrong", "actually", "instead", "change it to", "make it ")
        ) or "nimmy galat hai" in lower
        if not is_correction:
            return None

        # Find most recent assistant proposal in this session
        prev_proposal: Optional[Dict[str, Any]] = None
        for turn in reversed(assembled.get("recent_turns", [])):
            if turn.get("role") == "assistant" and turn.get("tool_proposals"):
                prev_proposal = turn["tool_proposals"][0]
                break

        stripped = re.sub(
            r"^(?:no[, ]+|nahi[, ]+|actually[, ]+|instead[, ]+|change\s+it\s+to\s+|make\s+it\s+|nimmy\s+galat\s+hai[, ]*)\s*",
            "",
            cleaned,
            flags=re.I,
        ).strip()

        if prev_proposal and prev_proposal.get("tool_name") in ("create_reminder", "create_calendar_event"):
            stored = self._tools.ledger.get(user_id, str(prev_proposal.get("request_id", "")))
            if stored is None or stored["state"] not in {"pending", "approved"}:
                question = "That proposal is no longer pending. Select the saved record to review a change."
                return ChatResponse(reply=question, intent="correction", clarification=question, **base_kwargs)
            try:
                self._tools.ledger.require_live(stored)
            except ValueError:
                question = "That review expired. Request the action again before changing it."
                return ChatResponse(reply=question, intent="correction", clarification=question, **base_kwargs)
            parsed = parse_schedule_expression(stripped, tz_name=tz_name)
            if parsed.clarification:
                return ChatResponse(
                    reply=parsed.clarification,
                    intent="correction",
                    clarification=parsed.clarification,
                    **base_kwargs,
                )
            if parsed.scheduled_at_utc:
                tool_name = prev_proposal["tool_name"]
                old_args = dict(prev_proposal.get("arguments") or {})
                old_time = old_args.get("scheduled_at") or old_args.get("start_time") or "previous time"
                new_args = {**old_args}
                if tool_name == "create_reminder":
                    new_args["scheduled_at"] = parsed.scheduled_at_utc
                else:
                    new_args["start_time"] = parsed.scheduled_at_utc
                    new_dt = datetime.fromisoformat(parsed.scheduled_at_utc)
                    new_args["end_time"] = (new_dt + timedelta(hours=1)).isoformat()

                with self._store.transaction():
                    corr_res = correction_engine.process_correction(
                        original_data=str(old_time),
                        corrected_data=parsed.scheduled_at_utc,
                        context=tool_name,
                        user_id=user_id,
                    )
                    prop = self._tools.build_proposal(
                        user_id=user_id,
                        tool_name=tool_name,
                        intent="correction",
                        arguments=new_args,
                        summary=self._summarize_proposal(tool_name, new_args),
                        source=source,
                    )
                return ChatResponse(
                    reply=f"{corr_res['response']} Please confirm the updated proposal.",
                    intent="correction",
                    tool_calls=[ToolCall(name=tool_name, arguments=new_args)],
                    tool_proposals=[prop],
                    requires_confirmation=True,
                    **base_kwargs,
                )

        # Generic correction acknowledgement & learning log
        orig_text = "Previous response"
        for turn in reversed(assembled.get("recent_turns", [])):
            if turn.get("role") == "assistant":
                orig_text = turn.get("content", orig_text)[:120]
                break

        corr_res = correction_engine.process_correction(
            original_data=orig_text,
            corrected_data=stripped or cleaned,
            context="conversation_correction",
            user_id=user_id,
        )
        return ChatResponse(
            reply=corr_res["response"],
            intent="correction",
            **base_kwargs,
        )

    def _recommend_next_action(
        self, *, user_id: str, base_kwargs: Dict[str, Any]
    ) -> ChatResponse:
        tasks = [t for t in self._store.list_tasks(user_id, limit=50) if t.get("status") != "done"]
        reminders = [r for r in self._store.list_reminders(user_id, limit=20) if r.get("status") == "pending"]
        priority_rank = {"urgent": 0, "high": 1, "medium": 2, "low": 3}
        tasks.sort(key=lambda t: priority_rank.get(str(t.get("priority", "medium")).lower(), 2))

        if tasks:
            top = tasks[0]
            msg = f"Focus on your {top['priority'].upper()} priority task first: '{top['title']}'."
            if reminders:
                msg += f" Also keep in mind your upcoming reminder: '{reminders[0]['title']}'."
        elif reminders:
            msg = f"You have no open tasks. Your next scheduled reminder is '{reminders[0]['title']}'."
        else:
            msg = "You have no pending tasks or reminders right now. Tell me a goal or task to get started."

        return ChatResponse(
            reply=msg,
            intent="next_action_advice",
            **base_kwargs,
        )


llm_engine = LLMEngine()
