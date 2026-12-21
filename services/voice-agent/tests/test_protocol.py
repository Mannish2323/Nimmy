"""Unit tests for the dependency-free voice protocol and config."""

from __future__ import annotations

import json

import pytest

from app.config import (
    DEFAULT_AGENT_NAME,
    DEFAULT_STT_MODEL,
    DEFAULT_TTS_MODEL,
    load_config,
)
from app.protocol import (
    CAPTURE_START,
    CAPTURE_STOP,
    MAX_PACKET_BYTES,
    MAX_SPEAK_CHARS,
    PING,
    PROTOCOL_VERSION,
    SPEAK,
    ProtocolError,
    decode_client_message,
    error_event,
    serialize_server_event,
    speech_done_event,
    state_event,
    transcript_event,
    validate_device_id,
)


def packet(**fields):
    body = {"v": PROTOCOL_VERSION}
    body.update(fields)
    return json.dumps(body).encode("utf-8")


def test_capture_start_round_trip():
    message = decode_client_message(packet(type=CAPTURE_START, request_id="req-1"))
    assert message.type == CAPTURE_START
    assert message.request_id == "req-1"
    assert message.text is None


def test_capture_stop_accepts_str_payload():
    message = decode_client_message(
        json.dumps({"v": 1, "type": CAPTURE_STOP, "request_id": "abc_2"})
    )
    assert message.type == CAPTURE_STOP
    assert message.request_id == "abc_2"


def test_speak_trims_text():
    message = decode_client_message(
        packet(type=SPEAK, request_id="speak-1", text="  Reminder created.  ")
    )
    assert message.text == "Reminder created."


def test_ping_does_not_require_request_id():
    message = decode_client_message(packet(type=PING))
    assert message.type == PING
    assert message.request_id is None


@pytest.mark.parametrize(
    "payload, code",
    [
        (b"not-json", "invalid_json"),
        (b"\xff\xfe", "invalid_encoding"),
        (json.dumps({"v": 2, "type": PING}), "unsupported_version"),
        (json.dumps({"v": 1, "type": "db.delete_all"}), "unsupported_type"),
        (
            json.dumps({"v": 1, "type": CAPTURE_START, "request_id": "../etc"}),
            "invalid_request_id",
        ),
        (
            json.dumps({"v": 1, "type": SPEAK, "request_id": "x", "text": "   "}),
            "invalid_text",
        ),
        (
            json.dumps(
                {
                    "v": 1,
                    "type": SPEAK,
                    "request_id": "x",
                    "text": "a" * (MAX_SPEAK_CHARS + 1),
                }
            ),
            "text_too_long",
        ),
    ],
)
def test_invalid_packets_are_rejected(payload, code):
    with pytest.raises(ProtocolError) as excinfo:
        decode_client_message(payload)
    assert excinfo.value.code == code


def test_oversized_packet_is_rejected():
    payload = b'{"v":1,"type":"ping","pad":"' + b"a" * MAX_PACKET_BYTES + b'"}'
    with pytest.raises(ProtocolError) as excinfo:
        decode_client_message(payload)
    assert excinfo.value.code == "packet_too_large"


@pytest.mark.parametrize("message_type", [[], {}, 42, True, None])
def test_non_string_message_type_is_a_structured_protocol_error(message_type):
    with pytest.raises(ProtocolError) as excinfo:
        decode_client_message(packet(type=message_type))
    assert excinfo.value.code == "unsupported_type"


@pytest.mark.parametrize("text", ["ह" * 8000, "😀" * 8000, "\u0000" * 8000, '\\"' * 4000])
def test_transcript_fits_actual_serialized_packet_budget(text):
    event = transcript_event(
        request_id="r" * 64, text=text, is_final=True, language="hi-IN"
    )
    wire = serialize_server_event(event)
    assert len(wire.encode("utf-8")) <= MAX_PACKET_BYTES
    decoded = json.loads(wire)
    assert decoded == event
    assert text.startswith(decoded["text"])
    assert decoded["text"]
    assert decoded["request_id"] == "r" * 64
    assert decoded["final"] is True
    assert decoded["language"] == "hi-IN"
    # The bound retains the longest prefix that fits with this metadata.
    if len(decoded["text"]) < min(8000, len(text)):
        decoded["text"] += text[len(decoded["text"])]
        with pytest.raises(ProtocolError):
            serialize_server_event(decoded)


def test_publisher_serializer_rejects_oversized_non_transcript_event():
    with pytest.raises(ProtocolError) as excinfo:
        serialize_server_event({"v": 1, "type": "error", "message": "x" * MAX_PACKET_BYTES})
    assert excinfo.value.code == "packet_too_large"


def test_events_are_versioned_and_bounded():
    transcript = transcript_event(
        request_id="r1", text="t" * 9000, is_final=True, language="hi"
    )
    assert transcript["v"] == PROTOCOL_VERSION
    assert transcript["type"] == "transcript"
    assert transcript["final"] is True
    assert transcript["language"] == "hi"
    assert len(transcript["text"]) == 8000

    done = speech_done_event(request_id="r1", status="not-a-real-status")
    assert done["status"] == "error"

    state = state_event("listening")
    assert state == {"v": 1, "type": "state", "value": "listening"}

    error = error_event(code="agent_error", message="x" * 500)
    assert error["message"] == "x" * 400


def test_device_id_validation():
    assert validate_device_id("abcd1234") == "abcd1234"
    with pytest.raises(ProtocolError):
        validate_device_id("short")
    with pytest.raises(ProtocolError):
        validate_device_id("bad id with spaces")


def test_config_defaults_are_stable():
    config = load_config({})
    assert config.agent_name == DEFAULT_AGENT_NAME
    assert config.stt_model == DEFAULT_STT_MODEL
    assert config.tts_model == DEFAULT_TTS_MODEL
    assert config.log_level == "INFO"


def test_config_reads_overrides_and_uppercases_log_level():
    config = load_config(
        {
            "NIMMY_VOICE_AGENT_NAME": " nimmy-staging ",
            "NIMMY_VOICE_STT_MODEL": "deepgram/nova-3",
            "NIMMY_VOICE_LOG_LEVEL": "debug",
        }
    )
    assert config.agent_name == "nimmy-staging"
    assert config.stt_model == "deepgram/nova-3"
    assert config.log_level == "DEBUG"
