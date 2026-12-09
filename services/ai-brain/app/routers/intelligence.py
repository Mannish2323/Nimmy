"""
🟣 NIMMY AI Brain — Intelligence & Learning Router
===================================================
Endpoints for feedback, corrections, timeline synthesis,
candidate preference promotion, recording extraction, and 7-day expiry purge.
"""

from __future__ import annotations

from typing import Any, Dict, List
from fastapi import APIRouter, Depends, HTTPException

from ..schemas import (
    CorrectionRecord,
    CorrectionTurnRequest,
    FeedbackSubmission,
    RecordingExtractRequest,
    RecordingExtractResponse,
    TimelineQueryRequest,
    WhatHappenedResponse,
)
from ..services.auth_guard import AuthContext, resolve_auth_context
from ..services.intelligence.correction_engine import correction_engine
from ..services.intelligence.knowledge_router import knowledge_router
from ..services.intelligence.recording_processor import recording_processor
from ..services.intelligence.what_happened_engine import what_happened_engine
from ..services.storage_store import nimmy_store

router = APIRouter(prefix="/api/v1/intelligence", tags=["Intelligence & Learning"])


@router.post("/feedback")
async def submit_feedback(
    feedback: FeedbackSubmission,
    auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    """Log user thumbs-up / thumbs-down and error classification ('Nimmy Galat Hai')."""
    fb_id = nimmy_store.save_feedback(
        user_id=auth.user_id,
        session_id=feedback.session_id,
        message_id=feedback.message_id,
        is_positive=feedback.is_positive,
        error_category=feedback.error_category,
        feedback_text=feedback.feedback_text,
        suggested_correction=feedback.suggested_correction,
    )

    if not feedback.is_positive and feedback.suggested_correction:
        correction_engine.process_correction(
            original_data=feedback.feedback_text or "Previous output",
            corrected_data=feedback.suggested_correction,
            context=feedback.error_category,
            user_id=auth.user_id,
        )

    return {
        "status": "recorded",
        "feedback_id": fb_id,
        "is_positive": feedback.is_positive,
        "error_category": feedback.error_category,
        "message": "Feedback persisted to Nimmy's user-scoped learning store.",
    }


@router.post("/correct")
async def submit_correction(
    req: CorrectionTurnRequest,
    auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    """Direct user correction ('Nahi, maine 9 PM bola tha')."""
    return correction_engine.process_correction(
        original_data=req.original_data,
        corrected_data=req.corrected_data,
        context=req.context,
        user_id=auth.user_id,
    )


@router.get("/corrections/patterns", response_model=List[CorrectionRecord])
async def get_learned_patterns(
    auth: AuthContext = Depends(resolve_auth_context),
):
    return correction_engine.get_candidate_preferences(user_id=auth.user_id)


@router.post("/corrections/confirm/{record_id}", response_model=CorrectionRecord)
async def confirm_preference_rule(
    record_id: str,
    auth: AuthContext = Depends(resolve_auth_context),
):
    record = correction_engine.confirm_candidate_preference(
        record_id, user_id=auth.user_id
    )
    if not record:
        raise HTTPException(status_code=404, detail="Correction pattern not found")
    return record


@router.post("/what-happened", response_model=WhatHappenedResponse)
async def get_what_happened(
    req: TimelineQueryRequest,
    auth: AuthContext = Depends(resolve_auth_context),
):
    """Synthesize timeline across real persisted tasks, calendar, reminders, notes, and memories."""
    return what_happened_engine.synthesize_timeline(
        target_date=req.target_date or "today",
        user_id=auth.user_id,
    )


@router.post("/recording/extract-candidates", response_model=RecordingExtractResponse)
async def extract_recording_candidates(
    req: RecordingExtractRequest,
    auth: AuthContext = Depends(resolve_auth_context),
):
    """Extract candidate decisions/tasks/facts from transcript with 7-day temporary retention."""
    if not req.transcript.strip():
        raise HTTPException(status_code=400, detail="Transcript cannot be empty")
    return recording_processor.extract_candidates(
        req.transcript,
        user_id=auth.user_id,
        title=req.title,
        retention_status=req.retention_status,
        persist_recording=True,
    )


@router.post("/recordings/cleanup")
async def cleanup_expired_recordings(
    auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    """Delete expired temporary recordings from database storage."""
    deleted_count = nimmy_store.purge_expired_recordings(user_id=auth.user_id)
    return {"status": "cleaned", "deleted_count": deleted_count}


@router.post("/route")
async def route_query(
    query: str,
    auth: AuthContext = Depends(resolve_auth_context),
):
    """Inspect how Knowledge Router partitions a query (Personal vs External vs Conceptual)."""
    return knowledge_router.route_query(query)


@router.get("/traces")
async def list_user_traces(
    q: str = "",
    limit: int = 50,
    auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    """Return user-scoped execution traces (supports optional FTS5 query filter)."""
    traces = nimmy_store.list_traces(
        auth.user_id, limit=min(max(1, limit), 200), query=q or None
    )
    return {"traces": traces, "count": len(traces)}


@router.get("/traces/stats")
async def get_user_trace_stats(
    auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    """Return aggregated latency, token, and provider telemetry for this user."""
    return nimmy_store.get_trace_stats(auth.user_id)
