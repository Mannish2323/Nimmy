"""Nimmy voice agent — LiveKit audio transport for the Nimmy app.

The agent is intentionally a speech transport, not a second brain:

* It runs STT and TTS with LiveKit Inference (no provider keys in the app).
* It forwards final/partial transcripts to the Flutter client over the
  ``nimmy.voice`` data topic.
* It speaks only the exact text the client asks it to speak, after the app has
  validated the intent, shown confirmation, executed a controlled tool, and
  persisted the result.
* It has no LLM, no database access, no tool registry, and no audit authority.

That keeps Nimmy's canonical pipeline intact:

    audio -> STT -> app intent -> app confirmation -> ToolRegistry
          -> repository/audit -> app response text -> agent TTS

Run locally (requires LiveKit credentials in the environment):

    python -m app.agent dev
"""

from __future__ import annotations

import asyncio
import logging
import os
from typing import Any

from dotenv import load_dotenv

from livekit import agents, rtc
from livekit.agents import (
    Agent,
    AgentServer,
    AgentSession,
    ErrorEvent,
    UserInputTranscribedEvent,
    inference,
)
from livekit.agents import TurnHandlingOptions

from .config import load_config
from .protocol import (
    CAPTURE_CANCEL,
    CAPTURE_START,
    CAPTURE_STOP,
    PING,
    SPEAK,
    SPEAK_STOP,
    TOPIC,
    ProtocolError,
    decode_client_message,
    error_event,
    serialize_server_event,
    speech_done_event,
    speech_started_event,
    state_event,
    transcript_event,
)

load_dotenv()
logger = logging.getLogger("nimmy.voice_agent")

CONFIG = load_config()


class NimmyVoiceAgent(Agent):
    """Placeholder agent identity for the session.

    No instructions are used for reasoning because this agent has no LLM. The
    app owns every decision and every mutation.
    """

    def __init__(self) -> None:
        super().__init__(
            instructions=(
                "Nimmy voice transport. Command understanding and tool "
                "execution happen in the Nimmy app."
            )
        )


class SessionBridge:
    """Bridges LiveKit room data packets to one AgentSession.

    State is per job/session and never shared between users. Transcripts are
    only forwarded while a capture request is active, so idle room audio is not
    mirrored into the app.
    """

    def __init__(
        self,
        *,
        room: rtc.Room,
        session: AgentSession,
    ) -> None:
        self._room = room
        self._session = session
        self._capture_request: str | None = None
        self._speech_request: str | None = None
        self._speech_task: asyncio.Task[None] | None = None
        self._closed = False

    # -- lifecycle ---------------------------------------------------------

    def register(self) -> None:
        self._room.on("data_received", self._on_data_received)
        self._session.on("user_input_transcribed", self._on_user_transcript)
        self._session.on("error", self._on_session_error)
        self._session.on("close", self._on_session_close)

    async def aclose(self) -> None:
        self._closed = True
        task = self._speech_task
        self._speech_task = None
        if task is not None and not task.done():
            task.cancel()
            try:
                await task
            except asyncio.CancelledError:
                pass
        try:
            self._room.off("data_received", self._on_data_received)
        except Exception:  # pragma: no cover - defensive against SDK changes
            logger.debug("voice_agent_off_failed")

    # -- outbound ----------------------------------------------------------

    async def publish(self, payload: dict[str, Any]) -> None:
        if self._closed:
            return
        try:
            await self._room.local_participant.publish_data(
                serialize_server_event(payload),
                reliable=True,
                topic=TOPIC,
            )
        except Exception as exc:  # pragma: no cover - transport failure
            logger.warning(
                "voice_agent_publish_failed",
                extra={"event": payload.get("type"), "error": type(exc).__name__},
            )

    # -- inbound -----------------------------------------------------------

    def _on_data_received(self, packet: rtc.DataPacket) -> None:
        if packet.topic != TOPIC:
            return
        asyncio.create_task(self._handle_packet(packet))

    async def _handle_packet(self, packet: rtc.DataPacket) -> None:
        try:
            message = decode_client_message(packet.data)
        except ProtocolError as exc:
            await self.publish(error_event(code=exc.code, message=exc.message))
            return

        if message.type == CAPTURE_START:
            self._capture_request = message.request_id
            await self.publish(state_event("listening"))
        elif message.type in (CAPTURE_STOP, CAPTURE_CANCEL):
            if message.request_id == self._capture_request:
                self._capture_request = None
                await self.publish(state_event("idle"))
        elif message.type == SPEAK:
            assert message.request_id is not None and message.text is not None
            await self._start_speech(message.request_id, message.text)
        elif message.type == SPEAK_STOP and message.request_id == self._speech_request:
            await self._stop_speech()
        elif message.type == PING:
            await self.publish(state_event("idle"))

    # -- transcription -----------------------------------------------------

    def _on_user_transcript(self, event: UserInputTranscribedEvent) -> None:
        request_id = self._capture_request
        if not request_id:
            return
        asyncio.create_task(
            self.publish(
                transcript_event(
                    request_id=request_id,
                    text=event.transcript,
                    is_final=event.is_final,
                    language=getattr(event, "language", None),
                )
            )
        )

    # -- speech ------------------------------------------------------------

    async def _start_speech(self, request_id: str, text: str) -> None:
        await self._stop_speech()
        self._speech_request = request_id
        await self.publish(speech_started_event(request_id=request_id))

        async def run() -> None:
            status = "error"
            try:
                handle = self._session.say(text, allow_interruptions=True)
                await handle.wait_for_playout()
                status = "interrupted" if handle.interrupted else "completed"
            except asyncio.CancelledError:
                status = "interrupted"
                raise
            except Exception as exc:  # pragma: no cover - provider failure
                logger.error(
                    "voice_agent_speech_failed",
                    extra={"request_id": request_id, "error": type(exc).__name__},
                )
            finally:
                if self._speech_request == request_id:
                    self._speech_request = None
                await self.publish(
                    speech_done_event(request_id=request_id, status=status)
                )

        self._speech_task = asyncio.create_task(run())

    async def _stop_speech(self) -> None:
        # Let the in-flight speech task finish naturally. It owns the single
        # ``speech.done`` event for its request id, which avoids double events.
        self._speech_request = None
        try:
            self._session.interrupt()
        except Exception as exc:  # pragma: no cover - SDK/framework failure
            logger.debug(
                "voice_agent_interrupt_failed", extra={"error": type(exc).__name__}
            )

    # -- errors ------------------------------------------------------------

    def _on_session_error(self, event: ErrorEvent) -> None:
        logger.error(
            "voice_agent_session_error",
            extra={
                "source": type(event.source).__name__,
                "recoverable": bool(event.error.recoverable),
                "error": type(event.error).__name__,
            },
        )
        # Keep the transport alive; the app decides how to recover the turn.
        if not event.error.recoverable:
            event.error.recoverable = True
        asyncio.create_task(
            self.publish(
                error_event(
                    code="agent_error",
                    message="The voice service had a problem. Please try again.",
                )
            )
        )

    def _on_session_close(self, event: Any) -> None:
        logger.info(
            "voice_agent_session_closed",
            extra={"reason": str(getattr(event, "reason", "unknown"))},
        )


def build_speech_engine():
    """Select one configured provider. Never redirect speech on failure."""
    eleven_id = os.getenv("NIMMY_ELEVEN_VOICE_ID", "").strip()
    if not eleven_id:
        return inference.TTS(model=CONFIG.tts_model, voice=CONFIG.tts_voice)
    if not os.getenv("ELEVEN_API_KEY", "").strip():
        raise RuntimeError("Set ELEVEN_API_KEY for the configured ElevenLabs voice")
    from livekit.plugins import elevenlabs

    return elevenlabs.TTS(voice_id=eleven_id, model="eleven_multilingual_v2")


server = AgentServer()


@server.rtc_session(agent_name=CONFIG.agent_name)
async def nimmy_voice_session(ctx: agents.JobContext) -> None:
    """One LiveKit job == one Nimmy voice session."""

    session = AgentSession(
        stt=inference.STT(
            model=CONFIG.stt_model,
            language=CONFIG.stt_language,
        ),
        tts=build_speech_engine(),
        turn_handling=TurnHandlingOptions(
            turn_detection=inference.TurnDetector(),
        ),
    )

    bridge = SessionBridge(room=ctx.room, session=session)
    bridge.register()

    async def shutdown() -> None:
        await bridge.aclose()

    ctx.add_shutdown_callback(shutdown)

    await session.start(
        room=ctx.room,
        agent=NimmyVoiceAgent(),
    )

    logger.info(
        "voice_agent_ready",
        extra={
            "agent_name": CONFIG.agent_name,
            "room": ctx.room.name,
            "has_job_metadata": bool(
                getattr(getattr(ctx, "job", None), "metadata", "")
            ),
        },
    )


if __name__ == "__main__":
    logging.basicConfig(
        level=getattr(logging, CONFIG.log_level, logging.INFO),
        format="%(asctime)s %(levelname)s %(name)s %(message)s",
    )
    agents.cli.run_app(server)
