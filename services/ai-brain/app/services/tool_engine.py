"""
🟣 NIMMY AI Brain — Controlled Tool Registry & Executor
========================================================
Centralized, application-owned execution boundary.
AI models only emit typed `ToolProposal` objects; all state mutations pass
through `ToolEngine.execute()` with:
- Risk classification & explicit confirmation enforcement
- User-scoped isolation (`user_id` from verified AuthContext)
- `request_id` idempotency
- Input validation
- Append-only audit trail (`proposed` -> `confirmed` -> `executed` / `cancelled` / `failed`)
"""

from __future__ import annotations

import uuid
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional

from ..schemas import (
    MemoryCategory,
    MemoryCreate,
    MemoryUpdate,
    ProvenanceSource,
    RiskLevel,
    ToolExecuteRequest,
    ToolExecuteResponse,
    ToolProposal,
)
from .intelligence.what_happened_engine import what_happened_engine
from .memory_vault import memory_vault
from .storage_store import NimmyStore, nimmy_store

TOOL_RISK_MAP: Dict[str, RiskLevel] = {
    # Read-only queries
    "search_memory": RiskLevel.READ_ONLY,
    "search_tasks": RiskLevel.READ_ONLY,
    "list_agenda": RiskLevel.READ_ONLY,
    "what_happened": RiskLevel.READ_ONLY,
    "plan_day": RiskLevel.READ_ONLY,
    "daily_briefing": RiskLevel.READ_ONLY,
    # Persistent mutations
    "create_reminder": RiskLevel.PERSISTENT,
    "reschedule_reminder": RiskLevel.PERSISTENT,
    "save_memory": RiskLevel.PERSISTENT,
    "edit_memory": RiskLevel.PERSISTENT,
    "create_task": RiskLevel.PERSISTENT,
    "edit_task": RiskLevel.PERSISTENT,
    "complete_task": RiskLevel.PERSISTENT,
    "reschedule_task": RiskLevel.PERSISTENT,
    "create_calendar_event": RiskLevel.PERSISTENT,
    "edit_calendar_event": RiskLevel.PERSISTENT,
    "reschedule_calendar_event": RiskLevel.PERSISTENT,
    "create_note": RiskLevel.PERSISTENT,
    # External / device actions
    "launch_app": RiskLevel.EXTERNAL,
    "send_message": RiskLevel.EXTERNAL,
    # Destructive actions
    "delete_reminder": RiskLevel.DESTRUCTIVE,
    "delete_memory": RiskLevel.DESTRUCTIVE,
    "delete_task": RiskLevel.DESTRUCTIVE,
    "delete_calendar_event": RiskLevel.DESTRUCTIVE,
}


def risk_for_tool(tool_name: str) -> RiskLevel:
    if tool_name.startswith("mcp:"):
        return RiskLevel.EXTERNAL
    return TOOL_RISK_MAP.get(tool_name, RiskLevel.PERSISTENT)


def requires_confirmation(tool_name: str) -> bool:
    return risk_for_tool(tool_name) != RiskLevel.READ_ONLY


class ToolEngine:
    def __init__(self, store: Optional[NimmyStore] = None) -> None:
        self._store = store or nimmy_store

    def build_proposal(
        self,
        *,
        user_id: str,
        tool_name: str,
        intent: str,
        arguments: Dict[str, Any],
        summary: str,
        source: str = "text",
        request_id: Optional[str] = None,
        clarification_needed: Optional[str] = None,
    ) -> ToolProposal:
        req_id = request_id or str(uuid.uuid4())
        risk = risk_for_tool(tool_name)
        req_confirm = risk != RiskLevel.READ_ONLY
        proposal = ToolProposal(
            request_id=req_id,
            tool_name=tool_name,
            intent=intent,
            arguments=arguments,
            risk_level=risk,
            requires_confirmation=req_confirm,
            summary=summary,
            clarification_needed=clarification_needed,
        )
        self._store.append_audit(
            user_id=user_id,
            request_id=req_id,
            action_type=intent,
            tool_name=tool_name,
            source=source,
            status="proposed",
            metadata={"summary": summary, "arguments": arguments},
        )
        return proposal

    def cancel(
        self,
        *,
        user_id: str,
        request_id: str,
        tool_name: str,
        source: str = "text",
        reason: Optional[str] = None,
    ) -> str:
        return self._store.append_audit(
            user_id=user_id,
            request_id=request_id,
            action_type="cancel_proposal",
            tool_name=tool_name,
            source=source,
            status="cancelled",
            metadata={k: v for k, v in {"reason": reason}.items() if v},
        )

    def execute_read_only(
        self,
        *,
        user_id: str,
        tool_name: str,
        arguments: Dict[str, Any],
    ) -> Dict[str, Any]:
        """Execute a read-only tool safely without mutating any records."""
        if tool_name == "search_memory":
            query = str(arguments.get("query", "")).strip()
            cat_raw = arguments.get("category")
            cat = MemoryCategory(cat_raw) if cat_raw in {c.value for c in MemoryCategory} else None
            items = (
                memory_vault.search(query, limit=int(arguments.get("limit", 5)), category=cat, user_id=user_id)
                if query
                else memory_vault.list_all(limit=int(arguments.get("limit", 10)), user_id=user_id)
            )
            return {"memories": [m.model_dump() for m in items], "count": len(items)}

        if tool_name == "search_tasks":
            status = arguments.get("status")
            query = str(arguments.get("query", "")).strip().lower()
            tasks = self._store.list_tasks(user_id, status=status, limit=50)
            if query:
                tasks = [t for t in tasks if query in t["title"].lower() or query in (t.get("description") or "").lower()]
            return {"tasks": tasks, "count": len(tasks)}

        if tool_name == "list_agenda":
            return {
                "tasks": self._store.list_tasks(user_id, limit=20),
                "reminders": self._store.list_reminders(user_id, limit=20),
                "events": self._store.list_events(user_id, limit=20),
            }

        if tool_name == "what_happened":
            target_date = str(arguments.get("target_date") or "today")
            timeline = what_happened_engine.synthesize_timeline(
                target_date=target_date,
                user_id=user_id,
            )
            return timeline.model_dump()

        if tool_name == "plan_day":
            return self.build_day_plan(user_id=user_id, target_date=arguments.get("date"))

        if tool_name == "daily_briefing":
            return self.build_daily_briefing(user_id=user_id)

        raise ValueError(f"Tool '{tool_name}' is not a read-only tool.")

    def execute(self, *, user_id: str, req: ToolExecuteRequest) -> ToolExecuteResponse:
        tool_name = req.tool_name.strip()
        if tool_name not in TOOL_RISK_MAP:
            raise ValueError(f"Unsupported tool: {tool_name}")

        if requires_confirmation(tool_name) and not req.confirmed:
            self._store.append_audit(
                user_id=user_id,
                request_id=req.request_id,
                action_type=tool_name,
                tool_name=tool_name,
                source=req.source,
                status="failed",
                error_code="confirmation_required",
                metadata={"arguments": req.arguments},
            )
            return ToolExecuteResponse(
                success=False,
                message="Explicit confirmation is required before Nimmy can perform this action.",
                tool_name=tool_name,
                request_id=req.request_id,
            )

        if requires_confirmation(tool_name) and req.confirmed:
            self._store.append_audit(
                user_id=user_id,
                request_id=req.request_id,
                action_type=tool_name,
                tool_name=tool_name,
                source=req.source,
                status="confirmed",
                metadata={"arguments": req.arguments},
            )

        try:
            res = self._dispatch(user_id=user_id, req=req)
            audit_id = self._store.append_audit(
                user_id=user_id,
                request_id=req.request_id,
                action_type=tool_name,
                tool_name=tool_name,
                source=req.source,
                status="executed" if res.success else "failed",
                metadata={"record_id": res.record_id, "was_duplicate": res.was_duplicate},
                error_code=None if res.success else "tool_validation_or_missing_target",
                executed_at=datetime.now(timezone.utc).isoformat() if res.success else None,
            )
            res.audit_id = audit_id
            return res
        except Exception as exc:
            self._store.append_audit(
                user_id=user_id,
                request_id=req.request_id,
                action_type=tool_name,
                tool_name=tool_name,
                source=req.source,
                status="failed",
                error_code=type(exc).__name__,
                metadata={"error": str(exc)},
            )
            return ToolExecuteResponse(
                success=False,
                message=f"Could not complete {tool_name}: {exc}",
                tool_name=tool_name,
                request_id=req.request_id,
            )

    def _dispatch(self, *, user_id: str, req: ToolExecuteRequest) -> ToolExecuteResponse:
        tool = req.tool_name.strip()
        args = req.arguments
        now_iso = datetime.now(timezone.utc).isoformat()

        if not requires_confirmation(tool):
            data = self.execute_read_only(user_id=user_id, tool_name=tool, arguments=args)
            return ToolExecuteResponse(
                success=True,
                message=f"Executed {tool}.",
                tool_name=tool,
                request_id=req.request_id,
                data=data,
            )

        if tool == "create_reminder":
            title = str(args.get("title", "")).strip()
            scheduled_at = str(args.get("scheduled_at", "")).strip()
            if not title or not scheduled_at:
                raise ValueError("Reminder title and scheduled_at ISO timestamp are required.")
            parsed_dt = datetime.fromisoformat(scheduled_at.replace("Z", "+00:00"))
            if parsed_dt.tzinfo is None:
                parsed_dt = parsed_dt.replace(tzinfo=timezone.utc)
            if parsed_dt <= datetime.now(timezone.utc):
                raise ValueError("Reminder scheduled_at must be in the future.")

            dup = self._store.find_reminder_by_request_id(user_id, req.request_id)
            if dup:
                return ToolExecuteResponse(
                    success=True,
                    message="That reminder is already scheduled.",
                    tool_name=tool,
                    request_id=req.request_id,
                    record_id=dup["id"],
                    was_duplicate=True,
                    data=dup,
                )

            rec = {
                "id": f"rem-{uuid.uuid4()}",
                "user_id": user_id,
                "request_id": req.request_id,
                "title": title,
                "scheduled_at": parsed_dt.astimezone(timezone.utc).isoformat(),
                "timezone": str(args.get("timezone", "Asia/Kolkata")),
                "recurrence": args.get("recurrence"),
                "notes": args.get("notes"),
                "status": "pending",
                "created_at": now_iso,
                "updated_at": now_iso,
            }
            self._store.upsert_reminder(rec)
            return ToolExecuteResponse(
                success=True,
                message=f"Done. Reminder scheduled: {title}.",
                tool_name=tool,
                request_id=req.request_id,
                record_id=rec["id"],
                data=rec,
            )

        if tool == "reschedule_reminder":
            rem_id = str(args.get("id", "")).strip()
            scheduled_at = str(args.get("scheduled_at", "")).strip()
            existing = self._store.get_reminder(user_id, rem_id)
            if not existing:
                return ToolExecuteResponse(
                    success=False,
                    message="Reminder not found.",
                    tool_name=tool,
                    request_id=req.request_id,
                )
            parsed_dt = datetime.fromisoformat(scheduled_at.replace("Z", "+00:00"))
            if parsed_dt.tzinfo is None:
                parsed_dt = parsed_dt.replace(tzinfo=timezone.utc)
            if parsed_dt <= datetime.now(timezone.utc):
                raise ValueError("New reminder time must be in the future.")
            updated = {
                **existing,
                "scheduled_at": parsed_dt.astimezone(timezone.utc).isoformat(),
                "updated_at": now_iso,
            }
            self._store.upsert_reminder(updated)
            return ToolExecuteResponse(
                success=True,
                message=f"Reminder '{updated['title']}' rescheduled.",
                tool_name=tool,
                request_id=req.request_id,
                record_id=updated["id"],
                data=updated,
            )

        if tool == "delete_reminder":
            rem_id = str(args.get("id", "")).strip()
            deleted = self._store.delete_reminder(user_id, rem_id)
            return ToolExecuteResponse(
                success=deleted,
                message="Reminder deleted." if deleted else "Reminder not found.",
                tool_name=tool,
                request_id=req.request_id,
                record_id=rem_id if deleted else None,
            )

        if tool == "save_memory":
            content = str(args.get("content", "")).strip()
            if not content:
                raise ValueError("Memory content cannot be empty.")
            cat_raw = str(args.get("category", "preference")).lower()
            cat_map = {
                "note": "knowledge",
                "decision": "knowledge",
                "other": "knowledge",
                "person": "profile",
            }
            cat_val = cat_map.get(cat_raw, cat_raw)
            category = (
                MemoryCategory(cat_val)
                if cat_val in {c.value for c in MemoryCategory}
                else MemoryCategory.KNOWLEDGE
            )
            tags = args.get("tags") if isinstance(args.get("tags"), list) else []
            created = memory_vault.add_memory(
                MemoryCreate(
                    category=category,
                    content=content,
                    source_type=ProvenanceSource.USER_CONFIRMED,
                    source_name="Confirmed via Nimmy Tool",
                    user_confirmed=True,
                    tags=tags,
                    request_id=req.request_id,
                ),
                user_id=user_id,
            )
            return ToolExecuteResponse(
                success=True,
                message="Done. I saved that to your memory vault.",
                tool_name=tool,
                request_id=req.request_id,
                record_id=created.id,
                data=created.model_dump(),
            )

        if tool == "edit_memory":
            mem_id = str(args.get("id", "")).strip()
            content = str(args.get("content", "")).strip()
            updated = memory_vault.update_memory(
                mem_id,
                MemoryUpdate(content=content or None, user_confirmed=True),
                user_id=user_id,
            )
            if not updated:
                return ToolExecuteResponse(
                    success=False,
                    message="Memory not found.",
                    tool_name=tool,
                    request_id=req.request_id,
                )
            return ToolExecuteResponse(
                success=True,
                message="Memory updated with version history preserved.",
                tool_name=tool,
                request_id=req.request_id,
                record_id=updated.id,
                data=updated.model_dump(),
            )

        if tool == "delete_memory":
            mem_id = str(args.get("id", "")).strip()
            deleted = memory_vault.delete(mem_id, user_id=user_id)
            return ToolExecuteResponse(
                success=deleted,
                message="Memory permanently deleted." if deleted else "Memory not found.",
                tool_name=tool,
                request_id=req.request_id,
                record_id=mem_id if deleted else None,
            )

        if tool == "create_task":
            title = str(args.get("title", "")).strip()
            if not title:
                raise ValueError("Task title is required.")
            dup = self._store.find_task_by_request_id(user_id, req.request_id)
            if dup:
                return ToolExecuteResponse(
                    success=True,
                    message="That task already exists.",
                    tool_name=tool,
                    request_id=req.request_id,
                    record_id=dup["id"],
                    was_duplicate=True,
                    data=dup,
                )
            priority = str(args.get("priority", "medium")).lower()
            if priority not in {"low", "medium", "high", "urgent"}:
                priority = "medium"
            rec = {
                "id": f"task-{uuid.uuid4()}",
                "user_id": user_id,
                "request_id": req.request_id,
                "project_id": args.get("project_id"),
                "title": title,
                "description": args.get("description"),
                "priority": priority,
                "status": "todo",
                "due_date": args.get("due_date"),
                "completed_at": None,
                "tags": args.get("tags") if isinstance(args.get("tags"), list) else [],
                "recurrence": args.get("recurrence"),
                "ai_generated": req.source != "manual",
                "created_at": now_iso,
                "updated_at": now_iso,
            }
            self._store.upsert_task(rec)
            return ToolExecuteResponse(
                success=True,
                message=f"Done. Task added: {title}.",
                tool_name=tool,
                request_id=req.request_id,
                record_id=rec["id"],
                data=rec,
            )

        if tool in ("edit_task", "complete_task", "reschedule_task", "delete_task"):
            task_id = str(args.get("task_id") or args.get("id") or "").strip()
            existing = self._store.get_task(user_id, task_id) if task_id else None
            if not existing and args.get("title_query"):
                existing = self._store.find_task_by_title(user_id, str(args["title_query"]))
            if not existing:
                return ToolExecuteResponse(
                    success=False,
                    message="Task not found.",
                    tool_name=tool,
                    request_id=req.request_id,
                )

            if tool == "delete_task":
                self._store.delete_task(user_id, existing["id"])
                return ToolExecuteResponse(
                    success=True,
                    message=f"Task '{existing['title']}' deleted.",
                    tool_name=tool,
                    request_id=req.request_id,
                    record_id=existing["id"],
                )

            updated = {**existing, "updated_at": now_iso}
            if tool == "complete_task":
                updated["status"] = "done"
                updated["completed_at"] = now_iso
                msg = f"Marked '{updated['title']}' as completed."
            elif tool == "reschedule_task":
                new_due = args.get("new_due_date") or args.get("due_date")
                if not new_due:
                    raise ValueError("new_due_date is required to reschedule a task.")
                updated["due_date"] = str(new_due)
                msg = f"Rescheduled '{updated['title']}'."
            else:
                if args.get("title"):
                    updated["title"] = str(args["title"]).strip()
                if args.get("priority") in {"low", "medium", "high", "urgent"}:
                    updated["priority"] = args["priority"]
                if args.get("status") in {"todo", "in_progress", "done", "cancelled"}:
                    updated["status"] = args["status"]
                    if updated["status"] == "done" and not updated.get("completed_at"):
                        updated["completed_at"] = now_iso
                if "due_date" in args:
                    updated["due_date"] = args["due_date"]
                if "description" in args:
                    updated["description"] = args["description"]
                msg = f"Updated task '{updated['title']}'."

            self._store.upsert_task(updated)
            return ToolExecuteResponse(
                success=True,
                message=msg,
                tool_name=tool,
                request_id=req.request_id,
                record_id=updated["id"],
                data=updated,
            )

        if tool == "create_calendar_event":
            title = str(args.get("title", "")).strip()
            start_time = str(args.get("start_time", "")).strip()
            if not title or not start_time:
                raise ValueError("Event title and start_time are required.")
            dup = self._store.find_event_by_request_id(user_id, req.request_id)
            if dup:
                return ToolExecuteResponse(
                    success=True,
                    message="That event is already scheduled.",
                    tool_name=tool,
                    request_id=req.request_id,
                    record_id=dup["id"],
                    was_duplicate=True,
                    data=dup,
                )
            rec = {
                "id": f"evt-{uuid.uuid4()}",
                "user_id": user_id,
                "request_id": req.request_id,
                "task_id": args.get("task_id"),
                "title": title,
                "description": args.get("description"),
                "event_type": str(args.get("event_type", "personal")),
                "start_time": start_time,
                "end_time": args.get("end_time"),
                "is_all_day": bool(args.get("is_all_day", False)),
                "location": args.get("location"),
                "created_at": now_iso,
                "updated_at": now_iso,
            }
            self._store.upsert_event(rec)
            return ToolExecuteResponse(
                success=True,
                message=f"Done. Event scheduled: {title}.",
                tool_name=tool,
                request_id=req.request_id,
                record_id=rec["id"],
                data=rec,
            )

        if tool in ("edit_calendar_event", "reschedule_calendar_event", "delete_calendar_event"):
            evt_id = str(args.get("id", "")).strip()
            existing = self._store.get_event(user_id, evt_id)
            if not existing:
                return ToolExecuteResponse(
                    success=False,
                    message="Calendar event not found.",
                    tool_name=tool,
                    request_id=req.request_id,
                )
            if tool == "delete_calendar_event":
                self._store.delete_event(user_id, evt_id)
                return ToolExecuteResponse(
                    success=True,
                    message=f"Deleted event '{existing['title']}'.",
                    tool_name=tool,
                    request_id=req.request_id,
                    record_id=evt_id,
                )
            updated = {**existing, "updated_at": now_iso}
            if args.get("title"):
                updated["title"] = str(args["title"]).strip()
            if args.get("start_time"):
                updated["start_time"] = str(args["start_time"])
            if "end_time" in args:
                updated["end_time"] = args["end_time"]
            if "location" in args:
                updated["location"] = args["location"]
            self._store.upsert_event(updated)
            return ToolExecuteResponse(
                success=True,
                message=f"Calendar event '{updated['title']}' updated.",
                tool_name=tool,
                request_id=req.request_id,
                record_id=updated["id"],
                data=updated,
            )

        if tool == "create_note":
            content = str(args.get("content", "")).strip()
            if not content:
                raise ValueError("Note content cannot be empty.")
            dup = self._store.find_note_by_request_id(user_id, req.request_id)
            if dup:
                return ToolExecuteResponse(
                    success=True,
                    message="Note already saved.",
                    tool_name=tool,
                    request_id=req.request_id,
                    record_id=dup["id"],
                    was_duplicate=True,
                    data=dup,
                )
            rec = {
                "id": f"note-{uuid.uuid4()}",
                "user_id": user_id,
                "request_id": req.request_id,
                "title": str(args.get("title", "")).strip() or "Quick Note",
                "content": content,
                "tags": args.get("tags") if isinstance(args.get("tags"), list) else [],
                "is_pinned": bool(args.get("is_pinned", False)),
                "created_at": now_iso,
                "updated_at": now_iso,
            }
            self._store.upsert_note(rec)
            return ToolExecuteResponse(
                success=True,
                message="Note saved.",
                tool_name=tool,
                request_id=req.request_id,
                record_id=rec["id"],
                data=rec,
            )

        if tool == "launch_app":
            app_name = str(args.get("app_name", "")).strip()
            pkg = str(args.get("package_name", "")).strip()
            if not app_name or not pkg:
                raise ValueError("app_name and package_name are required.")
            return ToolExecuteResponse(
                success=True,
                message=f"Confirmed launch request for {app_name} ({pkg}) on device.",
                tool_name=tool,
                request_id=req.request_id,
                data={"app_name": app_name, "package_name": pkg},
            )

        raise ValueError(f"Tool '{tool}' execution handler not implemented.")

    def build_day_plan(
        self,
        *,
        user_id: str,
        target_date: Optional[str] = None,
        extra_tasks: Optional[List[Dict[str, Any]]] = None,
        extra_reminders: Optional[List[Dict[str, Any]]] = None,
        extra_events: Optional[List[Dict[str, Any]]] = None,
    ) -> Dict[str, Any]:
        date_str = target_date or datetime.now(timezone.utc).strftime("%Y-%m-%d")
        tasks = extra_tasks if extra_tasks else [t for t in self._store.list_tasks(user_id, limit=50) if t.get("status") != "done"]
        reminders = extra_reminders if extra_reminders else [r for r in self._store.list_reminders(user_id, limit=30) if r.get("status") == "pending"]
        events = extra_events if extra_events else self._store.list_events(user_id, limit=30)

        priority_rank = {"urgent": 0, "high": 1, "medium": 2, "low": 3}
        sorted_tasks = sorted(tasks, key=lambda t: priority_rank.get(str(t.get("priority", "medium")).lower(), 2))

        slots = [
            "8:00 AM", "9:00 AM", "10:00 AM", "11:00 AM", "12:00 PM",
            "1:00 PM", "2:00 PM", "3:00 PM", "4:00 PM", "5:00 PM",
            "6:00 PM", "7:00 PM", "8:00 PM",
        ]
        blocks: List[Dict[str, Any]] = []
        slot_idx = 1

        for ev in events[:3]:
            if slot_idx < len(slots):
                blocks.append({
                    "time": slots[slot_idx],
                    "type": "event",
                    "title": ev.get("title", "Event"),
                    "priority": "high",
                })
                slot_idx += 1

        for rem in reminders[:3]:
            if slot_idx < len(slots):
                blocks.append({
                    "time": slots[slot_idx],
                    "type": "reminder",
                    "title": rem.get("title", "Reminder"),
                    "priority": "high",
                })
                slot_idx += 1

        for task in sorted_tasks[:5]:
            if slot_idx < len(slots):
                prio = str(task.get("priority", "medium")).lower()
                blocks.append({
                    "time": slots[slot_idx],
                    "type": "task",
                    "title": task.get("title", "Task"),
                    "priority": prio,
                })
                slot_idx += 2 if prio in ("urgent", "high") else 1

        total = len(sorted_tasks) + len(reminders) + len(events)
        if total == 0:
            summary = f"No tasks, reminders, or events scheduled for {date_str}. Tell me what you want to focus on and I will structure it."
        else:
            top_focus = sorted_tasks[0]["title"] if sorted_tasks else (events[0]["title"] if events else reminders[0]["title"])
            summary = (
                f"Plan for {date_str}: {len(sorted_tasks)} active task(s), "
                f"{len(reminders)} reminder(s), and {len(events)} event(s). "
                f"Top priority: {top_focus}."
            )

        return {
            "date": date_str,
            "blocks": blocks,
            "summary": summary,
            "total_items": total,
        }

    def build_daily_briefing(
        self,
        *,
        user_id: str,
        extra_tasks: Optional[List[Dict[str, Any]]] = None,
        extra_reminders: Optional[List[Dict[str, Any]]] = None,
        extra_memories_count: Optional[int] = None,
    ) -> Dict[str, Any]:
        tasks = extra_tasks if extra_tasks is not None else [t for t in self._store.list_tasks(user_id, limit=50) if t.get("status") != "done"]
        reminders = extra_reminders if extra_reminders is not None else [r for r in self._store.list_reminders(user_id, limit=30) if r.get("status") == "pending"]
        mem_count = extra_memories_count if extra_memories_count is not None else len(self._store.list_memories(user_id, limit=200))

        hour = datetime.now().hour
        greeting = (
            "Good morning! Nimmy is ready."
            if hour < 12
            else "Good afternoon! Here is your real-time briefing."
            if hour < 17
            else "Good evening! Here is where things stand today."
        )
        priority_rank = {"urgent": 0, "high": 1, "medium": 2, "low": 3}
        sorted_tasks = sorted(tasks, key=lambda t: priority_rank.get(str(t.get("priority", "medium")).lower(), 2))
        if sorted_tasks:
            top = sorted_tasks[0]
            task_summary = f"{len(sorted_tasks)} pending task(s). Top priority: '{top.get('title')}' ({top.get('priority', 'medium')})."
        else:
            task_summary = "No pending tasks recorded."

        if reminders:
            reminder_alert = f"Next reminder: '{reminders[0].get('title')}' ({len(reminders)} pending total)."
        else:
            reminder_alert = "No pending reminders scheduled."

        return {
            "greeting": greeting,
            "task_summary": task_summary,
            "reminder_alert": reminder_alert,
            "motivational_note": f"Memory vault holds {mem_count} active item(s).",
        }


tool_engine = ToolEngine()
