"""Phase 10 Automation Scheduler, TOML Skill Manifests, and MCP Discovery Router."""

from __future__ import annotations

from datetime import datetime
from typing import Any, Dict, List, Optional

import httpx
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

from ..config import settings
from ..services.auth_guard import AuthContext, resolve_auth_context
from ..services.automation import (
    MCPDiscoveryError,
    MCPHttpClient,
    automation_engine,
    execute_skill_manifest,
    parse_skill_toml,
    propose_mcp_tool_call,
)
from ..services.storage_store import nimmy_store

router = APIRouter()


class AutomationCreateRequest(BaseModel):
    name: str
    description: str = ""
    trigger_type: str  # interval | once | daily_time
    trigger_config: Dict[str, Any] = Field(default_factory=dict)
    action_type: str  # daily_briefing | propose_tool | skill
    action_config: Dict[str, Any] = Field(default_factory=dict)


class RunDueRequest(BaseModel):
    now_iso: Optional[str] = None


class SkillPreviewRequest(BaseModel):
    toml: str
    variables: Dict[str, Any] = Field(default_factory=dict)


class MCPDiscoverRequest(BaseModel):
    url: str
    token: Optional[str] = None
    allow_private: bool = False


class MCPProposeRequest(BaseModel):
    server_name: str
    tool_name: str
    arguments: Dict[str, Any] = Field(default_factory=dict)


@router.get("")
async def list_automations(auth: AuthContext = Depends(resolve_auth_context)) -> List[Dict[str, Any]]:
    return nimmy_store.list_automations(auth.user_id)


@router.post("")
async def create_automation(
    req: AutomationCreateRequest,
    auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    try:
        return automation_engine.create_rule(
            user_id=auth.user_id,
            name=req.name,
            description=req.description,
            trigger_type=req.trigger_type,
            trigger_config=req.trigger_config,
            action_type=req.action_type,
            action_config=req.action_config,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.post("/{rule_id}/pause")
async def pause_automation(
    rule_id: str,
    auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    updated = automation_engine.set_status(auth.user_id, rule_id, "paused")
    if not updated:
        raise HTTPException(status_code=404, detail="Automation rule not found")
    return updated


@router.post("/{rule_id}/resume")
async def resume_automation(
    rule_id: str,
    auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    updated = automation_engine.set_status(auth.user_id, rule_id, "active")
    if not updated:
        raise HTTPException(status_code=404, detail="Automation rule not found")
    return updated


@router.delete("/{rule_id}")
async def delete_automation(
    rule_id: str,
    auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    if not nimmy_store.delete_automation(auth.user_id, rule_id):
        raise HTTPException(status_code=404, detail="Automation rule not found")
    return {"status": "deleted", "id": rule_id}


@router.post("/run-due")
async def run_due_automations(
    req: RunDueRequest | None = None,
    auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    ref_dt = None
    if req and req.now_iso:
        # Clock injection is for explicitly enabled local development tests only.
        if not (settings.NIMMY_ALLOW_LOCAL_BRAIN and auth.auth_mode == "local" and not auth.is_authenticated):
            raise HTTPException(status_code=400, detail="now_iso is only available in local development")
        try:
            ref_dt = datetime.fromisoformat(req.now_iso.replace("Z", "+00:00"))
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="Invalid now_iso timestamp") from exc
    runs = automation_engine.run_due(user_id=auth.user_id, now=ref_dt)
    return {"executed_count": len(runs), "processed_count": len(runs), "business_actions_executed": 0, "runs": runs}


@router.get("/{rule_id}/runs")
async def get_automation_runs(
    rule_id: str,
    auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    if not nimmy_store.get_automation(auth.user_id, rule_id):
        raise HTTPException(status_code=404, detail="Automation rule not found")
    runs = nimmy_store.list_automation_runs(auth.user_id, rule_id)
    return {"automation_id": rule_id, "runs": runs, "count": len(runs)}


@router.post("/skills/preview")
async def preview_and_run_skill(
    req: SkillPreviewRequest,
    auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    try:
        manifest = parse_skill_toml(req.toml)
        return execute_skill_manifest(
            manifest, req.variables, user_id=auth.user_id, source="skill"
        )
    except (ValueError, KeyError) as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.post("/mcp/discover")
async def discover_mcp_tools(
    req: MCPDiscoverRequest,
    _auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    if req.allow_private and not settings.NIMMY_MCP_ALLOW_PRIVATE_NETWORKS:
        raise HTTPException(
            status_code=403,
            detail="Private MCP networks are disabled by server policy.",
        )
    try:
        client = MCPHttpClient(
            req.url,
            token=req.token,
            allow_private=req.allow_private and settings.NIMMY_MCP_ALLOW_PRIVATE_NETWORKS,
        )
        tools = await client.list_tools()
        return {"tools": tools, "count": len(tools)}
    except MCPDiscoveryError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except httpx.HTTPError as exc:
        # HTTP exception text can contain credential-bearing URLs. Never echo it.
        raise HTTPException(status_code=502, detail="MCP endpoint unreachable.") from exc


@router.post("/mcp/propose")
async def propose_mcp_tool(
    req: MCPProposeRequest,
    auth: AuthContext = Depends(resolve_auth_context),
) -> Dict[str, Any]:
    proposal = propose_mcp_tool_call(
        user_id=auth.user_id,
        server_name=req.server_name,
        tool_name=req.tool_name,
        arguments=req.arguments,
    )
    return proposal.model_dump()
