"""
🟣 NIMMY Intelligence Layer — Recording to Memory & Retention Pipeline
=======================================================================
Extracts structured candidates (facts, decisions, tasks, dates, follow-ups,
ideas) from audio transcripts and manages 7-day temporary recording retention.
CRITICAL RULE: Candidate memories/tasks NEVER become permanent without
explicit user confirmation.
"""

from __future__ import annotations

import re
from typing import List, Optional

from ...schemas import ExtractedCandidate, RecordingExtractResponse
from ..storage_store import NimmyStore, nimmy_store


class RecordingProcessor:
    def __init__(self, store: Optional[NimmyStore] = None) -> None:
        self._store = store or nimmy_store

    def extract_candidates(
        self,
        transcript: str,
        *,
        user_id: Optional[str] = None,
        title: Optional[str] = None,
        retention_status: str = "temporary",
        persist_recording: bool = False,
    ) -> RecordingExtractResponse:
        candidates: List[ExtractedCandidate] = []
        segments = [s.strip() for s in re.split(r"[.!?\n]+", transcript) if len(s.strip()) >= 5]

        for line_str in segments:
            lower = line_str.lower()

            if any(k in lower for k in ["decided", "approve", "agreed", "finalized", "faisla", "tay hua"]):
                candidates.append(
                    ExtractedCandidate(
                        category="decision",
                        content=line_str,
                        confidence=0.88,
                        suggested_action="Save decision to Memory (requires confirmation)",
                        requires_user_confirmation=True,
                    )
                )
            elif any(k in lower for k in ["follow up", "follow-up", "check back", "ping", "call back", "baad mein"]):
                candidates.append(
                    ExtractedCandidate(
                        category="follow_up",
                        content=line_str,
                        confidence=0.84,
                        suggested_action="Create follow-up reminder (requires confirmation)",
                        requires_user_confirmation=True,
                    )
                )
            elif any(k in lower for k in ["need to", "have to", "karna hai", "deadline", "bhejna", "submit", "todo", "task", "must"]):
                candidates.append(
                    ExtractedCandidate(
                        category="task",
                        content=line_str,
                        confidence=0.85,
                        suggested_action="Create task candidate (requires confirmation)",
                        requires_user_confirmation=True,
                    )
                )
            elif any(k in lower for k in ["tomorrow", "monday", "tuesday", "wednesday", "thursday", "friday", "am", "pm", "baje", "kal"]):
                candidates.append(
                    ExtractedCandidate(
                        category="date",
                        content=line_str,
                        confidence=0.80,
                        suggested_action="Schedule calendar event or reminder (requires confirmation)",
                        requires_user_confirmation=True,
                    )
                )
            elif any(k in lower for k in ["idea", "concept", "what if", "maybe we can", "soch"]):
                candidates.append(
                    ExtractedCandidate(
                        category="idea",
                        content=line_str,
                        confidence=0.80,
                        suggested_action="Save to Idea Memory (requires confirmation)",
                        requires_user_confirmation=True,
                    )
                )
            elif any(k in lower for k in ["is called", "uses", "we are building", "version", "prefer"]):
                candidates.append(
                    ExtractedCandidate(
                        category="fact",
                        content=line_str,
                        confidence=0.82,
                        suggested_action="Save to Knowledge Memory (requires confirmation)",
                        requires_user_confirmation=True,
                    )
                )

        if not candidates and transcript.strip():
            snippet = transcript.strip()
            candidates.append(
                ExtractedCandidate(
                    category="summary",
                    content=snippet[:160] + ("..." if len(snippet) > 160 else ""),
                    confidence=0.75,
                    suggested_action="Review transcript summary",
                    requires_user_confirmation=True,
                )
            )

        summary = (
            f"Extracted {len(candidates)} actionable candidate(s) from transcript. "
            "None saved to permanent tasks or memory pending your approval."
        )

        recording_id: Optional[str] = None
        expires_at: Optional[str] = None
        final_retention = "saved" if retention_status == "saved" else "temporary"
        if persist_recording and user_id:
            rec = self._store.create_recording(
                user_id=user_id,
                transcript=transcript.strip(),
                summary=summary,
                title=title,
                retention_status=final_retention,
            )
            recording_id = rec["id"]
            expires_at = rec.get("expires_at")

        return RecordingExtractResponse(
            recording_id=recording_id,
            retention_status=final_retention,
            expires_at=expires_at,
            summary=summary,
            candidates=candidates,
        )


recording_processor = RecordingProcessor()
