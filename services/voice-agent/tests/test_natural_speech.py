import asyncio
import json
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest

from app import agent


def test_custom_voice_requires_configured_worker_key(monkeypatch):
    monkeypatch.setenv("NIMMY_ELEVEN_VOICE_ID", "test-voice")
    monkeypatch.delenv("ELEVEN_API_KEY", raising=False)
    with pytest.raises(RuntimeError, match="ELEVEN_API_KEY"):
        agent.build_speech_engine()


def test_custom_voice_selects_multilingual_engine(monkeypatch):
    from livekit.plugins import elevenlabs

    factory = Mock()
    monkeypatch.setattr(elevenlabs, "TTS", factory)
    monkeypatch.setenv("NIMMY_ELEVEN_VOICE_ID", "test-voice")
    monkeypatch.setenv("ELEVEN_API_KEY", "fixture-only")
    agent.build_speech_engine()
    factory.assert_called_once_with(voice_id="test-voice", model="eleven_multilingual_v2")


def test_stale_stop_cannot_silence_next_turn():
    async def run():
        session = Mock()
        bridge = agent.SessionBridge(room=Mock(), session=session)
        bridge.publish = AsyncMock()
        bridge._speech_request = "current"
        bridge._capture_request = "current"

        async def send(kind, turn):
            await bridge._handle_packet(SimpleNamespace(
                data=json.dumps(dict(v=1, type=kind, request_id=turn)).encode()
            ))

        await send("capture.cancel", "old")
        await send("speak.stop", "old")
        assert bridge._capture_request == "current"
        assert bridge._speech_request == "current"
        session.interrupt.assert_not_called()
        await send("speak.stop", "current")
        session.interrupt.assert_called_once()
        await send("capture.cancel", "current")
        assert bridge._capture_request is None

    asyncio.run(run())
