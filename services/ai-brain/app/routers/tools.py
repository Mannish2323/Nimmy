"""Controlled tools, immutable approval reviews and non-executing receipts."""
from __future__ import annotations
from typing import Any, Dict, List, Optional
from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, ConfigDict, Field, ValidationError
from ..schemas import (AuditLogItem, ToolExecuteRequest, ToolExecuteResponse,
    ToolProposal, ToolProposalRequest, ToolApprovalRequest, ToolApprovalResponse,
    LocalToolReceiptRequest, LocalToolReceiptResponse)
from ..services.auth_guard import AuthContext, resolve_auth_context
from ..services.storage_store import nimmy_store
from ..services.tool_engine import tool_engine
from ..services.action_ledger import ActionConflict
router = APIRouter()

class ToolCancelRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    request_id: str = Field(min_length=1, max_length=128)
    tool_name: str = Field(min_length=1, max_length=80)
    source: str = Field(default="text", max_length=32)
    reason: Optional[str] = Field(default=None, max_length=500)

def _action_error(exc: ValueError) -> HTTPException:
    if isinstance(exc, ActionConflict):
        return HTTPException(status_code=exc.status_code, detail={"code": exc.code, "message": str(exc)})
    if isinstance(exc, ValidationError):
        return HTTPException(status_code=422, detail={"code": "invalid_arguments", "errors": [
            {"location": list(e["loc"]), "type": e["type"], "message": e["msg"]}
            for e in exc.errors(include_input=False, include_context=False)
        ]})
    return HTTPException(status_code=400, detail={"code": "invalid_action", "message": str(exc)})

@router.post("/proposals", response_model=ToolProposal)
async def prepare_proposal(req: ToolProposalRequest, auth: AuthContext = Depends(resolve_auth_context)) -> ToolProposal:
    try:
        return tool_engine.build_proposal(user_id=auth.user_id, tool_name=req.tool_name,
            arguments=req.arguments, source=req.source, intent=req.tool_name,
            summary=f"Review {req.tool_name.replace('_', ' ')} and its exact arguments.")
    except ValueError as exc:
        raise _action_error(exc) from exc

@router.post("/proposals/{request_id}/approve", response_model=ToolApprovalResponse)
async def approve_proposal(request_id: str, req: ToolApprovalRequest, auth: AuthContext = Depends(resolve_auth_context)) -> ToolApprovalResponse:
    try:
        return tool_engine.approve(auth.user_id, request_id, req.arguments_hash)
    except ValueError as exc:
        raise _action_error(exc) from exc

@router.get("/proposals/{request_id}")
async def proposal_status(request_id: str, auth: AuthContext = Depends(resolve_auth_context)) -> Dict[str, Any]:
    try:
        return tool_engine.ledger.public_status(auth.user_id, request_id)
    except ValueError as exc:
        raise _action_error(exc) from exc

@router.post("/receipts", response_model=LocalToolReceiptResponse)
async def record_local_receipt(req: LocalToolReceiptRequest, auth: AuthContext = Depends(resolve_auth_context)) -> LocalToolReceiptResponse:
    """Record a client-reported outcome; never execute or synchronize entities."""
    try:
        return tool_engine.ledger.record_local_receipt(auth.user_id, req)
    except ValueError as exc:
        raise _action_error(exc) from exc

@router.post("/execute", response_model=ToolExecuteResponse)
async def execute_tool(req: ToolExecuteRequest, auth: AuthContext = Depends(resolve_auth_context)) -> ToolExecuteResponse:
    try:
        return tool_engine.execute(user_id=auth.user_id, req=req)
    except ValueError as exc:
        raise _action_error(exc) from exc

@router.post("/cancel")
async def cancel_tool(req: ToolCancelRequest, auth: AuthContext = Depends(resolve_auth_context)) -> Dict[str, Any]:
    try:
        audit_id = tool_engine.cancel(user_id=auth.user_id, request_id=req.request_id,
            tool_name=req.tool_name, source=req.source, reason=req.reason)
    except ValueError as exc:
        raise _action_error(exc) from exc
    return {"status": "cancelled", "audit_id": audit_id, "request_id": req.request_id}

@router.get("/audit", response_model=List[AuditLogItem])
async def list_audit_logs(limit: int = Query(50, ge=1, le=200), auth: AuthContext = Depends(resolve_auth_context)) -> List[AuditLogItem]:
    return [AuditLogItem(**r) for r in nimmy_store.list_audit_logs(auth.user_id, limit=limit)]

@router.get("/agenda")
async def get_agenda(auth: AuthContext = Depends(resolve_auth_context)) -> Dict[str, Any]:
    return {"reminders": nimmy_store.list_reminders(auth.user_id, limit=100),
        "calendar_events": nimmy_store.list_events(auth.user_id, limit=100),
        "notes": nimmy_store.list_notes(auth.user_id, limit=100)}
