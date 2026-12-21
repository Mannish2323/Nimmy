"""
🟣 NIMMY Intelligence Layer — "What Happened?" Engine
======================================================
Multi-source retrospective timeline synthesizer.
Queries real persisted user tasks, calendar events, reminders, notes,
memories, recordings, and audit logs for the requested date.
Never invents fake engineering/sample events when user data is empty.
"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional

from ...schemas import TimelineEvent, WhatHappenedResponse
from ..storage_store import NimmyStore, nimmy_store


def _resolve_target_date(target_date: str) -> str:
    norm = (target_date or "today").strip().lower()
    now = datetime.now(timezone.utc)
    if norm in ("yesterday", "kal", "beeta hua kal"):
        return (now - timedelta(days=1)).strftime("%Y-%m-%d")
    if norm in ("today", "aaj", ""):
        return now.strftime("%Y-%m-%d")
    # Accept ISO date prefix YYYY-MM-DD
    if len(norm) >= 10 and norm[4] == "-" and norm[7] == "-":
        return norm[:10]
    return now.strftime("%Y-%m-%d")


def _extract_display_time(iso_or_time: Optional[str]) -> str:
    if not iso_or_time:
        return "00:00 UTC"
    s = iso_or_time.strip()
    if "T" in s:
        try:
            dt = datetime.fromisoformat(s.replace("Z", "+00:00"))
            return dt.strftime("%I:%M %p")
        except ValueError:
            pass
    return s


def _matches_date(iso_str: Optional[str], display_date: str) -> bool:
    if not iso_str:
        return False
    return iso_str.strip().startswith(display_date)


def _sort_timestamp(value: Optional[str], display_date: str) -> datetime:
    """Preserve real instants; parse legacy clock-only cache values separately."""
    unknown = datetime.max.replace(tzinfo=timezone.utc)
    if not value:
        return unknown
    raw = value.strip()
    try:
        parsed = datetime.fromisoformat(raw.replace("Z", "+00:00"))
    except ValueError:
        parsed = None
        for clock_format in ("%I:%M %p", "%I %p", "%H:%M:%S", "%H:%M"):
            try:
                clock = datetime.strptime(raw.removesuffix(" UTC"), clock_format)
                parsed = datetime.fromisoformat(display_date).replace(
                    hour=clock.hour, minute=clock.minute, second=clock.second
                )
                break
            except ValueError:
                continue
        if parsed is None:
            return unknown
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=timezone.utc)
    return parsed.astimezone(timezone.utc)


class WhatHappenedEngine:
    def __init__(self, store: Optional[NimmyStore] = None) -> None:
        self._store = store or nimmy_store

    def synthesize_timeline(
        self,
        target_date: str = "today",
        *,
        user_id: str = "local-default",
        user_tasks: Optional[List[Dict[str, Any]]] = None,
        user_events: Optional[List[Dict[str, Any]]] = None,
        user_notes: Optional[List[Dict[str, Any]]] = None,
        user_memories: Optional[List[Dict[str, Any]]] = None,
        user_reminders: Optional[List[Dict[str, Any]]] = None,
    ) -> WhatHappenedResponse:
        display_date = _resolve_target_date(target_date)
        events: List[TimelineEvent] = []
        timestamps: Dict[int, datetime] = {}

        def append_event(event: TimelineEvent, timestamp: Optional[str]) -> None:
            timestamps[id(event)] = _sort_timestamp(timestamp, display_date)
            events.append(event)

        # If caller explicitly supplied collections (e.g. unit test / mobile offline cache),
        # synthesize from those; otherwise read real persisted user records from DB.
        if user_events is not None:
            for ev in user_events:
                append_event(
                    TimelineEvent(
                        time=_extract_display_time(ev.get("time") or ev.get("start_time")),
                        source="calendar",
                        title=ev.get("title", "Scheduled Event"),
                        detail=ev.get("detail") or ev.get("description"),
                        status=ev.get("status", "confirmed"),
                    ),
                    ev.get("time") or ev.get("start_time"),
                )
        else:
            for ev in self._store.list_events(user_id, limit=100):
                if _matches_date(ev.get("start_time"), display_date) or _matches_date(ev.get("created_at"), display_date):
                    append_event(
                        TimelineEvent(
                            time=_extract_display_time(ev.get("start_time")),
                            source="calendar",
                            title=ev["title"],
                            detail=ev.get("location") or ev.get("description") or ev.get("event_type"),
                            status="scheduled",
                        ),
                        ev.get("start_time"),
                    )

        if user_tasks is not None:
            for t in user_tasks:
                append_event(
                    TimelineEvent(
                        time=_extract_display_time(t.get("time") or t.get("completed_at") or t.get("updated_at")),
                        source="task",
                        title=t.get("title", "Task"),
                        detail=f"Priority: {t.get('priority', 'medium')}",
                        status=t.get("status", "todo"),
                    ),
                    t.get("time") or t.get("completed_at") or t.get("updated_at"),
                )
        else:
            for t in self._store.list_tasks(user_id, limit=100):
                if (
                    _matches_date(t.get("completed_at"), display_date)
                    or _matches_date(t.get("due_date"), display_date)
                    or _matches_date(t.get("created_at"), display_date)
                ):
                    append_event(
                        TimelineEvent(
                            time=_extract_display_time(
                                t.get("completed_at") or t.get("due_date") or t.get("created_at")
                            ),
                            source="task",
                            title=t["title"],
                            detail=f"Priority: {t.get('priority', 'medium')}",
                            status=t.get("status", "todo"),
                        ),
                        t.get("completed_at") or t.get("due_date") or t.get("created_at"),
                    )

        if user_reminders is not None:
            for r in user_reminders:
                append_event(
                    TimelineEvent(
                        time=_extract_display_time(r.get("scheduled_at") or r.get("time")),
                        source="reminder",
                        title=r.get("title", "Reminder"),
                        detail=r.get("notes"),
                        status=r.get("status", "pending"),
                    ),
                    r.get("scheduled_at") or r.get("time"),
                )
        elif user_tasks is None and user_events is None:
            for r in self._store.list_reminders(user_id, limit=100):
                if _matches_date(r.get("scheduled_at"), display_date) or _matches_date(r.get("created_at"), display_date):
                    append_event(
                        TimelineEvent(
                            time=_extract_display_time(r.get("scheduled_at")),
                            source="reminder",
                            title=r["title"],
                            detail=r.get("notes"),
                            status=r.get("status", "pending"),
                        ),
                        r.get("scheduled_at"),
                    )

        if user_notes is not None:
            for n in user_notes:
                append_event(
                    TimelineEvent(
                        time=_extract_display_time(n.get("time") or n.get("created_at")),
                        source="note",
                        title=f"Note: {n.get('title') or 'Quick note'}",
                        detail=n.get("preview") or n.get("content"),
                        status="saved",
                    ),
                    n.get("time") or n.get("created_at"),
                )
        elif user_tasks is None and user_events is None:
            for n in self._store.list_notes(user_id, limit=100):
                if _matches_date(n.get("created_at"), display_date):
                    append_event(
                        TimelineEvent(
                            time=_extract_display_time(n.get("created_at")),
                            source="note",
                            title=f"Note: {n.get('title') or 'Quick note'}",
                            detail=(n.get("content") or "")[:120],
                            status="saved",
                        ),
                        n.get("created_at"),
                    )

        if user_memories is not None:
            for m in user_memories:
                append_event(
                    TimelineEvent(
                        time=_extract_display_time(m.get("time") or m.get("created_at")),
                        source="memory",
                        title=f"Memory ({m.get('category', 'note')})",
                        detail=m.get("content", ""),
                        status="active",
                    ),
                    m.get("time") or m.get("created_at"),
                )
        elif user_tasks is None and user_events is None:
            for m in self._store.list_memories(user_id, limit=100):
                if _matches_date(m.get("created_at"), display_date):
                    append_event(
                        TimelineEvent(
                            time=_extract_display_time(m.get("created_at")),
                            source="memory",
                            title=f"Memory ({m.get('category', 'note')})",
                            detail=m.get("content", ""),
                            status=m.get("status", "active"),
                        ),
                        m.get("created_at"),
                    )

        if user_tasks is None and user_events is None:
            for rec in self._store.list_recordings(user_id, limit=50):
                if _matches_date(rec.get("created_at"), display_date):
                    append_event(
                        TimelineEvent(
                            time=_extract_display_time(rec.get("created_at")),
                            source="recording",
                            title=rec.get("title") or "Voice Recording",
                            detail=rec.get("summary") or rec.get("transcript", "")[:120],
                            status=rec.get("retention_status", "temporary"),
                        ),
                        rec.get("created_at"),
                    )

        events.sort(key=lambda event: timestamps[id(event)])

        if not events:
            summary = (
                f"No recorded tasks, reminders, calendar events, notes, or memories were found for {display_date}."
            )
        else:
            counts: Dict[str, int] = {}
            for ev in events:
                counts[ev.source] = counts.get(ev.source, 0) + 1
            parts = [f"{count} {src}{'s' if count != 1 else ''}" for src, count in counts.items()]
            summary = f"On {display_date}, Nimmy recorded {len(events)} items ({', '.join(parts)})."

        return WhatHappenedResponse(
            date=display_date,
            summary=summary,
            events=events,
            total_events=len(events),
        )


what_happened_engine = WhatHappenedEngine()
