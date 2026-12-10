"""
🟣 NIMMY AI Brain — Chat Router
=================================
"""

from fastapi import APIRouter, Depends, HTTPException

from ..schemas import ChatRequest, ChatResponse
from ..services.auth_guard import AuthContext, resolve_auth_context
from ..services.llm_engine import llm_engine

router = APIRouter()


@router.post("", response_model=ChatResponse)
async def handle_chat(
    request: ChatRequest,
    auth: AuthContext = Depends(resolve_auth_context),
) -> ChatResponse:
    """Primary conversational & controlled tool-proposal endpoint."""
    if not request.messages:
        raise HTTPException(status_code=400, detail="Messages list cannot be empty")

    session_id = request.session_id or "default"
    return await llm_engine.generate_response(
        messages=request.messages,
        session_id=session_id,
        context=request.context,
        user_id=auth.user_id,
        tz_name=request.timezone or "Asia/Kolkata",
        source=request.source or "text",
        auth=auth,
    )
