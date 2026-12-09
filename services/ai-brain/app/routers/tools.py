"""
🟣 NIMMY AI Brain — Controlled Tools, Agenda & Audit Router
=============================================================
"""

from __future__ import annotations

from typing import Any, Dict, List, Optional
from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel

from ..schemas import AuditLogItem, ToolExecuteRequest, ToolExecuteResponse
from ..services.auth_guard import AuthContext, resolve_auth_context
from ..services.storage_store import nimmy_store
from ..services.tool_engine import tool_engine

router = APIRouter()


class ToolCancelRequest(BaseModel):
    request_id: str
    tool_name: str
    source: str = "text"
    reason: Optional[str] = None


@router.post("/execute", response_model=ToolExecuteResponse)
async def execute_tool(
    req: ToolExecuteRequest,
    auth: AuthContext = Depends(resolve_auth_context),
) -> ToolExecuteResponse:
    """Execute a validated ToolProposal only when confirmation policy is satisfied."""
    try:
        return tool_engine.execute(user_id=auth.user_id, req=req)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.post("/cancel")
async def cancel_tool(
    req: ToolCancelRequest,
    auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    """Audit explicit user cancellation of a pending ToolProposal."""
    audit_id = tool_engine.cancel(
        user_id=auth.user_id,
        request_id=req.request_id,
        tool_name=req.tool_name,
        source=req.source,
        reason=req.reason,
    )
    return {"status": "cancelled", "audit_id": audit_id, "request_id": req.request_id}


@router.get("/audit", response_model=List[AuditLogItem])
async def list_audit_logs(
    limit: int = Query(50, ge=1, le=200),
    auth: AuthContext = Depends(resolve_auth_context),
) -> List[AuditLogItem]:
    rows = nimmy_store.list_audit_logs(auth.user_id, limit=limit)
    return [AuditLogItem(**r) for r in rows]


@router.get("/agenda")
async def get_agenda(
    auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    """Return user-scoped reminders, calendar events, and notes."""
    return {
        "reminders": nimmy_store.list_reminders(auth.user_id, limit=100),
        "calendar_events": nimmy_store.list_events(auth.user_id, limit=100),
        "notes": nimmy_store.list_notes(auth.user_id, limit=100),
    }
