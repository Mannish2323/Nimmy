"""
🟣 NIMMY AI Brain — Summarize Router
======================================
"""

import re
from fastapi import APIRouter, Depends, HTTPException

from ..schemas import SummarizeRequest, SummarizeResponse
from ..services.auth_guard import AuthContext, resolve_auth_context

router = APIRouter()


@router.post("", response_model=SummarizeResponse)
async def summarize_text(
    request: SummarizeRequest,
    auth: AuthContext = Depends(resolve_auth_context),
) -> SummarizeResponse:
    """Summarize transcripts, notes, or long conversations into actionable key points."""
    text = request.text.strip()
    if not text:
        raise HTTPException(status_code=400, detail="Text cannot be empty")

    words = text.split()
    sentences = [s.strip() for s in re.split(r"[.!?\n]+", text) if len(s.strip()) > 4]

    action_words = ("task", "must", "need", "should", "schedule", "priority", "important", "deadline", "decide", "karna")
    key_points = [s for s in sentences if any(w in s.lower() for w in action_words)][:5]
    if not key_points:
        key_points = sentences[:4] if sentences else [text[: request.max_length]]

    summary_body = " ".join(key_points[:2])
    if len(summary_body) > request.max_length:
        summary_body = summary_body[: request.max_length - 3].rstrip() + "..."

    return SummarizeResponse(
        summary=f"Summary ({len(words)} words): {summary_body}",
        key_points=key_points,
        word_count=len(words),
    )
