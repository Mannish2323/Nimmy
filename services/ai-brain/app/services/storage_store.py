"""
🟣 NIMMY AI Brain — Persistent User-Scoped SQLite Store
========================================================
Replaces volatile in-memory mocks and hardcoded sample rows with real
user-scoped SQLite persistence across memories, tasks, reminders, calendar
events, notes, recordings (with true expiry deletion), conversations,
feedback, corrections, and append-only audit logs.
"""

from __future__ import annotations

import json
import sqlite3
import threading
import uuid
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Dict, Iterator, List, Optional

from ..config import settings


def _utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


class NimmyStore:
    """Thread-safe SQLite repository strictly isolated by `user_id`."""

    def __init__(self, db_path: Optional[str] = None) -> None:
        self._db_path = db_path or settings.NIMMY_DB_PATH
        self._lock = threading.RLock()
        self._transaction_state = threading.local()
        self._memory_conn: Optional[sqlite3.Connection] = None
        self._ensure_initialized()

    @property
    def db_path(self) -> str:
        return self._db_path

    def reconfigure(self, db_path: str) -> None:
        """Point store to a fresh database path (primarily for isolated tests)."""
        with self._lock:
            if self._memory_conn is not None:
                self._memory_conn.close()
                self._memory_conn = None
            self._db_path = db_path
            self._ensure_initialized()

    @contextmanager
    def _connect(self) -> Iterator[sqlite3.Connection]:
        active = getattr(self._transaction_state, "connection", None)
        if active is not None:
            # The outer transaction owns commit/rollback and the connection.
            yield active
            return
        if self._db_path == ":memory:":
            if self._memory_conn is None:
                self._memory_conn = sqlite3.connect(":memory:", check_same_thread=False)
                self._memory_conn.row_factory = sqlite3.Row
            conn = self._memory_conn
            try:
                yield conn
                conn.commit()
            except Exception:
                conn.rollback()
                raise
            return

        path = Path(self._db_path)
        path.parent.mkdir(parents=True, exist_ok=True)
        conn = sqlite3.connect(self._db_path, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        try:
            conn.execute("PRAGMA journal_mode=WAL;")
            conn.execute("PRAGMA foreign_keys=ON;")
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise
        finally:
            conn.close()

    @contextmanager
    def transaction(self) -> Iterator[sqlite3.Connection]:
        """One SQLite action transaction, with nested dispatch savepoints."""
        with self._lock:
            active = getattr(self._transaction_state, "connection", None)
            if active is not None:
                savepoint = "nimmy_" + uuid.uuid4().hex
                active.execute(f"SAVEPOINT {savepoint}")
                try:
                    yield active
                except BaseException:
                    active.execute(f"ROLLBACK TO SAVEPOINT {savepoint}")
                    active.execute(f"RELEASE SAVEPOINT {savepoint}")
                    raise
                else:
                    active.execute(f"RELEASE SAVEPOINT {savepoint}")
                return
            with self._connect() as conn:
                conn.execute("BEGIN IMMEDIATE")
                self._transaction_state.connection = conn
                try:
                    yield conn
                except BaseException:
                    conn.rollback()
                    raise
                finally:
                    self._transaction_state.connection = None

    def _ensure_initialized(self) -> None:
        with self._lock, self._connect() as conn:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS action_proposals (
                    id TEXT PRIMARY KEY, user_id TEXT NOT NULL, tool_name TEXT NOT NULL,
                    arguments_json TEXT NOT NULL, arguments_hash TEXT NOT NULL,
                    intent TEXT NOT NULL, summary TEXT NOT NULL, source TEXT NOT NULL,
                    created_at TEXT NOT NULL, expires_at TEXT NOT NULL,
                    state TEXT NOT NULL DEFAULT 'pending', approval_token_hash TEXT,
                    approved_at TEXT, consumed_at TEXT, result_json TEXT,
                    target_version_hash TEXT
                );
                CREATE INDEX IF NOT EXISTS idx_proposals_owner ON action_proposals(user_id, state);
                CREATE TABLE IF NOT EXISTS local_action_receipts (
                    id TEXT PRIMARY KEY, user_id TEXT NOT NULL, request_id TEXT NOT NULL,
                    tool_name TEXT NOT NULL, report_json TEXT NOT NULL, report_hash TEXT NOT NULL,
                    created_at TEXT NOT NULL, UNIQUE(user_id, request_id)
                );
                CREATE TABLE IF NOT EXISTS memories (
                    id TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    request_id TEXT,
                    category TEXT NOT NULL,
                    content TEXT NOT NULL,
                    previous_value TEXT,
                    confidence REAL NOT NULL DEFAULT 0.95,
                    confidence_tier TEXT NOT NULL DEFAULT 'high',
                    source_type TEXT NOT NULL DEFAULT 'user_explicit',
                    source_name TEXT,
                    source_url TEXT,
                    user_confirmed INTEGER NOT NULL DEFAULT 1,
                    status TEXT NOT NULL DEFAULT 'active',
                    superseded_by TEXT,
                    tags_json TEXT NOT NULL DEFAULT '[]',
                    version_history_json TEXT NOT NULL DEFAULT '[]',
                    created_at TEXT NOT NULL,
                    updated_at TEXT
                );
                CREATE INDEX IF NOT EXISTS idx_memories_user ON memories(user_id, status);
                CREATE UNIQUE INDEX IF NOT EXISTS idx_memories_req ON memories(user_id, request_id)
                    WHERE request_id IS NOT NULL;

                CREATE TABLE IF NOT EXISTS tasks (
                    id TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    request_id TEXT,
                    project_id TEXT,
                    title TEXT NOT NULL,
                    description TEXT,
                    priority TEXT NOT NULL DEFAULT 'medium',
                    status TEXT NOT NULL DEFAULT 'todo',
                    due_date TEXT,
                    completed_at TEXT,
                    tags_json TEXT NOT NULL DEFAULT '[]',
                    recurrence TEXT,
                    ai_generated INTEGER NOT NULL DEFAULT 0,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_tasks_user ON tasks(user_id, status);
                CREATE UNIQUE INDEX IF NOT EXISTS idx_tasks_req ON tasks(user_id, request_id)
                    WHERE request_id IS NOT NULL;

                CREATE TABLE IF NOT EXISTS reminders (
                    id TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    request_id TEXT,
                    title TEXT NOT NULL,
                    scheduled_at TEXT NOT NULL,
                    timezone TEXT NOT NULL DEFAULT 'UTC',
                    recurrence TEXT,
                    notes TEXT,
                    status TEXT NOT NULL DEFAULT 'pending',
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_reminders_user ON reminders(user_id, scheduled_at);
                CREATE UNIQUE INDEX IF NOT EXISTS idx_reminders_req ON reminders(user_id, request_id)
                    WHERE request_id IS NOT NULL;

                CREATE TABLE IF NOT EXISTS calendar_events (
                    id TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    request_id TEXT,
                    task_id TEXT,
                    title TEXT NOT NULL,
                    description TEXT,
                    event_type TEXT NOT NULL DEFAULT 'personal',
                    start_time TEXT NOT NULL,
                    end_time TEXT,
                    is_all_day INTEGER NOT NULL DEFAULT 0,
                    location TEXT,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_events_user ON calendar_events(user_id, start_time);
                CREATE UNIQUE INDEX IF NOT EXISTS idx_events_req ON calendar_events(user_id, request_id)
                    WHERE request_id IS NOT NULL;

                CREATE TABLE IF NOT EXISTS notes (
                    id TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    request_id TEXT,
                    title TEXT NOT NULL DEFAULT '',
                    content TEXT NOT NULL,
                    tags_json TEXT NOT NULL DEFAULT '[]',
                    is_pinned INTEGER NOT NULL DEFAULT 0,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_notes_user ON notes(user_id, created_at DESC);
                CREATE UNIQUE INDEX IF NOT EXISTS idx_notes_req ON notes(user_id, request_id)
                    WHERE request_id IS NOT NULL;

                CREATE TABLE IF NOT EXISTS recordings (
                    id TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    title TEXT,
                    transcript TEXT NOT NULL,
                    summary TEXT,
                    retention_status TEXT NOT NULL DEFAULT 'temporary',
                    created_at TEXT NOT NULL,
                    expires_at TEXT
                );
                CREATE INDEX IF NOT EXISTS idx_recordings_user ON recordings(user_id, retention_status);

                CREATE TABLE IF NOT EXISTS conversation_turns (
                    id TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    session_id TEXT NOT NULL,
                    role TEXT NOT NULL,
                    content TEXT NOT NULL,
                    intent TEXT,
                    tool_proposals_json TEXT NOT NULL DEFAULT '[]',
                    metadata_json TEXT NOT NULL DEFAULT '{}',
                    created_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_turns_session ON conversation_turns(user_id, session_id, created_at);

                CREATE TABLE IF NOT EXISTS feedback_events (
                    id TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    session_id TEXT NOT NULL,
                    message_id TEXT,
                    is_positive INTEGER NOT NULL,
                    error_category TEXT,
                    feedback_text TEXT,
                    suggested_correction TEXT,
                    created_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS corrections (
                    id TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    original_data TEXT NOT NULL,
                    corrected_data TEXT NOT NULL,
                    context_entity TEXT,
                    repetition_count INTEGER NOT NULL DEFAULT 1,
                    is_candidate_preference INTEGER NOT NULL DEFAULT 0,
                    user_confirmed_rule INTEGER NOT NULL DEFAULT 0,
                    created_at TEXT NOT NULL,
                    updated_at TEXT
                );
                CREATE INDEX IF NOT EXISTS idx_corrections_user ON corrections(user_id);

                CREATE TABLE IF NOT EXISTS audit_logs (
                    id TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    request_id TEXT NOT NULL,
                    action_type TEXT NOT NULL,
                    tool_name TEXT NOT NULL,
                    source TEXT NOT NULL DEFAULT 'text',
                    status TEXT NOT NULL,
                    metadata_json TEXT NOT NULL DEFAULT '{}',
                    error_code TEXT,
                    created_at TEXT NOT NULL,
                    executed_at TEXT
                );
                CREATE INDEX IF NOT EXISTS idx_audit_user ON audit_logs(user_id, created_at DESC);

                CREATE VIRTUAL TABLE IF NOT EXISTS memories_fts USING fts5(
                    content,
                    tags_json,
                    category,
                    content='memories',
                    content_rowid='rowid',
                    tokenize='porter unicode61'
                );

                CREATE TRIGGER IF NOT EXISTS memories_fts_ai AFTER INSERT ON memories BEGIN
                    INSERT INTO memories_fts(rowid, content, tags_json, category)
                    VALUES (new.rowid, new.content, new.tags_json, new.category);
                END;

                CREATE TRIGGER IF NOT EXISTS memories_fts_ad AFTER DELETE ON memories BEGIN
                    INSERT INTO memories_fts(memories_fts, rowid, content, tags_json, category)
                    VALUES ('delete', old.rowid, old.content, old.tags_json, old.category);
                END;

                CREATE TRIGGER IF NOT EXISTS memories_fts_au AFTER UPDATE ON memories BEGIN
                    INSERT INTO memories_fts(memories_fts, rowid, content, tags_json, category)
                    VALUES ('delete', old.rowid, old.content, old.tags_json, old.category);
                    INSERT INTO memories_fts(rowid, content, tags_json, category)
                    VALUES (new.rowid, new.content, new.tags_json, new.category);
                END;

                CREATE TABLE IF NOT EXISTS traces (
                    id TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    session_id TEXT NOT NULL,
                    query TEXT NOT NULL,
                    intent TEXT NOT NULL DEFAULT 'general_conversation',
                    provider TEXT NOT NULL DEFAULT 'offline_cognitive_engine',
                    model TEXT NOT NULL DEFAULT 'deterministic',
                    complexity_tier TEXT NOT NULL DEFAULT 'simple',
                    complexity_score REAL NOT NULL DEFAULT 0.0,
                    latency_ms REAL NOT NULL DEFAULT 0.0,
                    total_tokens INTEGER NOT NULL DEFAULT 0,
                    proposal_count INTEGER NOT NULL DEFAULT 0,
                    reply_preview TEXT NOT NULL DEFAULT '',
                    outcome TEXT NOT NULL DEFAULT 'ok',
                    created_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_traces_user ON traces(user_id, created_at DESC);

                CREATE VIRTUAL TABLE IF NOT EXISTS traces_fts USING fts5(
                    query,
                    reply_preview,
                    provider,
                    intent,
                    content='traces',
                    content_rowid='rowid',
                    tokenize='unicode61'
                );

                CREATE TRIGGER IF NOT EXISTS traces_fts_ai AFTER INSERT ON traces BEGIN
                    INSERT INTO traces_fts(rowid, query, reply_preview, provider, intent)
                    VALUES (new.rowid, new.query, new.reply_preview, new.provider, new.intent);
                END;

                CREATE TRIGGER IF NOT EXISTS traces_fts_ad AFTER DELETE ON traces BEGIN
                    INSERT INTO traces_fts(traces_fts, rowid, query, reply_preview, provider, intent)
                    VALUES ('delete', old.rowid, old.query, old.reply_preview, old.provider, old.intent);
                END;

                CREATE TABLE IF NOT EXISTS automations (
                    id TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    name TEXT NOT NULL,
                    description TEXT NOT NULL DEFAULT '',
                    trigger_type TEXT NOT NULL,
                    trigger_config_json TEXT NOT NULL DEFAULT '{}',
                    action_type TEXT NOT NULL,
                    action_config_json TEXT NOT NULL DEFAULT '{}',
                    status TEXT NOT NULL DEFAULT 'active',
                    next_run_at TEXT,
                    last_run_at TEXT,
                    run_count INTEGER NOT NULL DEFAULT 0,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_automations_user ON automations(user_id, status, next_run_at);

                CREATE TABLE IF NOT EXISTS automation_runs (
                    id TEXT PRIMARY KEY,
                    automation_id TEXT NOT NULL,
                    user_id TEXT NOT NULL,
                    status TEXT NOT NULL,
                    proposals_json TEXT NOT NULL DEFAULT '[]',
                    output_json TEXT NOT NULL DEFAULT '{}',
                    error_message TEXT,
                    ran_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_automation_runs_rule ON automation_runs(user_id, automation_id, ran_at DESC);
                """
            )
            # Rebuild index once if memories already exist but FTS index is empty
            mem_count = conn.execute("SELECT COUNT(*) FROM memories").fetchone()[0]
            if mem_count > 0:
                fts_count = conn.execute("SELECT COUNT(*) FROM memories_fts").fetchone()[0]
                if fts_count == 0:
                    conn.execute("INSERT INTO memories_fts(memories_fts) VALUES('rebuild')")

        with self._lock, self._connect() as conn:
            columns = {row[1] for row in conn.execute("PRAGMA table_info(calendar_events)")}
            if "color_hex" not in columns:
                conn.execute("ALTER TABLE calendar_events ADD COLUMN color_hex TEXT")

    # ── Memories ──────────────────────────────────────────────────────────────

    def find_memory_by_request_id(self, user_id: str, request_id: str) -> Optional[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM memories WHERE user_id = ? AND request_id = ?",
                (user_id, request_id),
            ).fetchone()
            return self._memory_row_to_dict(row) if row else None

    def get_memory(self, user_id: str, memory_id: str) -> Optional[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM memories WHERE user_id = ? AND id = ?",
                (user_id, memory_id),
            ).fetchone()
            return self._memory_row_to_dict(row) if row else None

    def upsert_memory(self, record: Dict[str, Any]) -> Dict[str, Any]:
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO memories (
                    id, user_id, request_id, category, content, previous_value,
                    confidence, confidence_tier, source_type, source_name, source_url,
                    user_confirmed, status, superseded_by, tags_json, version_history_json,
                    created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    category = excluded.category,
                    content = excluded.content,
                    previous_value = excluded.previous_value,
                    confidence = excluded.confidence,
                    confidence_tier = excluded.confidence_tier,
                    source_type = excluded.source_type,
                    source_name = excluded.source_name,
                    source_url = excluded.source_url,
                    user_confirmed = excluded.user_confirmed,
                    status = excluded.status,
                    superseded_by = excluded.superseded_by,
                    tags_json = excluded.tags_json,
                    version_history_json = excluded.version_history_json,
                    updated_at = excluded.updated_at
                """,
                (
                    record["id"],
                    record["user_id"],
                    record.get("request_id"),
                    record["category"],
                    record["content"],
                    record.get("previous_value"),
                    float(record.get("confidence", 0.95)),
                    record.get("confidence_tier", "high"),
                    record.get("source_type", "user_explicit"),
                    record.get("source_name"),
                    record.get("source_url"),
                    1 if record.get("user_confirmed", True) else 0,
                    record.get("status", "active"),
                    record.get("superseded_by"),
                    json.dumps(record.get("tags", [])),
                    json.dumps(record.get("version_history", [])),
                    record["created_at"],
                    record.get("updated_at"),
                ),
            )
            return record

    def list_memories(
        self,
        user_id: str,
        *,
        limit: int = 100,
        include_superseded: bool = False,
        category: Optional[str] = None,
    ) -> List[Dict[str, Any]]:
        clauses = ["user_id = ?"]
        params: List[Any] = [user_id]
        if not include_superseded:
            clauses.append("status = 'active'")
        if category:
            clauses.append("category = ?")
            params.append(category)
        params.append(limit)
        sql = f"SELECT * FROM memories WHERE {' AND '.join(clauses)} ORDER BY created_at DESC LIMIT ?"
        with self._lock, self._connect() as conn:
            rows = conn.execute(sql, params).fetchall()
            return [self._memory_row_to_dict(r) for r in rows]

    def delete_memory(self, user_id: str, memory_id: str) -> bool:
        with self._lock, self._connect() as conn:
            cur = conn.execute(
                "DELETE FROM memories WHERE user_id = ? AND id = ?",
                (user_id, memory_id),
            )
            return cur.rowcount > 0

    def search_memories_fts(
        self,
        user_id: str,
        query: str,
        *,
        limit: int = 20,
        category: Optional[str] = None,
    ) -> List[Dict[str, Any]]:
        """Full-text BM25 search over active user-scoped memories via SQLite FTS5."""
        import re as _re

        tokens = [t for t in _re.findall(r"\w+", query.lower()) if len(t) > 1]
        if not tokens:
            return []
        fts_expr = " OR ".join(f'"{t}"*' for t in tokens[:12])
        clauses = ["m.user_id = ?", "m.status = 'active'", "memories_fts MATCH ?"]
        params: List[Any] = [user_id, fts_expr]
        if category:
            clauses.append("m.category = ?")
            params.append(category)
        params.append(limit)
        sql = (
            "SELECT m.*, bm25(memories_fts) AS fts_rank "
            "FROM memories_fts "
            "JOIN memories m ON m.rowid = memories_fts.rowid "
            f"WHERE {' AND '.join(clauses)} "
            "ORDER BY fts_rank ASC, m.confidence DESC "
            "LIMIT ?"
        )
        with self._lock, self._connect() as conn:
            try:
                rows = conn.execute(sql, params).fetchall()
            except sqlite3.OperationalError:
                return []
            return [self._memory_row_to_dict(r) for r in rows]

    def _memory_row_to_dict(self, row: sqlite3.Row) -> Dict[str, Any]:
        return {
            "id": row["id"],
            "user_id": row["user_id"],
            "request_id": row["request_id"],
            "category": row["category"],
            "content": row["content"],
            "previous_value": row["previous_value"],
            "confidence": float(row["confidence"]),
            "confidence_tier": row["confidence_tier"],
            "source_type": row["source_type"],
            "source_name": row["source_name"],
            "source_url": row["source_url"],
            "user_confirmed": bool(row["user_confirmed"]),
            "status": row["status"],
            "superseded_by": row["superseded_by"],
            "tags": json.loads(row["tags_json"] or "[]"),
            "version_history": json.loads(row["version_history_json"] or "[]"),
            "created_at": row["created_at"],
            "updated_at": row["updated_at"],
        }

    # ── Tasks ─────────────────────────────────────────────────────────────────

    def find_task_by_request_id(self, user_id: str, request_id: str) -> Optional[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM tasks WHERE user_id = ? AND request_id = ?",
                (user_id, request_id),
            ).fetchone()
            return self._task_row_to_dict(row) if row else None

    def get_task(self, user_id: str, task_id: str) -> Optional[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM tasks WHERE user_id = ? AND id = ?",
                (user_id, task_id),
            ).fetchone()
            return self._task_row_to_dict(row) if row else None

    def find_task_by_title(self, user_id: str, title_query: str) -> Optional[Dict[str, Any]]:
        q = title_query.strip().lower()
        if not q:
            return None
        tasks = self.list_tasks(user_id, limit=200)
        for task in tasks:
            if task["title"].lower() == q:
                return task
        for task in tasks:
            if q in task["title"].lower() or task["title"].lower() in q:
                return task
        return None

    def upsert_task(self, record: Dict[str, Any]) -> Dict[str, Any]:
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO tasks (
                    id, user_id, request_id, project_id, title, description,
                    priority, status, due_date, completed_at, tags_json,
                    recurrence, ai_generated, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    project_id = excluded.project_id,
                    title = excluded.title,
                    description = excluded.description,
                    priority = excluded.priority,
                    status = excluded.status,
                    due_date = excluded.due_date,
                    completed_at = excluded.completed_at,
                    tags_json = excluded.tags_json,
                    recurrence = excluded.recurrence,
                    updated_at = excluded.updated_at
                """,
                (
                    record["id"],
                    record["user_id"],
                    record.get("request_id"),
                    record.get("project_id"),
                    record["title"],
                    record.get("description"),
                    record.get("priority", "medium"),
                    record.get("status", "todo"),
                    record.get("due_date"),
                    record.get("completed_at"),
                    json.dumps(record.get("tags", [])),
                    record.get("recurrence"),
                    1 if record.get("ai_generated") else 0,
                    record["created_at"],
                    record["updated_at"],
                ),
            )
            return record

    def list_tasks(
        self,
        user_id: str,
        *,
        status: Optional[str] = None,
        limit: int = 100,
    ) -> List[Dict[str, Any]]:
        clauses = ["user_id = ?"]
        params: List[Any] = [user_id]
        if status:
            clauses.append("status = ?")
            params.append(status)
        params.append(limit)
        sql = f"SELECT * FROM tasks WHERE {' AND '.join(clauses)} ORDER BY created_at DESC LIMIT ?"
        with self._lock, self._connect() as conn:
            rows = conn.execute(sql, params).fetchall()
            return [self._task_row_to_dict(r) for r in rows]

    def delete_task(self, user_id: str, task_id: str) -> bool:
        with self._lock, self._connect() as conn:
            cur = conn.execute(
                "DELETE FROM tasks WHERE user_id = ? AND id = ?",
                (user_id, task_id),
            )
            return cur.rowcount > 0

    def _task_row_to_dict(self, row: sqlite3.Row) -> Dict[str, Any]:
        return {
            "id": row["id"],
            "user_id": row["user_id"],
            "request_id": row["request_id"],
            "project_id": row["project_id"],
            "title": row["title"],
            "description": row["description"],
            "priority": row["priority"],
            "status": row["status"],
            "due_date": row["due_date"],
            "completed_at": row["completed_at"],
            "tags": json.loads(row["tags_json"] or "[]"),
            "recurrence": row["recurrence"],
            "ai_generated": bool(row["ai_generated"]),
            "created_at": row["created_at"],
            "updated_at": row["updated_at"],
        }

    # ── Reminders ─────────────────────────────────────────────────────────────

    def find_reminder_by_request_id(self, user_id: str, request_id: str) -> Optional[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM reminders WHERE user_id = ? AND request_id = ?",
                (user_id, request_id),
            ).fetchone()
            return dict(row) if row else None

    def get_reminder(self, user_id: str, reminder_id: str) -> Optional[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM reminders WHERE user_id = ? AND id = ?",
                (user_id, reminder_id),
            ).fetchone()
            return dict(row) if row else None

    def upsert_reminder(self, record: Dict[str, Any]) -> Dict[str, Any]:
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO reminders (
                    id, user_id, request_id, title, scheduled_at, timezone,
                    recurrence, notes, status, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    title = excluded.title,
                    scheduled_at = excluded.scheduled_at,
                    timezone = excluded.timezone,
                    recurrence = excluded.recurrence,
                    notes = excluded.notes,
                    status = excluded.status,
                    updated_at = excluded.updated_at
                """,
                (
                    record["id"],
                    record["user_id"],
                    record.get("request_id"),
                    record["title"],
                    record["scheduled_at"],
                    record.get("timezone", "UTC"),
                    record.get("recurrence"),
                    record.get("notes"),
                    record.get("status", "pending"),
                    record["created_at"],
                    record["updated_at"],
                ),
            )
            return record

    def list_reminders(self, user_id: str, *, limit: int = 100) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM reminders WHERE user_id = ? ORDER BY scheduled_at ASC LIMIT ?",
                (user_id, limit),
            ).fetchall()
            return [dict(r) for r in rows]

    def delete_reminder(self, user_id: str, reminder_id: str) -> bool:
        with self._lock, self._connect() as conn:
            cur = conn.execute(
                "DELETE FROM reminders WHERE user_id = ? AND id = ?",
                (user_id, reminder_id),
            )
            return cur.rowcount > 0

    # ── Calendar Events ───────────────────────────────────────────────────────

    def find_event_by_request_id(self, user_id: str, request_id: str) -> Optional[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM calendar_events WHERE user_id = ? AND request_id = ?",
                (user_id, request_id),
            ).fetchone()
            return self._event_row_to_dict(row) if row else None

    def get_event(self, user_id: str, event_id: str) -> Optional[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM calendar_events WHERE user_id = ? AND id = ?",
                (user_id, event_id),
            ).fetchone()
            return self._event_row_to_dict(row) if row else None

    def upsert_event(self, record: Dict[str, Any]) -> Dict[str, Any]:
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO calendar_events (
                    id, user_id, request_id, task_id, title, description,
                    event_type, start_time, end_time, is_all_day, location,
                    created_at, updated_at, color_hex
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    title = excluded.title,
                    description = excluded.description,
                    event_type = excluded.event_type,
                    start_time = excluded.start_time,
                    end_time = excluded.end_time,
                    is_all_day = excluded.is_all_day,
                    location = excluded.location,
                    color_hex = excluded.color_hex,
                    updated_at = excluded.updated_at
                """,
                (
                    record["id"],
                    record["user_id"],
                    record.get("request_id"),
                    record.get("task_id"),
                    record["title"],
                    record.get("description"),
                    record.get("event_type", "personal"),
                    record["start_time"],
                    record.get("end_time"),
                    1 if record.get("is_all_day") else 0,
                    record.get("location"),
                    record["created_at"],
                    record["updated_at"],
                    record.get("color_hex"),
                ),
            )
            return record

    def list_events(self, user_id: str, *, limit: int = 100) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM calendar_events WHERE user_id = ? ORDER BY start_time ASC LIMIT ?",
                (user_id, limit),
            ).fetchall()
            return [self._event_row_to_dict(r) for r in rows]

    def delete_event(self, user_id: str, event_id: str) -> bool:
        with self._lock, self._connect() as conn:
            cur = conn.execute(
                "DELETE FROM calendar_events WHERE user_id = ? AND id = ?",
                (user_id, event_id),
            )
            return cur.rowcount > 0

    def _event_row_to_dict(self, row: sqlite3.Row) -> Dict[str, Any]:
        d = dict(row)
        d["is_all_day"] = bool(d.get("is_all_day"))
        return d

    # ── Notes ─────────────────────────────────────────────────────────────────

    def find_note_by_request_id(self, user_id: str, request_id: str) -> Optional[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM notes WHERE user_id = ? AND request_id = ?",
                (user_id, request_id),
            ).fetchone()
            return self._note_row_to_dict(row) if row else None

    def upsert_note(self, record: Dict[str, Any]) -> Dict[str, Any]:
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO notes (
                    id, user_id, request_id, title, content, tags_json, is_pinned,
                    created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    title = excluded.title,
                    content = excluded.content,
                    tags_json = excluded.tags_json,
                    is_pinned = excluded.is_pinned,
                    updated_at = excluded.updated_at
                """,
                (
                    record["id"],
                    record["user_id"],
                    record.get("request_id"),
                    record.get("title", ""),
                    record["content"],
                    json.dumps(record.get("tags", [])),
                    1 if record.get("is_pinned") else 0,
                    record["created_at"],
                    record["updated_at"],
                ),
            )
            return record

    def list_notes(self, user_id: str, *, limit: int = 100) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM notes WHERE user_id = ? ORDER BY created_at DESC LIMIT ?",
                (user_id, limit),
            ).fetchall()
            return [self._note_row_to_dict(r) for r in rows]

    def _note_row_to_dict(self, row: sqlite3.Row) -> Dict[str, Any]:
        return {
            "id": row["id"],
            "user_id": row["user_id"],
            "request_id": row["request_id"],
            "title": row["title"],
            "content": row["content"],
            "tags": json.loads(row["tags_json"] or "[]"),
            "is_pinned": bool(row["is_pinned"]),
            "created_at": row["created_at"],
            "updated_at": row["updated_at"],
        }

    # ── Recordings & 7-day retention ──────────────────────────────────────────

    def create_recording(
        self,
        *,
        user_id: str,
        transcript: str,
        summary: str,
        title: Optional[str] = None,
        retention_status: str = "temporary",
        retention_days: int = 7,
        expires_at: Optional[str] = None,
    ) -> Dict[str, Any]:
        now = datetime.now(timezone.utc)
        rec_id = f"rec-{uuid.uuid4()}"
        status = "saved" if retention_status == "saved" else "temporary"
        exp = None
        if status == "temporary":
            exp = expires_at or (now + timedelta(days=retention_days)).isoformat()
        record = {
            "id": rec_id,
            "user_id": user_id,
            "title": title or "Voice Recording",
            "transcript": transcript,
            "summary": summary,
            "retention_status": status,
            "created_at": now.isoformat(),
            "expires_at": exp,
        }
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO recordings (
                    id, user_id, title, transcript, summary, retention_status, created_at, expires_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    record["id"],
                    record["user_id"],
                    record["title"],
                    record["transcript"],
                    record["summary"],
                    record["retention_status"],
                    record["created_at"],
                    record["expires_at"],
                ),
            )
        return record

    def list_recordings(self, user_id: str, *, limit: int = 50) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM recordings WHERE user_id = ? ORDER BY created_at DESC LIMIT ?",
                (user_id, limit),
            ).fetchall()
            return [dict(r) for r in rows]

    def purge_expired_recordings(self, *, user_id: Optional[str] = None, now_iso: Optional[str] = None) -> int:
        """Actually delete expired temporary recordings from database storage."""
        cutoff = now_iso or _utc_now_iso()
        with self._lock, self._connect() as conn:
            if user_id:
                cur = conn.execute(
                    """
                    DELETE FROM recordings
                    WHERE user_id = ? AND retention_status = 'temporary'
                      AND expires_at IS NOT NULL AND expires_at <= ?
                    """,
                    (user_id, cutoff),
                )
            else:
                cur = conn.execute(
                    """
                    DELETE FROM recordings
                    WHERE retention_status = 'temporary'
                      AND expires_at IS NOT NULL AND expires_at <= ?
                    """,
                    (cutoff,),
                )
            return cur.rowcount

    # ── Conversations ─────────────────────────────────────────────────────────

    def append_turn(
        self,
        *,
        user_id: str,
        session_id: str,
        role: str,
        content: str,
        intent: Optional[str] = None,
        tool_proposals: Optional[List[Dict[str, Any]]] = None,
        metadata: Optional[Dict[str, Any]] = None,
    ) -> str:
        turn_id = f"turn-{uuid.uuid4()}"
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO conversation_turns (
                    id, user_id, session_id, role, content, intent,
                    tool_proposals_json, metadata_json, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    turn_id,
                    user_id,
                    session_id,
                    role,
                    content,
                    intent,
                    json.dumps(tool_proposals or []),
                    json.dumps(metadata or {}),
                    _utc_now_iso(),
                ),
            )
        return turn_id

    def list_turns(self, user_id: str, session_id: str, *, limit: int = 20) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                """
                SELECT * FROM (
                    SELECT * FROM conversation_turns
                    WHERE user_id = ? AND session_id = ?
                    ORDER BY created_at DESC
                    LIMIT ?
                ) sub ORDER BY created_at ASC
                """,
                (user_id, session_id, limit),
            ).fetchall()
            out = []
            for r in rows:
                d = dict(r)
                d["tool_proposals"] = json.loads(d.pop("tool_proposals_json", "[]") or "[]")
                d["metadata"] = json.loads(d.pop("metadata_json", "{}") or "{}")
                out.append(d)
            return out

    # ── Feedback & Corrections ────────────────────────────────────────────────

    def save_feedback(
        self,
        *,
        user_id: str,
        session_id: str,
        message_id: Optional[str],
        is_positive: bool,
        error_category: Optional[str],
        feedback_text: Optional[str],
        suggested_correction: Optional[str],
    ) -> str:
        fb_id = f"fb-{uuid.uuid4()}"
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO feedback_events (
                    id, user_id, session_id, message_id, is_positive,
                    error_category, feedback_text, suggested_correction, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    fb_id,
                    user_id,
                    session_id,
                    message_id,
                    1 if is_positive else 0,
                    error_category,
                    feedback_text,
                    suggested_correction,
                    _utc_now_iso(),
                ),
            )
        return fb_id

    def upsert_correction(self, record: Dict[str, Any]) -> Dict[str, Any]:
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO corrections (
                    id, user_id, original_data, corrected_data, context_entity,
                    repetition_count, is_candidate_preference, user_confirmed_rule,
                    created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    corrected_data = excluded.corrected_data,
                    context_entity = excluded.context_entity,
                    repetition_count = excluded.repetition_count,
                    is_candidate_preference = excluded.is_candidate_preference,
                    user_confirmed_rule = excluded.user_confirmed_rule,
                    updated_at = excluded.updated_at
                """,
                (
                    record["id"],
                    record["user_id"],
                    record["original_data"],
                    record["corrected_data"],
                    record.get("context_entity"),
                    int(record.get("repetition_count", 1)),
                    1 if record.get("is_candidate_preference") else 0,
                    1 if record.get("user_confirmed_rule") else 0,
                    record["created_at"],
                    record.get("updated_at"),
                ),
            )
            return record

    def list_corrections(self, user_id: str) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM corrections WHERE user_id = ? ORDER BY created_at DESC",
                (user_id,),
            ).fetchall()
            out = []
            for r in rows:
                d = dict(r)
                d["is_candidate_preference"] = bool(d["is_candidate_preference"])
                d["user_confirmed_rule"] = bool(d["user_confirmed_rule"])
                out.append(d)
            return out

    def get_correction(self, user_id: str, record_id: str) -> Optional[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM corrections WHERE user_id = ? AND id = ?",
                (user_id, record_id),
            ).fetchone()
            if not row:
                return None
            d = dict(row)
            d["is_candidate_preference"] = bool(d["is_candidate_preference"])
            d["user_confirmed_rule"] = bool(d["user_confirmed_rule"])
            return d

    # ── Audit Logs (Append-only) ──────────────────────────────────────────────

    def append_audit(
        self,
        *,
        user_id: str,
        request_id: str,
        action_type: str,
        tool_name: str,
        source: str,
        status: str,
        metadata: Optional[Dict[str, Any]] = None,
        error_code: Optional[str] = None,
        executed_at: Optional[str] = None,
    ) -> str:
        audit_id = f"aud-{uuid.uuid4()}"
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO audit_logs (
                    id, user_id, request_id, action_type, tool_name,
                    source, status, metadata_json, error_code, created_at, executed_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    audit_id,
                    user_id,
                    request_id,
                    action_type,
                    tool_name,
                    source,
                    status,
                    json.dumps(metadata or {}),
                    error_code,
                    _utc_now_iso(),
                    executed_at,
                ),
            )
        return audit_id

    def list_audit_logs(self, user_id: str, *, limit: int = 100) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM audit_logs WHERE user_id = ? ORDER BY created_at DESC LIMIT ?",
                (user_id, limit),
            ).fetchall()
            out = []
            for r in rows:
                d = dict(r)
                d["metadata"] = json.loads(d.pop("metadata_json", "{}") or "{}")
                out.append(d)
            return out

    # ── Execution Traces ──────────────────────────────────────────────────────

    def append_trace(
        self,
        *,
        user_id: str,
        session_id: str,
        query: str,
        intent: str,
        provider: str,
        model: str,
        complexity_tier: str,
        complexity_score: float,
        latency_ms: float,
        total_tokens: int = 0,
        proposal_count: int = 0,
        reply_preview: str = "",
        outcome: str = "ok",
    ) -> str:
        trace_id = f"trc-{uuid.uuid4()}"
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO traces (
                    id, user_id, session_id, query, intent, provider, model,
                    complexity_tier, complexity_score, latency_ms, total_tokens,
                    proposal_count, reply_preview, outcome, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    trace_id,
                    user_id,
                    session_id,
                    query[:1000],
                    intent,
                    provider,
                    model,
                    complexity_tier,
                    float(complexity_score),
                    round(float(latency_ms), 2),
                    int(total_tokens),
                    int(proposal_count),
                    reply_preview[:500],
                    outcome,
                    _utc_now_iso(),
                ),
            )
        return trace_id

    def list_traces(
        self,
        user_id: str,
        *,
        limit: int = 50,
        query: Optional[str] = None,
    ) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            if query and query.strip():
                import re as _re

                tokens = [t for t in _re.findall(r"\w+", query.lower()) if len(t) > 1]
                if not tokens:
                    return []
                fts_expr = " OR ".join(f'"{t}"*' for t in tokens[:10])
                try:
                    rows = conn.execute(
                        """
                        SELECT t.* FROM traces_fts
                        JOIN traces t ON t.rowid = traces_fts.rowid
                        WHERE t.user_id = ? AND traces_fts MATCH ?
                        ORDER BY t.created_at DESC
                        LIMIT ?
                        """,
                        (user_id, fts_expr, limit),
                    ).fetchall()
                    return [dict(r) for r in rows]
                except sqlite3.OperationalError:
                    return []
            rows = conn.execute(
                "SELECT * FROM traces WHERE user_id = ? ORDER BY created_at DESC LIMIT ?",
                (user_id, limit),
            ).fetchall()
            return [dict(r) for r in rows]

    def get_trace_stats(self, user_id: str) -> Dict[str, Any]:
        with self._lock, self._connect() as conn:
            row = conn.execute(
                """
                SELECT
                    COUNT(*) AS total_traces,
                    COALESCE(AVG(latency_ms), 0.0) AS avg_latency_ms,
                    COALESCE(SUM(total_tokens), 0) AS total_tokens
                FROM traces
                WHERE user_id = ?
                """,
                (user_id,),
            ).fetchone()
            by_provider_rows = conn.execute(
                """
                SELECT provider, COUNT(*) AS count, COALESCE(AVG(latency_ms), 0.0) AS avg_latency_ms
                FROM traces
                WHERE user_id = ?
                GROUP BY provider
                ORDER BY count DESC
                """,
                (user_id,),
            ).fetchall()
            return {
                "total_traces": int(row["total_traces"]),
                "avg_latency_ms": round(float(row["avg_latency_ms"]), 2),
                "total_tokens": int(row["total_tokens"]),
                "by_provider": [
                    {
                        "provider": r["provider"],
                        "count": int(r["count"]),
                        "avg_latency_ms": round(float(r["avg_latency_ms"]), 2),
                    }
                    for r in by_provider_rows
                ],
            }

    # ── Phase 10 Automations & Run Logs ───────────────────────────────────────

    def _automation_row_to_dict(self, row: sqlite3.Row) -> Dict[str, Any]:
        return {
            "id": row["id"],
            "user_id": row["user_id"],
            "name": row["name"],
            "description": row["description"],
            "trigger_type": row["trigger_type"],
            "trigger_config": json.loads(row["trigger_config_json"] or "{}"),
            "action_type": row["action_type"],
            "action_config": json.loads(row["action_config_json"] or "{}"),
            "status": row["status"],
            "next_run_at": row["next_run_at"],
            "last_run_at": row["last_run_at"],
            "run_count": int(row["run_count"]),
            "created_at": row["created_at"],
            "updated_at": row["updated_at"],
        }

    def upsert_automation(self, record: Dict[str, Any]) -> Dict[str, Any]:
        now = _utc_now_iso()
        created = record.get("created_at") or now
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO automations (
                    id, user_id, name, description, trigger_type, trigger_config_json,
                    action_type, action_config_json, status, next_run_at, last_run_at,
                    run_count, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    name = excluded.name,
                    description = excluded.description,
                    trigger_type = excluded.trigger_type,
                    trigger_config_json = excluded.trigger_config_json,
                    action_type = excluded.action_type,
                    action_config_json = excluded.action_config_json,
                    status = excluded.status,
                    next_run_at = excluded.next_run_at,
                    last_run_at = excluded.last_run_at,
                    run_count = excluded.run_count,
                    updated_at = excluded.updated_at
                """,
                (
                    record["id"],
                    record["user_id"],
                    record["name"],
                    record.get("description", ""),
                    record["trigger_type"],
                    json.dumps(record.get("trigger_config", {})),
                    record["action_type"],
                    json.dumps(record.get("action_config", {})),
                    record.get("status", "active"),
                    record.get("next_run_at"),
                    record.get("last_run_at"),
                    int(record.get("run_count", 0)),
                    created,
                    now,
                ),
            )
            row = conn.execute(
                "SELECT * FROM automations WHERE user_id = ? AND id = ?",
                (record["user_id"], record["id"]),
            ).fetchone()
            return self._automation_row_to_dict(row)

    def get_automation(self, user_id: str, rule_id: str) -> Optional[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM automations WHERE user_id = ? AND id = ?",
                (user_id, rule_id),
            ).fetchone()
            return self._automation_row_to_dict(row) if row else None

    def list_automations(self, user_id: str, *, limit: int = 100) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM automations WHERE user_id = ? ORDER BY created_at DESC LIMIT ?",
                (user_id, limit),
            ).fetchall()
            return [self._automation_row_to_dict(r) for r in rows]

    def list_due_automations(
        self, *, user_id: str, now_iso: str, limit: int = 50, read_only_only: bool = False,
    ) -> List[Dict[str, Any]]:
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("limit must be an integer between 1 and 100")
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                """
                SELECT * FROM automations
                WHERE user_id = ? AND status = 'active' AND next_run_at IS NOT NULL AND next_run_at <= ?
                  AND (? = 0 OR action_type = 'daily_briefing')
                ORDER BY next_run_at ASC, id ASC
                LIMIT ?
                """,
                (user_id, now_iso, int(read_only_only), limit),
            ).fetchall()
            return [self._automation_row_to_dict(r) for r in rows]

    def delete_automation(self, user_id: str, rule_id: str) -> bool:
        with self._lock, self._connect() as conn:
            cur = conn.execute(
                "DELETE FROM automations WHERE user_id = ? AND id = ?",
                (user_id, rule_id),
            )
            return cur.rowcount > 0

    def append_automation_run(
        self,
        *,
        automation_id: str,
        user_id: str,
        status: str,
        proposals: List[Dict[str, Any]],
        output: Dict[str, Any],
        error_message: Optional[str] = None,
        ran_at: Optional[str] = None,
    ) -> Dict[str, Any]:
        run_id = f"run-{uuid.uuid4()}"
        ts = ran_at or _utc_now_iso()
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO automation_runs (
                    id, automation_id, user_id, status, proposals_json,
                    output_json, error_message, ran_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    run_id,
                    automation_id,
                    user_id,
                    status,
                    json.dumps(proposals),
                    json.dumps(output, default=str),
                    error_message,
                    ts,
                ),
            )
        return {
            "id": run_id,
            "automation_id": automation_id,
            "user_id": user_id,
            "status": status,
            "proposals": proposals,
            "output": output,
            "error_message": error_message,
            "ran_at": ts,
        }

    def list_automation_runs(
        self, user_id: str, automation_id: str, *, limit: int = 50
    ) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                """
                SELECT * FROM automation_runs
                WHERE user_id = ? AND automation_id = ?
                ORDER BY ran_at DESC
                LIMIT ?
                """,
                (user_id, automation_id, limit),
            ).fetchall()
            out = []
            for r in rows:
                out.append(
                    {
                        "id": r["id"],
                        "automation_id": r["automation_id"],
                        "user_id": r["user_id"],
                        "status": r["status"],
                        "proposals": json.loads(r["proposals_json"] or "[]"),
                        "output": json.loads(r["output_json"] or "{}"),
                        "error_message": r["error_message"],
                        "ran_at": r["ran_at"],
                    }
                )
            return out


nimmy_store = NimmyStore()
