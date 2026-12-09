"""
🟣 NIMMY AI Brain — Tasks Intelligence & CRUD Router
=====================================================
"""

import re
import uuid
from datetime import datetime, timezone
from typing import List, Optional

from fastapi import APIRouter, Depends, HTTPException, Query

from ..schemas import TaskCreate, TaskItem, TaskParseRequest, TaskParseResponse, TaskUpdate
from ..services.auth_guard import AuthContext, resolve_auth_context
from ..services.nlp_datetime import parse_schedule_expression
from ..services.storage_store import nimmy_store

router = APIRouter()


@router.get("", response_model=List[TaskItem])
async def list_tasks(
    status: Optional[str] = Query(None),
    limit: int = Query(100, ge=1, le=200),
    auth: AuthContext = Depends(resolve_auth_context),
) -> List[TaskItem]:
    rows = nimmy_store.list_tasks(auth.user_id, status=status, limit=limit)
    return [TaskItem(**r) for r in rows]


@router.post("", response_model=TaskItem)
async def create_task(
    payload: TaskCreate,
    auth: AuthContext = Depends(resolve_auth_context),
) -> TaskItem:
    title = payload.title.strip()
    if not title:
        raise HTTPException(status_code=400, detail="Task title cannot be empty")

    if payload.request_id:
        existing = nimmy_store.find_task_by_request_id(auth.user_id, payload.request_id)
        if existing:
            return TaskItem(**existing)

    now_iso = datetime.now(timezone.utc).isoformat()
    priority = payload.priority.lower() if payload.priority.lower() in {"low", "medium", "high", "urgent"} else "medium"
    rec = {
        "id": f"task-{uuid.uuid4()}",
        "user_id": auth.user_id,
        "request_id": payload.request_id,
        "project_id": payload.project_id,
        "title": title,
        "description": payload.description,
        "priority": priority,
        "status": "todo",
        "due_date": payload.due_date,
        "completed_at": None,
        "tags": payload.tags,
        "recurrence": payload.recurrence,
        "ai_generated": False,
        "created_at": now_iso,
        "updated_at": now_iso,
    }
    nimmy_store.upsert_task(rec)
    nimmy_store.append_audit(
        user_id=auth.user_id,
        request_id=payload.request_id or rec["id"],
        action_type="create_task",
        tool_name="create_task",
        source="manual",
        status="executed",
        metadata={"record_id": rec["id"], "title": title},
        executed_at=now_iso,
    )
    return TaskItem(**rec)


@router.patch("/{task_id}", response_model=TaskItem)
async def update_task(
    task_id: str,
    patch: TaskUpdate,
    auth: AuthContext = Depends(resolve_auth_context),
) -> TaskItem:
    existing = nimmy_store.get_task(auth.user_id, task_id)
    if not existing:
        raise HTTPException(status_code=404, detail="Task not found")

    now_iso = datetime.now(timezone.utc).isoformat()
    updated = {**existing, "updated_at": now_iso}
    if patch.title is not None and patch.title.strip():
        updated["title"] = patch.title.strip()
    if patch.description is not None:
        updated["description"] = patch.description
    if patch.priority is not None and patch.priority in {"low", "medium", "high", "urgent"}:
        updated["priority"] = patch.priority
    if patch.status is not None and patch.status in {"todo", "in_progress", "done", "cancelled"}:
        updated["status"] = patch.status
        updated["completed_at"] = now_iso if patch.status == "done" else None
    if patch.due_date is not None:
        updated["due_date"] = patch.due_date
    if patch.tags is not None:
        updated["tags"] = patch.tags

    nimmy_store.upsert_task(updated)
    return TaskItem(**updated)


@router.delete("/{task_id}")
async def delete_task(
    task_id: str,
    auth: AuthContext = Depends(resolve_auth_context),
):
    deleted = nimmy_store.delete_task(auth.user_id, task_id)
    if not deleted:
        raise HTTPException(status_code=404, detail="Task not found")
    return {"status": "success", "deleted_id": task_id}


@router.post("/parse", response_model=TaskParseResponse)
async def parse_task_intent(
    request: TaskParseRequest,
    auth: AuthContext = Depends(resolve_auth_context),
) -> TaskParseResponse:
    """Parses unstructured text/voice into a structured task preview."""
    text = request.text.strip()
    if not text:
        raise HTTPException(status_code=400, detail="Text cannot be empty")

    lower = text.lower()
    priority = "medium"
    if any(k in lower for k in ["urgent", "asap", "critical", "immediately", "blocker", "jaldi"]):
        priority = "urgent"
    elif any(k in lower for k in ["high", "important", "crucial", "zaroori"]):
        priority = "high"
    elif any(k in lower for k in ["low", "whenever", "someday", "minor"]):
        priority = "low"

    cleaned = re.sub(
        r"^(please\s+)?(create\s+a?\s*task|add\s+a?\s*task|remind\s+me\s+to|todo|task\s+banao)\s*:?\s*",
        "",
        text,
        flags=re.IGNORECASE,
    ).strip()
    sched = parse_schedule_expression(cleaned or text)
    title = sched.cleaned_title or cleaned or text

    tags = []
    if any(k in lower for k in ["code", "rust", "go", "python", "flutter", "bug", "api"]):
        tags.append("engineering")
    if any(k in lower for k in ["design", "ui", "ux", "css", "color"]):
        tags.append("design")
    if any(k in lower for k in ["meeting", "call", "sync"]):
        tags.append("meeting")

    return TaskParseResponse(
        title=title,
        priority=priority,
        due_date=sched.scheduled_at_utc,
        estimated_minutes=30 if priority == "medium" else 60,
        tags=tags,
        suggested_action=f"Create {priority.upper()} task (requires user confirmation)",
    )
