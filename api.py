"""
Nimmy Core REST API — api.py
============================
Full REST API for Nimmy integrating NimmyCore + PCAgent.

Runtime: runs on the **already-installed** aiohttp (zero new deps needed).
         When fastapi + uvicorn are added (see pyproject.toml), the FastAPI
         shim at the bottom of this file is auto-activated instead.

Endpoints (all require  X-Nimmy-Token  header):
  GET  /health                  — heartbeat, runs due tasks
  POST /command                 — NLP intent router (text → action)
  POST /mistake                 — log a mistake and learn a rule
  POST /pause                   — toggle PC safe-mode kill-switch
  GET  /export/latest           — download full backup ZIP
  GET  /stats                   — raw stats JSON
  GET  /tasks                   — list tasks (optional ?status=pending)
  GET  /knowledge/search?q=...  — search knowledge base
  GET  /rules                   — list all active learned rules
  GET  /docs                    — interactive API docs (FastAPI only)
"""

from __future__ import annotations

import json
import os
import re
import sys
from datetime import datetime, timedelta
from pathlib import Path
from typing import Any, Optional

from pydantic import BaseModel, field_validator

from nimmy_core import NimmyCore, get_nimmy_core
from pc_agent import PCAgent, get_pc_agent
from nimmy_llm_brain import NimmyBrain, get_brain

# ---------------------------------------------------------------------------
# Config
# ---------------------------------------------------------------------------

NIMMY_API_TOKEN = os.environ.get("NIMMY_API_TOKEN", "nimmy-local-secret-change-me")
API_PORT = int(os.environ.get("NIMMY_API_PORT", "8081"))

# ---------------------------------------------------------------------------
# Pydantic request models (shared by both aiohttp and FastAPI runtimes)
# ---------------------------------------------------------------------------


class CommandRequest(BaseModel):
    text: str
    execute_now: bool = True

    @field_validator("text")
    @classmethod
    def text_not_empty(cls, v: str) -> str:
        if not v.strip():
            raise ValueError("text must not be empty")
        return v.strip()


class MistakeRequest(BaseModel):
    context: str
    mistake: str
    root_cause: str
    fix_rule: str
    scope: str = "general"


class KnowledgeRequest(BaseModel):
    category: str
    title: str
    content: str
    tags: str = ""


class TaskRequest(BaseModel):
    title: str
    action_type: str
    payload: dict = {}
    run_at: Optional[str] = None


class PauseRequest(BaseModel):
    paused: bool


# ---------------------------------------------------------------------------
# Core logic (shared by both runtimes)
# ---------------------------------------------------------------------------


def _core() -> NimmyCore:
    return get_nimmy_core()


def _pc() -> PCAgent:
    return get_pc_agent()


def _run_due() -> int:
    return _pc().run_due_tasks()


def _health_data() -> dict:
    _run_due()
    return {
        "ok": True,
        "time": datetime.now().isoformat(timespec="seconds"),
        "paused": _pc().paused,
    }


def _stats_data() -> dict:
    return _core().get_stats()


def _route_command(text: str) -> dict:
    """
    Command router — delegates to NimmyBrain (Gemini LLM) when GEMINI_API_KEY
    is set, otherwise falls through to the built-in regex router inside the brain.
    """
    return get_brain().process(text)


# ---------------------------------------------------------------------------
# Token auth helper (framework-agnostic)
# ---------------------------------------------------------------------------


def _check_token(token: str):
    if token != NIMMY_API_TOKEN:
        return False
    return True


# ===========================================================================
# RUNTIME A — aiohttp.web  (always-available, zero extra deps)
# ===========================================================================

try:
    import aiohttp.web as _web  # type: ignore[import]
    _HAS_AIOHTTP = True
except ImportError:
    _HAS_AIOHTTP = False


if _HAS_AIOHTTP:
    import aiohttp.web as web
    from aiohttp.web import Request, Response, json_response

    def _auth(request: Request) -> Optional[Response]:
        token = request.headers.get("X-Nimmy-Token", "")
        if not _check_token(token):
            return json_response({"detail": "Unauthorized Nimmy token"}, status=401)
        return None

    async def _handle_health(request: Request) -> Response:
        err = _auth(request)
        if err:
            return err
        return json_response(_health_data())

    async def _handle_stats(request: Request) -> Response:
        err = _auth(request)
        if err:
            return err
        return json_response(_stats_data())

    async def _handle_command(request: Request) -> Response:
        err = _auth(request)
        if err:
            return err
        try:
            body = await request.json()
            req = CommandRequest(**body)
        except Exception as exc:
            return json_response({"detail": str(exc)}, status=422)
        _run_due()
        return json_response(_route_command(req.text))

    async def _handle_mistake(request: Request) -> Response:
        err = _auth(request)
        if err:
            return err
        try:
            body = await request.json()
            req = MistakeRequest(**body)
        except Exception as exc:
            return json_response({"detail": str(exc)}, status=422)
        learned = _core().log_mistake_and_learn(
            context=req.context,
            mistake=req.mistake,
            root_cause=req.root_cause,
            fix_rule=req.fix_rule,
            scope=req.scope,
        )
        return json_response({"ok": True, "learned": learned})

    async def _handle_pause(request: Request) -> Response:
        err = _auth(request)
        if err:
            return err
        try:
            body = await request.json()
            req = PauseRequest(**body)
        except Exception as exc:
            return json_response({"detail": str(exc)}, status=422)
        _pc().set_paused(req.paused)
        return json_response({"ok": True, "paused": _pc().paused})

    async def _handle_export(request: Request) -> Response:
        err = _auth(request)
        if err:
            return err
        try:
            zip_path = _core().export_all_data()
        except Exception as exc:
            return json_response({"detail": str(exc)}, status=500)
        return web.FileResponse(
            path=zip_path,
            headers={"Content-Disposition": f'attachment; filename="{zip_path.name}"'},
        )

    async def _handle_tasks(request: Request) -> Response:
        err = _auth(request)
        if err:
            return err
        status_filter = request.rel_url.query.get("status", None)
        rows = _core().list_tasks(status=status_filter, limit=50)
        return json_response({"ok": True, "tasks": rows})

    async def _handle_knowledge_search(request: Request) -> Response:
        err = _auth(request)
        if err:
            return err
        q = request.rel_url.query.get("q", "").strip()
        if not q:
            return json_response({"detail": "Missing query param ?q="}, status=422)
        items = _core().search_knowledge(q)
        return json_response({"ok": True, "results": items})

    async def _handle_rules(request: Request) -> Response:
        err = _auth(request)
        if err:
            return err
        rules = _core().list_rules(active_only=True)
        return json_response({"ok": True, "rules": rules})

    async def _handle_knowledge_save(request: Request) -> Response:
        err = _auth(request)
        if err:
            return err
        try:
            body = await request.json()
            req = KnowledgeRequest(**body)
        except Exception as exc:
            return json_response({"detail": str(exc)}, status=422)
        kid = _core().save_knowledge(
            category=req.category,
            title=req.title,
            content=req.content,
            tags=req.tags,
        )
        return json_response({"ok": True, "knowledge_id": kid})

    async def _handle_task_add(request: Request) -> Response:
        err = _auth(request)
        if err:
            return err
        try:
            body = await request.json()
            req = TaskRequest(**body)
        except Exception as exc:
            return json_response({"detail": str(exc)}, status=422)
        tid = _core().add_task(
            title=req.title,
            action_type=req.action_type,
            payload=req.payload,
            run_at=req.run_at,
        )
        return json_response({"ok": True, "task_id": tid})

    def build_aiohttp_app() -> web.Application:
        app = web.Application()
        app.router.add_get("/health", _handle_health)
        app.router.add_get("/stats", _handle_stats)
        app.router.add_post("/command", _handle_command)
        app.router.add_post("/mistake", _handle_mistake)
        app.router.add_post("/pause", _handle_pause)
        app.router.add_get("/export/latest", _handle_export)
        app.router.add_get("/tasks", _handle_tasks)
        app.router.add_get("/knowledge/search", _handle_knowledge_search)
        app.router.add_post("/knowledge", _handle_knowledge_save)
        app.router.add_get("/rules", _handle_rules)
        app.router.add_post("/tasks", _handle_task_add)
        return app


# ===========================================================================
# RUNTIME B — FastAPI  (activated when fastapi + uvicorn are installed)
#             `uv add "fastapi>=0.115" "uvicorn[standard]>=0.30"` to enable
# ===========================================================================

try:
    from fastapi import Depends, FastAPI, Header, HTTPException
    from fastapi.responses import FileResponse as FastFileResponse

    _HAS_FASTAPI = True
except ImportError:
    _HAS_FASTAPI = False

if _HAS_FASTAPI:
    app = FastAPI(
        title="Nimmy Core API",
        version="0.3",
        description=(
            "Nimmy Omniscient Intelligence REST API. "
            "All endpoints require the `X-Nimmy-Token` header."
        ),
    )

    def _verify_token(x_nimmy_token: str = Header(default="")):
        if x_nimmy_token != NIMMY_API_TOKEN:
            raise HTTPException(status_code=401, detail="Unauthorized Nimmy token")

    @app.get("/health", dependencies=[Depends(_verify_token)])
    def health():
        return _health_data()

    @app.get("/stats", dependencies=[Depends(_verify_token)])
    def stats():
        return _stats_data()

    @app.post("/command", dependencies=[Depends(_verify_token)])
    def handle_command(req: CommandRequest):
        _run_due()
        return _route_command(req.text)

    @app.post("/mistake", dependencies=[Depends(_verify_token)])
    def log_mistake(req: MistakeRequest):
        learned = _core().log_mistake_and_learn(
            context=req.context,
            mistake=req.mistake,
            root_cause=req.root_cause,
            fix_rule=req.fix_rule,
            scope=req.scope,
        )
        return {"ok": True, "learned": learned}

    @app.post("/pause", dependencies=[Depends(_verify_token)])
    def set_pause(req: PauseRequest):
        _pc().set_paused(req.paused)
        return {"ok": True, "paused": _pc().paused}

    @app.get("/export/latest", dependencies=[Depends(_verify_token)])
    def download_latest_export():
        zip_path = _core().export_all_data()
        return FastFileResponse(
            path=zip_path,
            filename=zip_path.name,
            media_type="application/zip",
        )

    @app.get("/tasks", dependencies=[Depends(_verify_token)])
    def list_tasks(status: Optional[str] = None):
        return {"ok": True, "tasks": _core().list_tasks(status=status, limit=50)}

    @app.post("/tasks", dependencies=[Depends(_verify_token)])
    def add_task(req: TaskRequest):
        tid = _core().add_task(
            title=req.title,
            action_type=req.action_type,
            payload=req.payload,
            run_at=req.run_at,
        )
        return {"ok": True, "task_id": tid}

    @app.get("/knowledge/search", dependencies=[Depends(_verify_token)])
    def search_knowledge(q: str):
        if not q.strip():
            raise HTTPException(status_code=422, detail="Missing query param ?q=")
        return {"ok": True, "results": _core().search_knowledge(q)}

    @app.post("/knowledge", dependencies=[Depends(_verify_token)])
    def save_knowledge(req: KnowledgeRequest):
        kid = _core().save_knowledge(
            category=req.category,
            title=req.title,
            content=req.content,
            tags=req.tags,
        )
        return {"ok": True, "knowledge_id": kid}

    @app.get("/rules", dependencies=[Depends(_verify_token)])
    def list_rules():
        return {"ok": True, "rules": _core().list_rules(active_only=True)}


# ===========================================================================
# Entry point: auto-selects the best available runtime
# ===========================================================================

if __name__ == "__main__":
    if _HAS_FASTAPI:
        import uvicorn
        print(f"🚀 Nimmy Core API (FastAPI) starting at http://0.0.0.0:{API_PORT}")
        print(f"   📖 Swagger docs: http://localhost:{API_PORT}/docs")
        uvicorn.run("api:app", host="0.0.0.0", port=API_PORT, reload=False)
    elif _HAS_AIOHTTP:
        print(f"🚀 Nimmy Core API (aiohttp) starting at http://0.0.0.0:{API_PORT}")
        web.run_app(build_aiohttp_app(), host="0.0.0.0", port=API_PORT)
    else:
        print("❌ Neither fastapi nor aiohttp is available. Install one and retry.", file=sys.stderr)
        sys.exit(1)
