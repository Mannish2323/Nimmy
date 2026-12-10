"""Immutable, owner-bound proposals and non-executing local outcome reports."""
from __future__ import annotations
import hashlib
import hmac
import json
import secrets
import uuid
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, Optional
from ..config import settings
from ..schemas import LocalToolReceiptRequest, LocalToolReceiptResponse, ToolApprovalResponse
from .action_contracts import MOBILE_ACTION_MODELS, arguments_digest, canonical_json
from .storage_store import NimmyStore

class ActionConflict(ValueError):
    def __init__(self, code: str, message: str, status_code: int = 409):
        super().__init__(message)
        self.code = code
        self.status_code = status_code

def utc_now() -> datetime:
    return datetime.now(timezone.utc)

def _token_hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()

class ActionLedger:
    def __init__(self, store: NimmyStore):
        self.store = store

    def get(self, user_id: str, request_id: str) -> Optional[Dict[str, Any]]:
        with self.store._lock, self.store._connect() as conn:
            row = conn.execute("SELECT * FROM action_proposals WHERE id = ? AND user_id = ?", (request_id, user_id)).fetchone()
            if row is None:
                return None
            out = dict(row)
            out["arguments"] = json.loads(out.pop("arguments_json"))
            out["result"] = json.loads(out["result_json"]) if out.get("result_json") else None
            out.pop("result_json", None)
            return out

    def require(self, user_id: str, request_id: str) -> Dict[str, Any]:
        proposal = self.get(user_id, request_id)
        if proposal is None:
            raise ActionConflict("proposal_not_found", "Prepare an owner-bound proposal first.", 404)
        return proposal

    def public_status(self, user_id: str, request_id: str) -> Dict[str, Any]:
        proposal = self.require(user_id, request_id)
        return {"request_id": proposal["id"], **{key: proposal[key] for key in (
            "tool_name", "arguments", "arguments_hash", "summary", "state", "created_at", "expires_at", "consumed_at", "result",
        )}}

    def runtime_action_records(self, user_id: str) -> list[Dict[str, Any]]:
        with self.store._lock, self.store._connect() as conn:
            rows = conn.execute("SELECT id,tool_name,state,expires_at,consumed_at,result_json FROM action_proposals WHERE user_id=? ORDER BY created_at DESC LIMIT 8", (user_id,)).fetchall()
        records = []
        for row in rows:
            result = json.loads(row["result_json"]) if row["result_json"] else {}
            records.append({
                "request_id": row["id"], "tool_name": row["tool_name"], "state": row["state"],
                "expires_at": row["expires_at"], "consumed_at": row["consumed_at"],
                "verification": "client_reported_only" if row["state"] == "local_reported" else "server_ledger",
                "success": result.get("success"), "record_id": result.get("record_id"),
                "message": result.get("message"), "warning": result.get("warning"),
            })
        return records

    def has_live_review(self, user_id: str) -> bool:
        with self.store._lock, self.store._connect() as conn:
            return conn.execute("SELECT 1 FROM action_proposals WHERE user_id=? AND state IN ('pending','approved') AND expires_at>? LIMIT 1", (user_id, utc_now().isoformat())).fetchone() is not None

    def create(self, *, user_id: str, tool_name: str, arguments: Dict[str, Any], intent: str, summary: str, source: str, target_version_hash: Optional[str] = None) -> Dict[str, Any]:
        now = utc_now()
        ttl = min(3600, max(30, settings.NIMMY_PROPOSAL_TTL_SECONDS))
        request_id = "prop-" + str(uuid.uuid4())
        expires_at = (now + timedelta(seconds=ttl)).isoformat()
        with self.store.transaction() as conn:
            previous = conn.execute("SELECT id,tool_name FROM action_proposals WHERE user_id=? AND state IN ('pending','approved')", (user_id,)).fetchall()
            for old in previous:
                audit_id = self.store.append_audit(user_id=user_id, request_id=old["id"], action_type="supersede_proposal", tool_name=old["tool_name"], source="server_policy", status="cancelled", metadata={"reason": "replaced_by_new_proposal", "replacement_id": request_id})
                conn.execute("UPDATE action_proposals SET state='canceled',approval_token_hash=NULL,consumed_at=?,result_json=? WHERE id=? AND user_id=?", (now.isoformat(), canonical_json({"audit_id": audit_id}), old["id"], user_id))
            conn.execute("""INSERT INTO action_proposals (id,user_id,tool_name,arguments_json,arguments_hash,intent,summary,source,created_at,expires_at,target_version_hash) VALUES (?,?,?,?,?,?,?,?,?,?,?)""", (request_id, user_id, tool_name, canonical_json(arguments), arguments_digest(arguments), intent, summary, source, now.isoformat(), expires_at, target_version_hash))
            self.store.append_audit(user_id=user_id, request_id=request_id, action_type=intent, tool_name=tool_name, source=source, status="proposed", metadata={"arguments_hash": arguments_digest(arguments), "expires_at": expires_at})
        return self.require(user_id, request_id)

    @staticmethod
    def require_live(proposal: Dict[str, Any]) -> None:
        if datetime.fromisoformat(proposal["expires_at"]) <= utc_now():
            raise ActionConflict("proposal_expired", "This proposal expired. Review a new proposal.", 410)
        if proposal["state"] not in {"pending", "approved"}:
            raise ActionConflict("proposal_consumed", "This proposal was canceled or already consumed.")

    def approve(self, user_id: str, request_id: str, reviewed_hash: str) -> ToolApprovalResponse:
        with self.store.transaction() as conn:
            proposal = self.require(user_id, request_id)
            self.require_live(proposal)
            if not hmac.compare_digest(proposal["arguments_hash"], reviewed_hash):
                raise ActionConflict("proposal_changed", "Reviewed arguments do not match the stored proposal.")
            token = secrets.token_urlsafe(32)
            conn.execute("UPDATE action_proposals SET state='approved',approval_token_hash=?,approved_at=? WHERE id=? AND user_id=?", (_token_hash(token), utc_now().isoformat(), request_id, user_id))
            self.store.append_audit(user_id=user_id, request_id=request_id, action_type="approve_proposal", tool_name=proposal["tool_name"], source="host_review", status="confirmed", metadata={"arguments_hash": proposal["arguments_hash"]})
            return ToolApprovalResponse(request_id=request_id, approval_token=token, expires_at=proposal["expires_at"])

    @staticmethod
    def validate_token(proposal: Dict[str, Any], token: Optional[str]) -> None:
        expected = proposal.get("approval_token_hash")
        if not token or not expected or not hmac.compare_digest(expected, _token_hash(token)):
            raise ActionConflict("approval_required", "Obtain an action-bound approval token before execution.", 403)

    def finish(self, user_id: str, request_id: str, result: Dict[str, Any], *, state: str) -> None:
        if state not in {"executed", "failed"}:
            raise ValueError("Invalid final action state")
        with self.store._lock, self.store._connect() as conn:
            conn.execute("UPDATE action_proposals SET state=?,consumed_at=?,result_json=? WHERE id=? AND user_id=?", (state, utc_now().isoformat(), canonical_json(result), request_id, user_id))

    def cancel(self, user_id: str, request_id: str, tool_name: str, source: str, reason: Optional[str]) -> str:
        with self.store.transaction() as conn:
            proposal = self.require(user_id, request_id)
            if proposal["tool_name"] != tool_name:
                raise ActionConflict("proposal_changed", "Tool does not match the stored proposal.")
            if proposal["state"] == "canceled":
                return proposal["result"]["audit_id"]
            if proposal["state"] not in {"pending", "approved"}:
                raise ActionConflict("proposal_consumed", "A committed action cannot be canceled here.")
            audit_id = self.store.append_audit(user_id=user_id, request_id=request_id, action_type="cancel_proposal", tool_name=tool_name, source=source, status="cancelled", metadata={"reason": reason[:500]} if reason else {})
            conn.execute("UPDATE action_proposals SET state='canceled',approval_token_hash=NULL,consumed_at=?,result_json=? WHERE id=? AND user_id=?", (utc_now().isoformat(), canonical_json({"audit_id": audit_id}), request_id, user_id))
            return audit_id

    def record_local_receipt(self, user_id: str, report: LocalToolReceiptRequest) -> LocalToolReceiptResponse:
        """Record a caller assertion; never execute/mirror a business mutation."""
        if report.tool_name not in MOBILE_ACTION_MODELS:
            raise ActionConflict("unsupported_local_tool", "This local action is not allowlisted.", 400)
        payload = report.model_dump(mode="json", exclude_none=True)
        payload_hash = arguments_digest(payload)
        with self.store.transaction() as conn:
            existing = conn.execute("SELECT * FROM local_action_receipts WHERE user_id=? AND request_id=?", (user_id, report.request_id)).fetchone()
            if existing is not None:
                if not hmac.compare_digest(existing["report_hash"], payload_hash):
                    raise ActionConflict("receipt_conflict", "A different outcome report already uses this request ID.")
                return LocalToolReceiptResponse(recorded=True, receipt_id=existing["id"], was_duplicate=True)
            proposal = self.get(user_id, report.request_id)
            if proposal is None and report.request_id.startswith("prop-"):
                raise ActionConflict("proposal_not_found", "The referenced proposal is unavailable for this owner.", 404)
            if proposal is not None:
                if proposal["tool_name"] != report.tool_name:
                    raise ActionConflict("proposal_changed", "Tool does not match the stored proposal.")
                if proposal["state"] not in {"pending", "approved"}:
                    raise ActionConflict("proposal_consumed", "This proposal already has a final outcome.")
            receipt_id = "local-receipt-" + str(uuid.uuid4())
            now = utc_now().isoformat()
            conn.execute("INSERT INTO local_action_receipts (id,user_id,request_id,tool_name,report_json,report_hash,created_at) VALUES (?,?,?,?,?,?,?)", (receipt_id, user_id, report.request_id, report.tool_name, canonical_json(payload), payload_hash, now))
            self.store.append_audit(user_id=user_id, request_id=report.request_id, action_type="local_result_report", tool_name=report.tool_name, source=report.source, status="client_reported", metadata={"receipt_id": receipt_id, "outcome": report.outcome, "verification": "client_reported_only"})
            if proposal is not None:
                conn.execute("UPDATE action_proposals SET state='local_reported',consumed_at=?,approval_token_hash=NULL,result_json=? WHERE id=? AND user_id=?", (now, canonical_json({"receipt_id": receipt_id, "verification": "client_reported_only"}), report.request_id, user_id))
            return LocalToolReceiptResponse(recorded=True, receipt_id=receipt_id, was_duplicate=False)
