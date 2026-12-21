"""Authenticated NDJSON chat transport; action proposals use the existing engine."""
from __future__ import annotations

import asyncio
from contextlib import aclosing
import json
import re

from fastapi import APIRouter, Depends, HTTPException, Request
from fastapi.responses import StreamingResponse

from ..config import settings
from ..schemas import ChatRequest
from ..services.auth_guard import AuthContext, resolve_auth_context
from ..services.inference.answer_stream import StreamFailure, answer_events, configured_providers
from ..services.intelligence.knowledge_router import knowledge_router, KnowledgeSourceType
from ..services.security import RateLimitConfig, RateLimiter, redact_sensitive_text
from .chat import handle_chat

router = APIRouter()
_limiter = RateLimiter(RateLimitConfig(requests_per_minute=12, burst_size=3))
_slots = asyncio.Semaphore(4)
_EXPLICIT = re.compile(r"^(?:nimmy[,\s]+)?(?:ask\s+ai|ai\s+se\s+pucho)(?:\s*[:,-]\s*|\s+)", re.I)
_GENERAL = re.compile(r"^(?:what\s+is|what\s+are|why\s+|how\s+does|how\s+do|explain\b|define\b|tell\s+me\s+about\b)|\bkya\s+hai[?.!]*$|\bsamjhao[?.!]*$", re.I)


def _line(event: dict) -> bytes:
    return (json.dumps(event, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8")


def _question(query: str) -> tuple[str, bool, bool]:
    explicit = bool(_EXPLICIT.match(query))
    prompt = _EXPLICIT.sub("", query, count=1).strip()
    route = knowledge_router.route_query(prompt)
    general = explicit or (route["route"] == KnowledgeSourceType.CONCEPTUAL_AI and bool(_GENERAL.search(prompt)))
    return prompt, general, bool(route["requires_external_search"])


@router.post("/stream")
async def stream_chat(
    payload: ChatRequest,
    request: Request,
    auth: AuthContext = Depends(resolve_auth_context),
):
    # Even an opted-in local device namespace is not allowed to spend cloud quota.
    if not auth.is_authenticated:
        raise HTTPException(status_code=401, detail="Verified sign-in is required")
    if not settings.NIMMY_OWNER_SUBJECTS:
        raise HTTPException(status_code=503, detail="Stream owner policy is not configured")
    if auth.user_id not in settings.NIMMY_OWNER_SUBJECTS:
        raise HTTPException(status_code=403, detail="This identity is not enabled")
    if not payload.messages or payload.messages[-1].role != "user":
        raise HTTPException(status_code=400, detail="A user message is required")
    if len(payload.messages) > 12 or any(len(m.content) > 8000 for m in payload.messages):
        raise HTTPException(status_code=413, detail="Chat request exceeds limits")
    if not _limiter.check(auth.user_id)[0]:
        raise HTTPException(status_code=429, detail="Chat rate limit exceeded")
    prompt, general, live = _question(payload.messages[-1].content.strip())
    if not prompt:
        raise HTTPException(status_code=400, detail="A question is required")

    async def events():
        if _slots.locked():
            yield _line({"type": "error", "code": "busy", "partial": False})
            return
        async with _slots:
            if general:
                if live:
                    yield _line({"type": "error", "code": "live_data_unavailable", "partial": False})
                    return
                try:
                    providers = configured_providers(settings)
                except StreamFailure as exc:
                    yield _line({"type": "error", "code": exc.code, "partial": False})
                    return
                # This path transmits only the redacted last question, not the
                # mobile context, history, user id, or any model-facing tools.
                async with aclosing(answer_events(providers, redact_sensitive_text(prompt))) as output:
                    async for event in output:
                        if await request.is_disconnected():
                            return
                        yield _line(event)
            else:
                # Don't stream unvalidated tool arguments. The final typed
                # response uses exactly the current controlled chat endpoint.
                try:
                    async with asyncio.timeout(90):
                        response = await handle_chat(payload, auth)
                except TimeoutError:
                    yield _line({"type": "error", "code": "timeout", "partial": False})
                    return
                except Exception:
                    yield _line({"type": "error", "code": "chat_unavailable", "partial": False})
                    return
                if not await request.is_disconnected():
                    yield _line({"type": "final", "response": response.model_dump(mode="json")})

    return StreamingResponse(events(), media_type="application/x-ndjson", headers={
        "Cache-Control": "no-store, no-transform", "X-Accel-Buffering": "no",
    })
