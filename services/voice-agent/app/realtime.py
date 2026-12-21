"""Nimmy conversation-only Gemini Live worker, explicitly dispatched by AI Brain."""

from __future__ import annotations

import json
import os
import re

from livekit import agents
from livekit.agents import Agent, AgentServer, AgentSession, room_io
from livekit.plugins import google

AGENT_NAME = "Nimmy"
VOICE = "Aoede"
DEFAULT_MODEL = "gemini-3.8-live"
INSTRUCTIONS = (
    "You are Nimmy, a friendly voice companion. Respond to the speaker in "
    "their language, including natural Hindi, English and Hinglish. Listen "
    "first. Use short conversational replies, natural pauses, and no stage "
    "directions. Let the speaker interrupt. Ask one brief question when "
    "something is unclear. You have no access to records, device controls, "
    "messages, web search, tools, or previous calls. Never claim to have "
    "performed an action. Direct action requests to the Nimmy command screen. "
    "Never ask for passwords, API keys or access tokens."
)
server = AgentServer()


def authorized_participant(room_name: str, metadata: str) -> str:
    """Only accept the authenticated, single-user room shape issued by AI Brain."""
    match = re.fullmatch(r"nimmy-(user-[a-zA-Z0-9_-]{1,64})-[0-9a-f]{8}", room_name)
    try:
        dispatch = json.loads(metadata)
    except (TypeError, ValueError):
        dispatch = None
    if not match or dispatch != {"client": "nimmy-mobile"}:
        raise ValueError("Expected an authenticated Nimmy mobile dispatch.")
    return match.group(1)


def build_model():
    if not os.getenv("GOOGLE_API_KEY", "").strip():
        raise RuntimeError("Configure GOOGLE_API_KEY on the realtime worker.")
    return google.realtime.RealtimeModel(
        model=os.getenv("NIMMY_GEMINI_LIVE_MODEL", "").strip() or DEFAULT_MODEL,
        voice=VOICE,
        vertexai=False,
    )


@server.rtc_session(agent_name=AGENT_NAME)
async def nimmy_live_session(ctx: agents.JobContext) -> None:
    # Validate the server-issued job before opening a provider session. Room
    # names alone are not credentials. AI Brain checks the signed-in owner.
    try:
        identity = authorized_participant(ctx.job.room.name, ctx.job.metadata)
    except ValueError:
        ctx.shutdown(reason="Invalid Nimmy Live dispatch")
        return
    session = AgentSession(llm=build_model())
    await session.start(
        room=ctx.room,
        agent=Agent(instructions=INSTRUCTIONS),
        room_options=room_io.RoomOptions(
            participant_identity=identity,
            text_input=False,
            text_output=False,
            video_input=False,
            close_on_disconnect=True,
        ),
    )


if __name__ == "__main__":
    if not os.getenv("GOOGLE_API_KEY", "").strip():
        raise SystemExit("Configure GOOGLE_API_KEY on the realtime worker.")
    agents.cli.run_app(server)
