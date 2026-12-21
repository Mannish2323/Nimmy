"""
🟣 NIMMY Intelligence Layer — Mistake & Correction Engine
==========================================================
Persists user corrections per `user_id` ("Nimmy Galat Hai" / "No, 9 PM").
Detects conflicting values, records non-defensive acknowledgements,
promotes repeated patterns (>= 2) to candidate preferences awaiting explicit
confirmation, and resolves natural-language self-correction turns against prior
session proposals.
"""

from __future__ import annotations

import uuid
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional

from ...schemas import CorrectionRecord
from ..storage_store import NimmyStore, nimmy_store


class CorrectionEngine:
    def __init__(self, store: Optional[NimmyStore] = None) -> None:
        self._store = store if store is not None else NimmyStore(":memory:")

    def _dict_to_record(self, data: Dict[str, Any]) -> CorrectionRecord:
        return CorrectionRecord(
            id=data["id"],
            user_id=data.get("user_id"),
            original_data=data["original_data"],
            corrected_data=data["corrected_data"],
            context_entity=data.get("context_entity"),
            repetition_count=int(data.get("repetition_count", 1)),
            is_candidate_preference=bool(data.get("is_candidate_preference", False)),
            user_confirmed_rule=bool(data.get("user_confirmed_rule", False)),
            created_at=data["created_at"],
            updated_at=data.get("updated_at"),
        )

    def process_correction(
        self,
        original_data: str,
        corrected_data: str,
        context: Optional[str] = None,
        *,
        user_id: str = "local-default",
    ) -> Dict[str, Any]:
        """Record a user correction turn non-defensively and persist pattern."""
        now_iso = datetime.now(timezone.utc).isoformat()
        existing_rows = self._store.list_corrections(user_id)
        existing_dict = next(
            (c for c in existing_rows if c["original_data"].lower() == original_data.lower()),
            None,
        )

        if existing_dict:
            rep = int(existing_dict["repetition_count"]) + 1
            is_cand = bool(existing_dict["is_candidate_preference"]) or rep >= 2
            updated = {
                **existing_dict,
                "corrected_data": corrected_data,
                "context_entity": context or existing_dict.get("context_entity"),
                "repetition_count": rep,
                "is_candidate_preference": is_cand,
                "updated_at": now_iso,
            }
            self._store.upsert_correction(updated)
            record = self._dict_to_record(updated)
        else:
            rec_id = f"corr-{uuid.uuid4()}"
            created = {
                "id": rec_id,
                "user_id": user_id,
                "original_data": original_data,
                "corrected_data": corrected_data,
                "context_entity": context,
                "repetition_count": 1,
                "is_candidate_preference": False,
                "user_confirmed_rule": False,
                "created_at": now_iso,
                "updated_at": now_iso,
            }
            self._store.upsert_correction(created)
            record = self._dict_to_record(created)

        response_text = self._build_humble_acknowledgement(
            original_data, corrected_data, record.is_candidate_preference
        )

        return {
            "record": record,
            "response": response_text,
            "pattern_learned": record.is_candidate_preference,
            "repetition_count": record.repetition_count,
        }

    def _build_humble_acknowledgement(
        self, original: str, corrected: str, is_candidate: bool
    ) -> str:
        base = (
            f"I recorded your correction from '{original}' to '{corrected}'. "
            "Changing an existing task, reminder, or memory needs a separate review."
        )
        if is_candidate:
            base += (
                " You have corrected this item multiple times. "
                f"Should I use '{corrected}' as your default preference?"
            )
        return base

    def get_candidate_preferences(
        self, *, user_id: str = "local-default"
    ) -> List[CorrectionRecord]:
        rows = self._store.list_corrections(user_id)
        return [
            self._dict_to_record(c)
            for c in rows
            if c["is_candidate_preference"] and not c["user_confirmed_rule"]
        ]

    def get_confirmed_rules(
        self, *, user_id: str = "local-default"
    ) -> List[CorrectionRecord]:
        rows = self._store.list_corrections(user_id)
        return [self._dict_to_record(c) for c in rows if c["user_confirmed_rule"]]

    def confirm_candidate_preference(
        self, record_id: str, *, user_id: str = "local-default"
    ) -> Optional[CorrectionRecord]:
        row = self._store.get_correction(user_id, record_id)
        if not row:
            return None
        updated = {
            **row,
            "user_confirmed_rule": True,
            "updated_at": datetime.now(timezone.utc).isoformat(),
        }
        self._store.upsert_correction(updated)
        return self._dict_to_record(updated)

    def list_corrections(self, *, user_id: str = "local-default") -> List[CorrectionRecord]:
        return [self._dict_to_record(c) for c in self._store.list_corrections(user_id)]


correction_engine = CorrectionEngine(store=nimmy_store)
