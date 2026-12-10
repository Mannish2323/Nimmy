"""
Nimmy LLM Command Brain — nimmy_llm_brain.py
============================================
Replaces the regex/if-else `_parse_and_route` with a Gemini-powered
structured JSON action planner.

Design goals:
  • Sync  (`NimmyBrain.process`)  — used by api.py /command endpoint
  • Async (`NimmyBrain.aprocess`) — used by LiveKit voice agent tools
  • Hard fallback to regex router when GEMINI_API_KEY is absent or Gemini fails
  • Learned rules injected into every system prompt automatically
  • Response validated through Pydantic before execution so bad LLM output never crashes

Supported intents (NimmyPlan.intent):
  reply_only | save_knowledge | reorganize_knowledge |
  schedule_task | pc_action | log_mistake | export_data | stats
"""

from __future__ import annotations

import json
import logging
import os
import re
from datetime import datetime, timedelta
from typing import Any, Literal, Optional

from pydantic import BaseModel, Field, ValidationError

from nimmy_core import NimmyCore, get_nimmy_core
from pc_agent import PCAgent, get_pc_agent

logger = logging.getLogger("nimmy.brain")

# ---------------------------------------------------------------------------
# Pydantic schema — the structured JSON Gemini must return
# ---------------------------------------------------------------------------


class NimmyPlan(BaseModel):
    intent: Literal[
        "reply_only",
        "save_knowledge",
        "reorganize_knowledge",
        "schedule_task",
        "pc_action",
        "log_mistake",
        "export_data",
        "stats",
    ]
    reply: str = Field(
        description="Short, crisp Hinglish reply for TTS voice output. No markdown symbols."
    )
    data: dict[str, Any] = Field(
        default_factory=dict,
        description=(
            "Intent-specific payload. See system prompt for per-intent schema. "
            "Empty dict for reply_only, export_data, stats."
        ),
    )


# ---------------------------------------------------------------------------
# Fallback regex router (identical logic to api.py _parse_and_route,
# kept here so the brain is self-contained)
# ---------------------------------------------------------------------------


def _regex_route(text: str, core: NimmyCore, pc: PCAgent) -> dict:
    raw = text.strip()
    low = raw.lower()

    if any(k in low for k in ("export data", "data download", "backup lo", "data export")):
        zip_path = core.export_all_data()
        return {"intent": "export_data", "reply": f"Backup ready: {zip_path.name}",
                "download_file": zip_path.name}

    if any(k in low for k in ("stats", "status batao", "kya haal hai")):
        s = core.get_stats()
        return {"intent": "stats",
                "reply": f"Tasks {s['tasks_completed']}/{s['tasks_total']}, "
                         f"Mistakes {s['logged_mistakes']}, Rules {s['active_learned_rules']}.",
                "stats": s}

    m = re.search(r"(\d+)\s*(?:min|minute|minutes?)\s*(?:baad|later|mein|after)", low)
    if m:
        mins = int(m.group(1))
        run_at = (datetime.now() + timedelta(minutes=mins)).isoformat(timespec="seconds")
        tid = core.add_task(title=raw, action_type="reminder",
                            payload={"note": raw}, run_at=run_at)
        return {"intent": "schedule_task", "task_id": tid, "run_at": run_at,
                "reply": f"{mins} minute baad schedule kar diya."}

    for app_key in ("notepad", "calc", "explorer", "vscode"):
        if app_key in low and any(w in low for w in ("khol", "open", "start", "chala", "launch")):
            res = pc.execute_action("open_app", {"app": app_key})
            return {"intent": "pc_action",
                    "reply": f"{app_key} khol diya." if res["ok"] else res["error"],
                    "action_result": res}

    url_m = re.search(r"(https?://\S+)", raw)
    if url_m:
        url = url_m.group(1).rstrip(".,;)")
        res = pc.execute_action("open_url", {"url": url})
        return {"intent": "pc_action",
                "reply": f"{url} open kar diya." if res["ok"] else res["error"],
                "action_result": res}

    kid = core.save_knowledge(category="voice_notes", title=raw[:60],
                              content=raw, tags="nimmy,command")
    return {"intent": "save_knowledge", "knowledge_id": kid,
            "reply": f"Note save kar liya (ID #{kid})."}


# ---------------------------------------------------------------------------
# Brain — sync + async, Gemini-powered with auto-fallback
# ---------------------------------------------------------------------------


class NimmyBrain:

    def __init__(self, core: Optional[NimmyCore] = None, pc: Optional[PCAgent] = None):
        self.core = core or get_nimmy_core()
        self.pc = pc or get_pc_agent()
        self._client = None          # lazy-init; avoids import-time crash if SDK absent
        self._async_client = None

    # ------------------------------------------------------------------
    # Gemini client — lazy, so the class still works without an API key
    # ------------------------------------------------------------------

    def _get_client(self):
        if self._client is None:
            api_key = os.environ.get("GEMINI_API_KEY") or os.environ.get("GOOGLE_API_KEY", "")
            if not api_key:
                return None
            try:
                from google import genai
                self._client = genai.Client(api_key=api_key)
            except Exception as exc:
                logger.warning(f"Could not init Gemini sync client: {exc}")
        return self._client

    def _get_async_client(self):
        if self._async_client is None:
            api_key = os.environ.get("GEMINI_API_KEY") or os.environ.get("GOOGLE_API_KEY", "")
            if not api_key:
                return None
            try:
                from google import genai
                self._async_client = genai.Client(api_key=api_key)
            except Exception as exc:
                logger.warning(f"Could not init Gemini async client: {exc}")
        return self._async_client

    # ------------------------------------------------------------------
    # System prompt — dynamically embeds current time + learned rules
    # ------------------------------------------------------------------

    def _build_system_prompt(self) -> str:
        try:
            rules_rows = self.core.conn.execute(
                "SELECT scope, rule_text FROM rules WHERE active = 1"
            ).fetchall()
            learned = [dict(r) for r in rules_rows]
        except Exception:
            learned = []

        now_str = datetime.now().isoformat(timespec="seconds")
        return f"""Tu 'Nimmy' hai — Manish ka personal voice & action AI assistant (Linux Mint).
Current local time: {now_str}

Active learned rules (inhe hamesha follow karo):
{json.dumps(learned, ensure_ascii=False, indent=2)}

Tera kaam: user ke text/voice command ko samajh kar ek structured JSON action return karna.
Reply hamesha crisp rakho — yeh TTS mein bola jayega, isliye koi markdown/symbols nahi.

Intent → data schema:

"pc_action"
  data: {{"action_type": "open_app|open_url|run_safe_cmd",
           "payload": {{"app": "calc|notepad|explorer|vscode"}} | {{"url": "https://..."}} | {{"cmd": "list_dir|ip_config"}}}}

"schedule_task"
  data: {{"title": "...", "action_type": "reminder|open_url|open_app",
           "payload": {{"note": "..."}} | {{"url": "..."}} | {{"app": "..."}},
           "run_at": "YYYY-MM-DDTHH:MM:SS"}}

"save_knowledge"
  data: {{"category": "...", "title": "...", "content": "...", "tags": "comma,separated"}}

"reorganize_knowledge"
  data: {{"item_id": <int>, "new_category": "...", "new_tags": "..."}}

"log_mistake"
  data: {{"context": "...", "mistake": "...", "root_cause": "...", "fix_rule": "...", "scope": "general"}}

"export_data"  → data: {{}}
"stats"        → data: {{}}
"reply_only"   → data: {{}}  (use for greetings, questions, chitchat)
"""

    # ------------------------------------------------------------------
    # Execution — shared between sync and async paths
    # ------------------------------------------------------------------

    def _execute_plan(self, plan: NimmyPlan) -> dict:
        result: dict[str, Any] = {"intent": plan.intent, "reply": plan.reply}
        d = plan.data

        if plan.intent == "pc_action":
            res = self.pc.execute_action(
                d.get("action_type", ""), d.get("payload", {}))
            result["action_result"] = res
            if not res.get("ok"):
                result["reply"] = f"Error: {res.get('error', 'Unknown')}"

        elif plan.intent == "schedule_task":
            tid = self.core.add_task(
                title=d.get("title", "Unnamed task"),
                action_type=d.get("action_type", "reminder"),
                payload=d.get("payload", {}),
                run_at=d.get("run_at"),
            )
            result["task_id"] = tid
            result["run_at"] = d.get("run_at")

        elif plan.intent == "save_knowledge":
            kid = self.core.save_knowledge(
                category=d.get("category", "general"),
                title=d.get("title", "Untitled")[:80],
                content=d.get("content", ""),
                tags=d.get("tags", "nimmy"),
            )
            result["knowledge_id"] = kid

        elif plan.intent == "reorganize_knowledge":
            self.core.reorganize_item(
                int(d.get("item_id", 0)),
                d.get("new_category", "general"),
                d.get("new_tags", ""),
            )

        elif plan.intent == "log_mistake":
            result["learned"] = self.core.log_mistake_and_learn(
                context=d.get("context", "general"),
                mistake=d.get("mistake", ""),
                root_cause=d.get("root_cause", "User reported"),
                fix_rule=d.get("fix_rule", "Verify before executing"),
                scope=d.get("scope", "general"),
            )

        elif plan.intent == "export_data":
            zip_path = self.core.export_all_data()
            result["download_file"] = zip_path.name

        elif plan.intent == "stats":
            result["stats"] = self.core.get_stats()

        return result

    def _parse_llm_response(self, raw_text: str) -> NimmyPlan:
        """Parse and validate Gemini's JSON output into NimmyPlan."""
        try:
            payload = json.loads(raw_text)
            return NimmyPlan(**payload)
        except (json.JSONDecodeError, ValidationError) as exc:
            logger.warning(f"LLM response parse failed ({exc}), using reply_only fallback")
            return NimmyPlan(intent="reply_only", reply=raw_text[:300], data={})

    # ------------------------------------------------------------------
    # Public: sync
    # ------------------------------------------------------------------

    def process(self, user_text: str) -> dict:
        """Sync entry point. Used by api.py /command endpoint."""
        client = self._get_client()
        if client is None:
            logger.info("No Gemini API key — using regex fallback")
            return _regex_route(user_text, self.core, self.pc)

        try:
            from google.genai import types
            resp = client.models.generate_content(
                model="gemini-2.5-flash",
                contents=user_text,
                config=types.GenerateContentConfig(
                    system_instruction=self._build_system_prompt(),
                    response_mime_type="application/json",
                    response_schema=NimmyPlan,
                    temperature=0.2,
                ),
            )
            plan = self._parse_llm_response(resp.text)
            return self._execute_plan(plan)

        except Exception as exc:
            logger.error(f"Gemini sync call failed ({exc}), falling back to regex")
            return _regex_route(user_text, self.core, self.pc)

    # ------------------------------------------------------------------
    # Public: async
    # ------------------------------------------------------------------

    async def aprocess(self, user_text: str) -> dict:
        """Async entry point. Used by LiveKit voice agent tools."""
        client = self._get_async_client()
        if client is None:
            return _regex_route(user_text, self.core, self.pc)

        try:
            from google.genai import types
            resp = await client.aio.models.generate_content(
                model="gemini-2.5-flash",
                contents=user_text,
                config=types.GenerateContentConfig(
                    system_instruction=self._build_system_prompt(),
                    response_mime_type="application/json",
                    response_schema=NimmyPlan,
                    temperature=0.2,
                ),
            )
            plan = self._parse_llm_response(resp.text)
            return self._execute_plan(plan)

        except Exception as exc:
            logger.error(f"Gemini async call failed ({exc}), falling back to regex")
            return _regex_route(user_text, self.core, self.pc)


# ---------------------------------------------------------------------------
# Singleton helper
# ---------------------------------------------------------------------------

_default_brain: Optional[NimmyBrain] = None


def get_brain() -> NimmyBrain:
    global _default_brain
    if _default_brain is None:
        _default_brain = NimmyBrain()
    return _default_brain
