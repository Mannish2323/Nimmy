"""Nimmy voice wire protocol.

The Flutter client and the LiveKit agent exchange small JSON packets on the
``nimmy.voice`` data topic. This module is deliberately free of LiveKit and
provider imports so the contract can be unit-tested without network access or
credentials.

Design rules:

* Transport only. The packet carries transcripts, speech requests, and
  transport state. It never carries a tool call, an authorization decision, or
  a database mutation. Nimmy's controlled tool registry stays in the app.
* Text is bounded so a client cannot exhaust agent memory or TTS quota.
* Unknown fields are ignored; unknown message types and versions are rejected
  with a structured error instead of being guessed at.
"""

from __future__ import annotations

import json
import re
from dataclasses import dataclass
from typing import Any, Mapping

PROTOCOL_VERSION = 1
TOPIC = "nimmy.voice"

# Leave transport-header space within LiveKit's reliable packet limit.
MAX_PACKET_BYTES = 15 * 1024
MAX_SPEAK_CHARS = 1200
MAX_TRANSCRIPT_CHARS = 8000
_REQUEST_ID_PATTERN = re.compile(r"^[A-Za-z0-9_-]{1,64}$")
_DEVICE_ID_PATTERN = re.compile(r"^[A-Za-z0-9_-]{8,64}$")

CAPTURE_START = "capture.start"
CAPTURE_STOP = "capture.stop"
CAPTURE_CANCEL = "capture.cancel"
SPEAK = "speak"
SPEAK_STOP = "speak.stop"
PING = "ping"

CLIENT_MESSAGE_TYPES = frozenset(
    {CAPTURE_START, CAPTURE_STOP, CAPTURE_CANCEL, SPEAK, SPEAK_STOP, PING}
)


class ProtocolError(ValueError):
    """A client packet violated the voice protocol."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


@dataclass(frozen=True)
class ClientMessage:
    type: str
    request_id: str | None = None
    text: str | None = None


def _require_request_id(value: Any) -> str:
    if not isinstance(value, str) or not _REQUEST_ID_PATTERN.match(value):
        raise ProtocolError(
            "invalid_request_id",
            "request_id must be 1-64 characters of letters, digits, '_' or '-'.",
        )
    return value


def decode_client_message(
    payload: bytes | bytearray | str | Mapping[str, Any],
) -> ClientMessage:
    """Decode and validate one client packet.

    Raises:
        ProtocolError: when the packet cannot be safely handled.
    """

    if isinstance(payload, (bytes, bytearray)):
        if len(payload) > MAX_PACKET_BYTES:
            raise ProtocolError(
                "packet_too_large",
                f"Voice packets must be at most {MAX_PACKET_BYTES} bytes.",
            )
        try:
            payload = bytes(payload).decode("utf-8")
        except UnicodeDecodeError as exc:
            raise ProtocolError(
                "invalid_encoding", "Voice packets must be UTF-8 JSON."
            ) from exc

    if isinstance(payload, str):
        if len(payload.encode("utf-8")) > MAX_PACKET_BYTES:
            raise ProtocolError(
                "packet_too_large",
                f"Voice packets must be at most {MAX_PACKET_BYTES} bytes.",
            )
        try:
            body: Any = json.loads(payload)
        except json.JSONDecodeError as exc:
            raise ProtocolError("invalid_json", "Voice packet is not valid JSON.") from exc
    elif isinstance(payload, Mapping):
        body = dict(payload)
    else:
        raise ProtocolError("invalid_payload", "Voice packet must be JSON.")

    if not isinstance(body, dict):
        raise ProtocolError("invalid_payload", "Voice packet must be a JSON object.")

    if body.get("v") != PROTOCOL_VERSION:
        raise ProtocolError(
            "unsupported_version",
            f"Unsupported voice protocol version; expected {PROTOCOL_VERSION}.",
        )

    message_type = body.get("type")
    if not isinstance(message_type, str) or message_type not in CLIENT_MESSAGE_TYPES:
        raise ProtocolError("unsupported_type", "Unsupported voice message type.")

    request_id: str | None = None
    if message_type != PING:
        request_id = _require_request_id(body.get("request_id"))

    text: str | None = None
    if message_type == SPEAK:
        raw_text = body.get("text")
        if not isinstance(raw_text, str):
            raise ProtocolError("invalid_text", "Speak packets require text.")
        text = raw_text.strip()
        if not text:
            raise ProtocolError("invalid_text", "Speak text cannot be empty.")
        if len(text) > MAX_SPEAK_CHARS:
            raise ProtocolError(
                "text_too_long",
                f"Speak text must be at most {MAX_SPEAK_CHARS} characters.",
            )

    return ClientMessage(type=message_type, request_id=request_id, text=text)


def validate_device_id(value: str) -> str:
    """Validate a client-generated device id used only for local dev identity."""

    if not isinstance(value, str) or not _DEVICE_ID_PATTERN.match(value):
        raise ProtocolError(
            "invalid_device_id",
            "device id must be 8-64 characters of letters, digits, '_' or '-'.",
        )
    return value


# ---------------------------------------------------------------------------
# Server -> client event builders
# ---------------------------------------------------------------------------


def _base(event_type: str) -> dict[str, Any]:
    return {"v": PROTOCOL_VERSION, "type": event_type}


def _json_packet(payload: Mapping[str, Any]) -> str:
    # Use one serialization for sizing and sending, including JSON escaping.
    return json.dumps(payload, separators=(",", ":"), ensure_ascii=False)


def serialize_server_event(payload: Mapping[str, Any]) -> str:
    """Return exactly the bounded UTF-8 packet sent by the voice worker."""
    encoded = _json_packet(payload)
    if len(encoded.encode("utf-8")) > MAX_PACKET_BYTES:
        raise ProtocolError("packet_too_large", "Voice event exceeds the transport limit.")
    return encoded


def transcript_event(
    *,
    request_id: str,
    text: str,
    is_final: bool,
    language: str | None = None,
) -> dict[str, Any]:
    event = _base("transcript")
    event.update(
        {
            "request_id": request_id,
            "text": text[:MAX_TRANSCRIPT_CHARS],
            "final": bool(is_final),
        }
    )
    if language:
        event["language"] = language[:32]
    if len(_json_packet(event).encode("utf-8")) > MAX_PACKET_BYTES:
        # Truncate at a Unicode code-point boundary. UTF-8 bytes alone are not
        # enough: quotes, backslashes and control characters expand in JSON.
        bounded_text = event["text"]
        low, high = 0, len(bounded_text)
        while low < high:
            midpoint = (low + high + 1) // 2
            event["text"] = bounded_text[:midpoint]
            if len(_json_packet(event).encode("utf-8")) <= MAX_PACKET_BYTES:
                low = midpoint
            else:
                high = midpoint - 1
        event["text"] = bounded_text[:low]
    return event


def speech_started_event(*, request_id: str) -> dict[str, Any]:
    event = _base("speech.started")
    event["request_id"] = request_id
    return event


def speech_done_event(*, request_id: str, status: str) -> dict[str, Any]:
    if status not in {"completed", "interrupted", "error"}:
        status = "error"
    event = _base("speech.done")
    event.update({"request_id": request_id, "status": status})
    return event


def state_event(value: str) -> dict[str, Any]:
    event = _base("state")
    event["value"] = value
    return event


def error_event(
    *, code: str, message: str, request_id: str | None = None
) -> dict[str, Any]:
    event = _base("error")
    event.update({"code": code[:64], "message": message[:400]})
    if request_id:
        event["request_id"] = request_id
    return event
