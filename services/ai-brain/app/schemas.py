"""
🟣 NIMMY AI Brain — Data Models & Schemas
==========================================
Typed schemas for conversational reasoning, controlled tool proposals,
memory provenance, confidence tiers, feedback/corrections, productivity
records, timeline synthesis, and recording extraction.
"""

from __future__ import annotations

from datetime import datetime, timezone
from enum import Enum
from typing import Any, Dict, List, Literal, Optional
from pydantic import BaseModel, ConfigDict, Field


def _utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


# -------------------------------------------------------------
# 🛠️ CONTROLLED TOOL & CHAT SCHEMAS
# -------------------------------------------------------------

class RiskLevel(str, Enum):
    READ_ONLY = "read_only"
    PERSISTENT = "persistent"
    EXTERNAL = "external"
    DESTRUCTIVE = "destructive"
    FINANCIAL = "financial"


class ToolCall(BaseModel):
    """Legacy tool call representation kept for client compatibility."""
    name: str
    arguments: Dict[str, Any]


class ToolProposal(BaseModel):
    """Schema-validated, application-owned tool proposal awaiting confirmation."""
    request_id: str
    tool_name: str
    intent: str
    arguments: Dict[str, Any] = Field(default_factory=dict)
    risk_level: RiskLevel = RiskLevel.PERSISTENT
    requires_confirmation: bool = True
    summary: str = ""
    clarification_needed: Optional[str] = None
    arguments_hash: Optional[str] = None
    expires_at: Optional[str] = None
    execution_supported: bool = True


class ToolExecuteRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    request_id: str = Field(min_length=1, max_length=128)
    tool_name: str = Field(min_length=1, max_length=80)
    arguments: Dict[str, Any] = Field(default_factory=dict)
    confirmed: bool = False
    source: str = "text"
    original_text: Optional[str] = None
    approval_token: Optional[str] = Field(default=None, max_length=256)


class ToolProposalRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    tool_name: str = Field(min_length=1, max_length=80)
    arguments: Dict[str, Any] = Field(default_factory=dict)
    source: str = Field(default="manual", min_length=1, max_length=32)


class ToolApprovalRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    arguments_hash: str = Field(pattern=r"^[0-9a-f]{64}$")


class ToolApprovalResponse(BaseModel):
    request_id: str
    approval_token: str
    expires_at: str


class LocalToolReceiptRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    request_id: str = Field(min_length=1, max_length=128)
    tool_name: str = Field(min_length=1, max_length=80)
    source: str = Field(default="text", min_length=1, max_length=32)
    outcome: Literal["local_success"]
    local_record_id: Optional[str] = Field(default=None, max_length=128)
    was_duplicate: bool = False
    warning: Optional[str] = Field(default=None, max_length=2000)


class LocalToolReceiptResponse(BaseModel):
    recorded: bool
    receipt_id: str
    was_duplicate: bool


class ToolExecuteResponse(BaseModel):
    success: bool
    message: str
    tool_name: str
    request_id: str
    record_id: Optional[str] = None
    was_duplicate: bool = False
    audit_id: Optional[str] = None
    warning: Optional[str] = None
    data: Optional[Dict[str, Any]] = None


class ChatMessage(BaseModel):
    role: str = Field(..., description="'user', 'assistant', 'system', or 'tool'")
    content: str
    timestamp: Optional[str] = None


class ChatRequest(BaseModel):
    messages: List[ChatMessage]
    session_id: Optional[str] = "default-session"
    user_id: Optional[str] = None  # Ignored by server auth; kept for schema compatibility
    stream: bool = False
    timezone: Optional[str] = "Asia/Kolkata"
    source: Optional[str] = "text"
    context: Optional[Dict[str, Any]] = None


class ChatResponse(BaseModel):
    reply: str
    role: str = "assistant"
    intent: str = "general_conversation"
    tool_calls: List[ToolCall] = Field(default_factory=list)
    tool_proposals: List[ToolProposal] = Field(default_factory=list)
    knowledge_route: Optional[str] = None
    retrieved_memories: List[Dict[str, Any]] = Field(default_factory=list)
    requires_confirmation: bool = False
    clarification: Optional[str] = None
    metadata: Dict[str, Any] = Field(default_factory=dict)
    session_id: str
    timestamp: str = Field(default_factory=_utc_now_iso)


# -------------------------------------------------------------
# 🧠 MEMORY & PROVENANCE SCHEMAS
# -------------------------------------------------------------

class MemoryCategory(str, Enum):
    PROFILE = "profile"
    PREFERENCE = "preference"
    GOAL = "goal"
    PROJECT = "project"
    KNOWLEDGE = "knowledge"
    EVENT = "event"
    IDEA = "idea"
    CORRECTION = "correction"


class ConfidenceTier(str, Enum):
    VERY_HIGH = "very_high"   # 1.00 Explicit user command
    HIGH = "high"             # 0.95 User confirmed candidate
    MEDIUM = "medium"         # 0.80 Repeated consistent pattern
    IMPORTED = "imported"     # 0.75 Synced integration/calendar
    INFERENCE = "inference"   # 0.30 AI deduction (NEVER a fact)
    UNVERIFIED = "unverified" # 0.10 Speculative assumption


class ProvenanceSource(str, Enum):
    USER_EXPLICIT = "user_explicit"
    USER_CONFIRMED = "user_confirmed"
    USER_CORRECTION = "user_correction"
    USER_NOTE = "user_note"
    USER_RECORDING = "user_recording"
    CALENDAR = "calendar"
    TASK_DATABASE = "task_database"
    CONNECTED_SERVICE = "connected_service"
    EXTERNAL_KNOWLEDGE = "external_knowledge"


class MemoryStatus(str, Enum):
    ACTIVE = "active"
    SUPERSEDED = "superseded"
    CONTRADICTED = "contradicted"
    ARCHIVED = "archived"


class MemoryItem(BaseModel):
    id: str
    user_id: Optional[str] = None
    request_id: Optional[str] = None
    category: MemoryCategory = MemoryCategory.PREFERENCE
    content: str
    previous_value: Optional[str] = None
    confidence: float = 0.95
    confidence_tier: ConfidenceTier = ConfidenceTier.HIGH
    source_type: ProvenanceSource = ProvenanceSource.USER_EXPLICIT
    source_name: Optional[str] = None
    source_url: Optional[str] = None
    user_confirmed: bool = True
    status: MemoryStatus = MemoryStatus.ACTIVE
    tags: List[str] = Field(default_factory=list)
    version_history: List[Dict[str, Any]] = Field(default_factory=list)
    created_at: str = Field(default_factory=_utc_now_iso)
    updated_at: Optional[str] = None


class MemoryCreate(BaseModel):
    category: MemoryCategory = MemoryCategory.PREFERENCE
    content: str
    source_type: ProvenanceSource = ProvenanceSource.USER_EXPLICIT
    source_name: Optional[str] = None
    source_url: Optional[str] = None
    confidence: Optional[float] = None
    user_confirmed: bool = True
    tags: List[str] = Field(default_factory=list)
    request_id: Optional[str] = None


class MemoryUpdate(BaseModel):
    content: Optional[str] = None
    category: Optional[MemoryCategory] = None
    tags: Optional[List[str]] = None
    user_confirmed: Optional[bool] = None
    status: Optional[MemoryStatus] = None


class MemorySearchQuery(BaseModel):
    query: str
    limit: int = 5
    category: Optional[MemoryCategory] = None


# -------------------------------------------------------------
# ✅ TASKS, REMINDERS, CALENDAR, NOTES & AUDIT SCHEMAS
# -------------------------------------------------------------

class TaskItem(BaseModel):
    id: str
    user_id: str
    request_id: Optional[str] = None
    project_id: Optional[str] = None
    title: str
    description: Optional[str] = None
    priority: str = "medium"
    status: str = "todo"
    due_date: Optional[str] = None
    completed_at: Optional[str] = None
    tags: List[str] = Field(default_factory=list)
    recurrence: Optional[str] = None
    ai_generated: bool = False
    created_at: str = Field(default_factory=_utc_now_iso)
    updated_at: str = Field(default_factory=_utc_now_iso)


class TaskCreate(BaseModel):
    title: str
    description: Optional[str] = None
    priority: str = "medium"
    due_date: Optional[str] = None
    project_id: Optional[str] = None
    tags: List[str] = Field(default_factory=list)
    recurrence: Optional[str] = None
    request_id: Optional[str] = None


class TaskUpdate(BaseModel):
    title: Optional[str] = None
    description: Optional[str] = None
    priority: Optional[str] = None
    status: Optional[str] = None
    due_date: Optional[str] = None
    tags: Optional[List[str]] = None


class ReminderItem(BaseModel):
    id: str
    user_id: str
    request_id: Optional[str] = None
    title: str
    scheduled_at: str
    timezone: str = "UTC"
    recurrence: Optional[str] = None
    notes: Optional[str] = None
    status: str = "pending"
    created_at: str = Field(default_factory=_utc_now_iso)
    updated_at: str = Field(default_factory=_utc_now_iso)


class CalendarEventItem(BaseModel):
    id: str
    user_id: str
    request_id: Optional[str] = None
    task_id: Optional[str] = None
    title: str
    description: Optional[str] = None
    event_type: str = "personal"
    start_time: str
    end_time: Optional[str] = None
    is_all_day: bool = False
    location: Optional[str] = None
    color_hex: Optional[str] = None
    created_at: str = Field(default_factory=_utc_now_iso)
    updated_at: str = Field(default_factory=_utc_now_iso)


class NoteItem(BaseModel):
    id: str
    user_id: str
    request_id: Optional[str] = None
    title: str = ""
    content: str
    tags: List[str] = Field(default_factory=list)
    is_pinned: bool = False
    created_at: str = Field(default_factory=_utc_now_iso)
    updated_at: str = Field(default_factory=_utc_now_iso)


class AuditLogItem(BaseModel):
    id: str
    user_id: str
    request_id: str
    action_type: str
    tool_name: str
    source: str
    status: str
    metadata: Dict[str, Any] = Field(default_factory=dict)
    error_code: Optional[str] = None
    created_at: str
    executed_at: Optional[str] = None


# -------------------------------------------------------------
# 🚨 CORRECTION & FEEDBACK SCHEMAS ("NIMMY GALAT HAI")
# -------------------------------------------------------------

class FeedbackSubmission(BaseModel):
    session_id: str
    message_id: Optional[str] = None
    is_positive: bool
    error_category: Optional[str] = Field(
        None,
        description="'wrong_information', 'wrong_action', 'wrong_interpretation', 'wrong_memory', 'other'"
    )
    feedback_text: Optional[str] = None
    suggested_correction: Optional[str] = None


class CorrectionTurnRequest(BaseModel):
    original_data: str
    corrected_data: str
    context: Optional[str] = None
    session_id: Optional[str] = "default-session"


class CorrectionRecord(BaseModel):
    id: str
    user_id: Optional[str] = None
    original_data: str
    corrected_data: str
    context_entity: Optional[str] = None
    repetition_count: int = 1
    is_candidate_preference: bool = False
    user_confirmed_rule: bool = False
    created_at: str = Field(default_factory=_utc_now_iso)
    updated_at: Optional[str] = None


# -------------------------------------------------------------
# 📅 "WHAT HAPPENED?" TIMELINE SCHEMAS
# -------------------------------------------------------------

class TimelineQueryRequest(BaseModel):
    target_date: Optional[str] = "today"
    user_id: Optional[str] = None


class TimelineEvent(BaseModel):
    time: str
    source: str  # 'task', 'calendar', 'reminder', 'note', 'memory', 'recording', 'audit'
    title: str
    detail: Optional[str] = None
    status: Optional[str] = "completed"


class WhatHappenedResponse(BaseModel):
    date: str
    summary: str
    events: List[TimelineEvent]
    total_events: int


# -------------------------------------------------------------
# 🎙️ RECORDING TO MEMORY & RETENTION PIPELINE SCHEMAS
# -------------------------------------------------------------

class RecordingExtractRequest(BaseModel):
    transcript: str
    session_id: Optional[str] = None
    title: Optional[str] = None
    retention_status: str = "temporary"  # 'temporary' (7-day expiry) or 'saved'


class ExtractedCandidate(BaseModel):
    category: str  # 'fact', 'decision', 'task', 'date', 'idea', 'follow_up'
    content: str
    confidence: float
    suggested_action: str
    requires_user_confirmation: bool = True


class RecordingExtractResponse(BaseModel):
    recording_id: Optional[str] = None
    retention_status: str = "temporary"
    expires_at: Optional[str] = None
    summary: str
    candidates: List[ExtractedCandidate]
    processed_at: str = Field(default_factory=_utc_now_iso)


# -------------------------------------------------------------
# 📝 SUMMARIZE & TASK PARSE SCHEMAS
# -------------------------------------------------------------

class SummarizeRequest(BaseModel):
    text: str
    max_length: int = 250
    style: str = "bullet_points"


class SummarizeResponse(BaseModel):
    summary: str
    key_points: List[str]
    word_count: int
    processed_at: str = Field(default_factory=_utc_now_iso)


class TaskParseRequest(BaseModel):
    text: str


class TaskParseResponse(BaseModel):
    title: str
    priority: str = "medium"
    due_date: Optional[str] = None
    estimated_minutes: Optional[int] = 30
    tags: List[str] = Field(default_factory=list)
    suggested_action: str


# -------------------------------------------------------------
# 🎙️ VOICE TRANSPORT SCHEMAS
# -------------------------------------------------------------

class VoiceTokenResponse(BaseModel):
    url: str
    token: str
    room: str
    identity: str
    agent_name: str
    expires_at: str


class VoiceStatusResponse(BaseModel):
    configured: bool
    agent_name: str
    local_identity_allowed: bool
    token_ttl_seconds: int
