"""Phase 10 Automation Scheduler aligned with migration 012_automations.sql."""

from __future__ import annotations

import re
import sqlite3
import uuid
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional
from zoneinfo import ZoneInfo

from ..storage_store import NimmyStore, nimmy_store
from ..tool_engine import ToolEngine
from .skills_loader import execute_skill_manifest, parse_skill_toml

_DAILY_CRON_RE = re.compile(r"^(\d{1,2})\s+(\d{1,2})\s+\*\s+\*\s+\*$")
_TIME_HM_RE = re.compile(r"^([01]?\d|2[0-3]):([0-5]\d)$")


def compute_next_run(
    trigger_type: str,
    trigger_config: Dict[str, Any],
    *,
    now: Optional[datetime] = None,
) -> Optional[str]:
    """Compute the next UTC ISO-8601 execution timestamp for a supported trigger."""
    ref = now or datetime.now(timezone.utc)
    if ref.tzinfo is None:
        ref = ref.replace(tzinfo=timezone.utc)

    if trigger_type == "interval":
        seconds = int(trigger_config.get("seconds", 0))
        if seconds < 10:
            raise ValueError("interval trigger requires 'seconds' >= 10")
        return (ref + timedelta(seconds=seconds)).astimezone(timezone.utc).isoformat()

    if trigger_type == "once":
        run_at_raw = str(trigger_config.get("run_at", "")).strip()
        if not run_at_raw:
            raise ValueError("once trigger requires 'run_at' ISO timestamp")
        parsed = datetime.fromisoformat(run_at_raw.replace("Z", "+00:00"))
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=timezone.utc)
        return parsed.astimezone(timezone.utc).isoformat()

    if trigger_type == "daily_time":
        tz_name = str(trigger_config.get("timezone") or "UTC")
        try:
            zone = ZoneInfo(tz_name)
        except Exception as exc:
            raise ValueError(f"Unknown timezone '{tz_name}'") from exc

        time_str = str(trigger_config.get("time", "")).strip()
        cron_str = str(trigger_config.get("cron", "")).strip()
        if time_str and (m := _TIME_HM_RE.match(time_str)):
            hour, minute = int(m.group(1)), int(m.group(2))
        elif cron_str and (m := _DAILY_CRON_RE.match(cron_str)):
            minute, hour = int(m.group(1)), int(m.group(2))
            if not (0 <= hour <= 23 and 0 <= minute <= 59):
                raise ValueError("Invalid daily cron hour/minute")
        else:
            raise ValueError("daily_time trigger requires 'time' (HH:MM) or daily 'M H * * *' cron")

        local_ref = ref.astimezone(zone)
        candidate = local_ref.replace(hour=hour, minute=minute, second=0, microsecond=0)
        if candidate <= local_ref:
            candidate += timedelta(days=1)
        return candidate.astimezone(timezone.utc).isoformat()

    raise ValueError(f"Unsupported trigger_type '{trigger_type}'. Use interval | once | daily_time.")


class AutomationEngine:
    """User-scoped automation manager & due-rule runner."""

    def __init__(self, store: Optional[NimmyStore] = None) -> None:
        self._store = store or nimmy_store
        self._tools = ToolEngine(self._store)

    def create_rule(
        self,
        *,
        user_id: str,
        name: str,
        trigger_type: str,
        trigger_config: Dict[str, Any],
        action_type: str,
        action_config: Dict[str, Any],
        description: str = "",
        now: Optional[datetime] = None,
    ) -> Dict[str, Any]:
        if action_type not in ("daily_briefing", "propose_tool", "skill"):
            raise ValueError(
                "Unsupported action_type. Use daily_briefing | propose_tool | skill."
            )
        if action_type == "propose_tool" and not str(action_config.get("tool_name", "")).strip():
            raise ValueError("propose_tool action requires 'tool_name'")
        if action_type == "skill":
            parse_skill_toml(str(action_config.get("toml", "")))

        next_run_at = compute_next_run(trigger_type, trigger_config, now=now)
        rule_id = f"auto-{uuid.uuid4()}"
        with self._store.transaction():
            record = self._store.upsert_automation(
                {
                    "id": rule_id,
                    "user_id": user_id,
                    "name": name.strip(),
                    "description": description.strip(),
                    "trigger_type": trigger_type,
                    "trigger_config": trigger_config,
                    "action_type": action_type,
                    "action_config": action_config,
                    "status": "active",
                    "next_run_at": next_run_at,
                    "last_run_at": None,
                    "run_count": 0,
                }
            )
            self._store.append_audit(
                user_id=user_id,
                request_id=rule_id,
                action_type="create_automation",
                tool_name="automation_scheduler",
                source="automation",
                status="executed",
                metadata={"name": name, "trigger_type": trigger_type, "action_type": action_type},
            )
        return record

    def set_status(self, user_id: str, rule_id: str, status: str) -> Optional[Dict[str, Any]]:
        if status not in {"active", "paused"}:
            raise ValueError("Unsupported automation status")
        with self._store.transaction():
            rule = self._store.get_automation(user_id, rule_id)
            if not rule:
                return None
            rule["status"] = status
            if status == "active" and not rule.get("next_run_at"):
                rule["next_run_at"] = compute_next_run(rule["trigger_type"], rule["trigger_config"])
            return self._store.upsert_automation(rule)

    def run_due(
        self, *, user_id: str, now: Optional[datetime] = None, max_runs: int = 50,
    ) -> List[Dict[str, Any]]:
        """Claim and commit a bounded batch inside one SQLite write transaction."""
        if type(max_runs) is not int or not 1 <= max_runs <= 100:
            raise ValueError("max_runs must be an integer between 1 and 100")
        with self._store.transaction():
            return self._run_due_locked(user_id=user_id, now=now, max_runs=max_runs)

    def _run_due_locked(
        self,
        *,
        user_id: str,
        now: Optional[datetime] = None,
        max_runs: int = 50,
    ) -> List[Dict[str, Any]]:
        """Run due reads/reviews only; never execute a proposed business action."""
        ref = now or datetime.now(timezone.utc)
        if ref.tzinfo is None:
            ref = ref.replace(tzinfo=timezone.utc)
        now_iso = ref.astimezone(timezone.utc).isoformat()

        due_rules = self._store.list_due_automations(
            user_id=user_id, now_iso=now_iso, limit=max_runs,
            read_only_only=self._tools.ledger.has_live_review(user_id),
        )
        runs: List[Dict[str, Any]] = []

        for rule in due_rules:
            if rule["action_type"] in {"propose_tool", "skill"} and self._tools.ledger.has_live_review(user_id):
                # No schedule advance: this rule remains due until review is resolved.
                continue
            proposals: List[Dict[str, Any]] = []
            output: Dict[str, Any] = {}
            status = "executed"
            error_msg = None

            next_run = None
            try:
                # Roll back any partial proposal or audit written by a failing rule.
                # The outer transaction also serializes competing API/worker runners.
                with self._store.transaction():
                    if rule["trigger_type"] != "once":
                        next_run = compute_next_run(
                            rule["trigger_type"], rule["trigger_config"], now=ref
                        )
                    action_type = rule["action_type"]
                    cfg = rule["action_config"]
                    if action_type == "daily_briefing":
                        output = self._tools.execute_read_only(
                            user_id=user_id,
                            tool_name="daily_briefing",
                            arguments={},
                        )
                    elif action_type == "propose_tool":
                        prop = self._tools.build_proposal(
                            user_id=user_id,
                            tool_name=str(cfg["tool_name"]),
                            intent=f"automation:{rule['name']}",
                            arguments=dict(cfg.get("arguments") or {}),
                            summary=str(cfg.get("summary") or f"Scheduled: {rule['name']}"),
                            source="automation",
                        )
                        if not prop.execution_supported or not prop.requires_confirmation:
                            raise ValueError("Unsupported scheduled proposal")
                        proposals.append(prop.model_dump())
                        output = {"proposed_request_id": prop.request_id}
                    elif action_type == "skill":
                        manifest = parse_skill_toml(str(cfg.get("toml", "")))
                        res = execute_skill_manifest(
                            manifest,
                            dict(cfg.get("variables") or {}),
                            user_id=user_id,
                            source="automation",
                            executor=self._tools,
                        )
                        output = {**res["outputs"], "deferred_steps": res["deferred_steps"], "continuation": res["continuation"]}
                        if any(not p.get("execution_supported", True) or not p.get("requires_confirmation")
                               for p in res["tool_proposals"]):
                            raise ValueError("Unsupported scheduled skill proposal")
                        proposals.extend(res["tool_proposals"])
                    else:
                        raise ValueError("Unsupported stored automation action")
            except sqlite3.Error:
                # Database failures are not rule failures. Roll back the entire batch
                # and let the worker retry with backoff; never lose a due occurrence.
                raise
            except Exception as exc:
                status = "error"
                error_msg = "Automation processing failed: " + type(exc).__name__
                proposals = []
                output = {}

            run_record = self._store.append_automation_run(
                automation_id=rule["id"],
                user_id=user_id,
                status=status,
                proposals=proposals,
                output=output,
                error_message=error_msg,
                ran_at=now_iso,
            )
            runs.append(run_record)

            # Advance schedule (one-shot rules pause after executing)
            rule["last_run_at"] = now_iso
            rule["run_count"] = int(rule.get("run_count", 0)) + 1
            if status == "error":
                rule["status"] = "error"
                rule["next_run_at"] = None
            elif rule["trigger_type"] == "once":
                rule["status"] = "paused"
                rule["next_run_at"] = None
            else:
                rule["next_run_at"] = next_run
            self._store.upsert_automation(rule)

        return runs


automation_engine = AutomationEngine()
