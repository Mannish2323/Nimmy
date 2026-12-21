"""Offline dispatch and SDK wiring. These tests never start a provider call."""

import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest

from app import realtime


def make_job(name="nimmy-user-test_owner-8a92e310", metadata='{"client":"nimmy-mobile"}'):
    job = SimpleNamespace(room=SimpleNamespace(name=name), metadata=metadata)
    return SimpleNamespace(job=job, room=Mock(), shutdown=Mock())


@pytest.mark.parametrize("room, metadata", [
    ("nimmy-local-device01-8a92e310", '{"client":"nimmy-mobile"}'),
    ("public-room", '{"client":"nimmy-mobile"}'),
    ("nimmy-user-owner-8a92e310", "invalid"),
    ("nimmy-user-owner-8a92e310", '{"client":"other"}'),
])
def test_invalid_job_never_opens_provider(room, metadata, monkeypatch):
    model = Mock()
    monkeypatch.setattr(realtime, "build_model", model)
    ctx = make_job(room, metadata)
    asyncio.run(realtime.nimmy_live_session(ctx))
    ctx.shutdown.assert_called_once()
    model.assert_not_called()


def test_live_call_requires_worker_key(monkeypatch):
    monkeypatch.delenv("GOOGLE_API_KEY", raising=False)
    with pytest.raises(RuntimeError, match="GOOGLE_API_KEY"):
        realtime.build_model()


def test_live_session_is_pinned_to_owner_and_aoede(monkeypatch):
    monkeypatch.setenv("GOOGLE_API_KEY", "fixture-only")
    monkeypatch.delenv("NIMMY_GEMINI_LIVE_MODEL", raising=False)
    model = Mock()
    monkeypatch.setattr(realtime.google.realtime, "RealtimeModel", model)
    session = SimpleNamespace(start=AsyncMock())
    factory = Mock(return_value=session)
    monkeypatch.setattr(realtime, "AgentSession", factory)
    ctx = make_job()
    asyncio.run(realtime.nimmy_live_session(ctx))
    ctx.shutdown.assert_not_called()
    model.assert_called_once_with(model="gemini-3.8-live", voice="Aoede", vertexai=False)
    factory.assert_called_once_with(llm=model.return_value)
    options = session.start.await_args.kwargs["room_options"]
    assert options.participant_identity == "user-test_owner"
    assert options.text_input is options.text_output is options.video_input is False
    assert options.close_on_disconnect is True
    assert session.start.await_args.kwargs["room"] is ctx.room
