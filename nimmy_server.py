from datetime import datetime
import json
import os
from typing import Literal
import uuid

from dotenv import load_dotenv
from fastapi import Depends, FastAPI, Header, HTTPException
from fastapi.responses import FileResponse
from livekit import api as livekit_api
from nimmy_core import NimmyCore
from nimmy_llm_brain import NimmyBrain
from pc_agent import PCAgent
from pydantic import BaseModel
import uvicorn

load_dotenv(".env.local")
load_dotenv(".env")

NIMMY_API_TOKEN = os.environ.get("NIMMY_API_TOKEN", "nimmy-local-secret-change-me")
SERVER_PORT = int(os.environ.get("NIMMY_API_PORT", 8081))
LIVEKIT_URL = os.environ.get("LIVEKIT_URL", "")
LIVEKIT_API_KEY = os.environ.get("LIVEKIT_API_KEY", "")
LIVEKIT_API_SECRET = os.environ.get("LIVEKIT_API_SECRET", "")

app = FastAPI(title="Nimmy Core API", version="0.4")
core = NimmyCore()
pc = PCAgent(core)
brain = NimmyBrain(core, pc)


def verify_token(x_nimmy_token: str = Header(default="")):
    if x_nimmy_token != NIMMY_API_TOKEN:
        raise HTTPException(status_code=401, detail="Unauthorized Nimmy token")


class CommandRequest(BaseModel):
    text: str
    execute_now: bool = True


class MistakeRequest(BaseModel):
    context: str
    mistake: str
    root_cause: str
    fix_rule: str
    scope: str = "general"


class PauseRequest(BaseModel):
    paused: bool


class TaskCompletionRequest(BaseModel):
    status: Literal["completed", "failed"] = "completed"
    error_reason: str | None = None


@app.get("/health", dependencies=[Depends(verify_token)])
def health():
    pc.run_due_tasks()
    return {
        "ok": True,
        "time": datetime.now().isoformat(timespec="seconds"),
        "paused": pc.paused,
    }


@app.get("/livekit/token", dependencies=[Depends(verify_token)])
async def get_livekit_token(
    room: str | None = None,
    identity: str | None = None,
    name: str = "Android User",
):
    """Generates a dynamic short-lived LiveKit Room Token for the Android client and dispatches Nimmy."""
    if not (LIVEKIT_API_KEY and LIVEKIT_API_SECRET and LIVEKIT_URL):
        raise HTTPException(
            status_code=500,
            detail="LiveKit credentials (LIVEKIT_URL, LIVEKIT_API_KEY, LIVEKIT_API_SECRET) not found in .env.local",
        )

    room_name = room or f"nimmy-{uuid.uuid4().hex[:6]}"
    user_identity = identity or f"android-{uuid.uuid4().hex[:4]}"

    token = (
        livekit_api.AccessToken(LIVEKIT_API_KEY, LIVEKIT_API_SECRET)
        .with_identity(user_identity)
        .with_name(name)
        .with_grants(livekit_api.VideoGrants(room_join=True, room=room_name))
        .to_jwt()
    )

    # Auto-dispatch Nimmy voice agent worker into this room
    try:
        lk_client = livekit_api.LiveKitAPI(LIVEKIT_URL, LIVEKIT_API_KEY, LIVEKIT_API_SECRET)
        await lk_client.agent_dispatch.create_dispatch(
            livekit_api.CreateAgentDispatchRequest(
                room=room_name,
                agent_name="nimmy",
            )
        )
        await lk_client.aclose()
    except Exception:
        pass

    return {
        "ok": True,
        "serverUrl": LIVEKIT_URL,
        "roomName": room_name,
        "token": token,
        "identity": user_identity,
    }


@app.post("/command", dependencies=[Depends(verify_token)])
def handle_command(req: CommandRequest):
    if req.execute_now:
        pc.run_due_tasks()
    return brain.process(req.text)


@app.get("/tasks/due", dependencies=[Depends(verify_token)])
def get_due_tasks():
    now_iso = datetime.now().isoformat(timespec="seconds")
    rows = core.conn.execute(
        """
        SELECT * FROM tasks
        WHERE status = 'pending' AND run_at IS NOT NULL AND run_at <= ?
        ORDER BY run_at ASC
        """,
        (now_iso,),
    ).fetchall()

    due_tasks = []
    for r in rows:
        item = dict(r)
        try:
            item["payload"] = json.loads(item.pop("payload_json") or "{}")
        except json.JSONDecodeError:
            item["payload"] = {}
        due_tasks.append(item)

    return {"ok": True, "count": len(due_tasks), "tasks": due_tasks}


@app.post("/tasks/{task_id}/complete", dependencies=[Depends(verify_token)])
def complete_task(task_id: int, req: TaskCompletionRequest):
    row = core.conn.execute("SELECT * FROM tasks WHERE id = ?", (task_id,)).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail=f"Task #{task_id} not found")

    core.mark_task_done(task_id, status=req.status)

    learned = None
    if req.status == "failed":
        reason = req.error_reason or "Task execution failed on client/agent"
        learned = core.log_mistake_and_learn(
            context=f"task:{row['action_type']}",
            mistake=f"Task #{task_id} ({row['title']}) failed",
            root_cause=reason,
            fix_rule=f"Check preconditions and permissions before running '{row['action_type']}'.",
            scope="task_execution",
        )

    return {
        "ok": True,
        "task_id": task_id,
        "status": req.status,
        "learned": learned,
    }


@app.post("/mistake", dependencies=[Depends(verify_token)])
def log_mistake(req: MistakeRequest):
    learned = core.log_mistake_and_learn(
        context=req.context,
        mistake=req.mistake,
        root_cause=req.root_cause,
        fix_rule=req.fix_rule,
        scope=req.scope,
    )
    return {"ok": True, "learned": learned}


@app.post("/pause", dependencies=[Depends(verify_token)])
def set_pause(req: PauseRequest):
    pc.set_paused(req.paused)
    return {"ok": True, "paused": pc.paused}


@app.get("/export/latest", dependencies=[Depends(verify_token)])
def download_latest_export():
    zip_path = core.export_all_data()
    return FileResponse(
        path=zip_path,
        filename=zip_path.name,
        media_type="application/zip",
    )


if __name__ == "__main__":
    print(f"🚀 Nimmy Core API (FastAPI v0.4) running on http://0.0.0.0:{SERVER_PORT}")
    print(f"   📖 Swagger Interactive Docs: http://localhost:{SERVER_PORT}/docs")
    uvicorn.run("nimmy_server:app", host="0.0.0.0", port=SERVER_PORT, reload=False)
