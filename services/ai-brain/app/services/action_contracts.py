"""Server-owned action schemas. Model/client fields never grant authority."""
from __future__ import annotations
import hashlib
import json
from datetime import datetime, timezone
from typing import Annotated, Any, Dict, Literal, Optional, Type
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError
from pydantic import BaseModel, ConfigDict, Field, StringConstraints, model_validator

Identifier = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=128)]
Title = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=500)]
Content = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=20000)]
ShortText = Annotated[str, StringConstraints(max_length=2000)]
Priority = Literal["low", "medium", "high", "urgent"]

class ActionArguments(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True, strict=True)

    @model_validator(mode="after")
    def normalize_dates(self):
        for name in ("scheduled_at", "due_date", "new_due_date", "completed_at", "start_time", "end_time"):
            value = getattr(self, name, None)
            if value is not None:
                try:
                    parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
                except (ValueError, TypeError) as exc:
                    raise ValueError(f"{name} must be an ISO-8601 timestamp") from exc
                if parsed.tzinfo is None or parsed.utcoffset() is None:
                    raise ValueError(f"{name} must include an explicit UTC offset")
                setattr(self, name, parsed.astimezone(timezone.utc).isoformat())
        zone = getattr(self, "timezone", None)
        if zone is not None:
            try:
                ZoneInfo(zone)
            except (ZoneInfoNotFoundError, ValueError) as exc:
                raise ValueError("timezone must be a known IANA timezone") from exc
        start, end = getattr(self, "start_time", None), getattr(self, "end_time", None)
        if start and end and datetime.fromisoformat(end) <= datetime.fromisoformat(start):
            raise ValueError("end_time must follow start_time")
        return self

class CreateReminder(ActionArguments):
    title: Title
    scheduled_at: str
    timezone: str = Field(default="UTC", max_length=64)
    recurrence: Optional[ShortText] = None
    notes: Optional[ShortText] = None

class RecordId(ActionArguments):
    id: Identifier

class RescheduleReminder(RecordId):
    scheduled_at: str
    reason: Optional[ShortText] = None

class SaveMemory(ActionArguments):
    content: Content
    category: Literal["profile", "preference", "goal", "project", "knowledge", "event", "idea", "correction", "person", "decision", "reminderContext", "note", "other"] = "knowledge"
    importance: Literal["low", "normal", "high"] = "normal"
    source_reference: Optional[ShortText] = None

class EditMemory(RecordId):
    content: Content

class CreateTask(ActionArguments):
    title: Title
    priority: Priority = "medium"
    due_date: Optional[str] = None
    timezone: str = Field(default="UTC", max_length=64)
    project_id: Optional[Identifier] = None
    description: Optional[ShortText] = None
    recurrence: Optional[ShortText] = None
    tags: list[Annotated[str, StringConstraints(max_length=160)]] = Field(default_factory=list, max_length=50)

class TaskSelector(ActionArguments):
    task_id: Optional[Identifier] = None
    id: Optional[Identifier] = None
    title_query: Optional[Title] = None

    @model_validator(mode="after")
    def require_selector(self):
        if not (self.task_id or self.id or self.title_query):
            raise ValueError("An exact task ID or a nonempty title_query is required")
        if self.task_id and self.id and self.task_id != self.id:
            raise ValueError("Conflicting task IDs")
        return self

class EditTask(TaskSelector):
    title: Optional[Title] = None
    priority: Optional[Priority] = None
    due_date: Optional[str] = None
    description: Optional[ShortText] = None
    project_id: Optional[Identifier] = None
    tags: Optional[list[Annotated[str, StringConstraints(max_length=160)]]] = Field(default=None, max_length=50)

    @model_validator(mode="after")
    def require_change(self):
        if not any(getattr(self, name) is not None for name in ("title", "priority", "due_date", "description", "project_id", "tags")):
            raise ValueError("At least one task change is required")
        return self

class CompleteTask(TaskSelector):
    completed_at: Optional[str] = None

class RescheduleTask(TaskSelector):
    new_due_date: str
    reason: Optional[ShortText] = None

class CreateCalendarEvent(ActionArguments):
    title: Title
    start_time: str
    end_time: Optional[str] = None
    is_all_day: bool = False
    event_type: Literal["meeting", "reminder", "deadline", "personal"] = "personal"
    description: Optional[ShortText] = None
    location: Optional[ShortText] = None
    color_hex: Optional[Annotated[str, StringConstraints(pattern=r"^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$")]] = None
    task_id: Optional[Identifier] = None

class EditCalendarEvent(RecordId):
    title: Optional[Title] = None
    start_time: Optional[str] = None
    end_time: Optional[str] = None
    is_all_day: Optional[bool] = None
    event_type: Optional[Literal["meeting", "reminder", "deadline", "personal"]] = None
    description: Optional[ShortText] = None
    location: Optional[ShortText] = None
    color_hex: Optional[Annotated[str, StringConstraints(pattern=r"^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$")]] = None

    @model_validator(mode="after")
    def require_change(self):
        if not any(getattr(self, name) is not None for name in self.model_fields_set.difference({"id"})):
            raise ValueError("At least one calendar change is required")
        return self

class RescheduleCalendarEvent(RecordId):
    start_time: str
    end_time: Optional[str] = None
    reason: Optional[ShortText] = None

class CreateNote(ActionArguments):
    content: Content
    title: str = Field(default="", max_length=500)

class LaunchApp(ActionArguments):
    app_name: Title
    package_name: Annotated[str, StringConstraints(pattern=r"^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$", max_length=255)]

MOBILE_ACTION_MODELS: Dict[str, Type[ActionArguments]] = {
    "create_reminder": CreateReminder, "reschedule_reminder": RescheduleReminder,
    "delete_reminder": RecordId, "save_memory": SaveMemory,
    "create_task": CreateTask, "edit_task": EditTask, "complete_task": CompleteTask,
    "delete_task": TaskSelector, "reschedule_task": RescheduleTask,
    "create_calendar_event": CreateCalendarEvent, "edit_calendar_event": EditCalendarEvent,
    "delete_calendar_event": RecordId, "reschedule_calendar_event": RescheduleCalendarEvent,
    "create_note": CreateNote, "launch_app": LaunchApp,
}
BACKEND_ACTION_MODELS = {**MOBILE_ACTION_MODELS, "edit_memory": EditMemory, "delete_memory": RecordId}
MODEL_READ_TOOLS = frozenset({"search_memory", "search_tasks", "what_happened", "plan_day"})

def canonical_arguments(tool_name: str, arguments: Dict[str, Any]) -> Dict[str, Any]:
    model = BACKEND_ACTION_MODELS.get(tool_name)
    if model is None:
        raise ValueError("Unsupported action tool")
    if len(json.dumps(arguments, ensure_ascii=False, allow_nan=False).encode()) > 32768:
        raise ValueError("Action arguments exceed 32 KiB")
    validated = model.model_validate(arguments)
    return validated.model_dump(mode="json", exclude_none=True)

def canonical_json(value: Any) -> str:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False, allow_nan=False)

def arguments_digest(arguments: Dict[str, Any]) -> str:
    return hashlib.sha256(canonical_json(arguments).encode()).hexdigest()
