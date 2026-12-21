"""LiveKit access-token issuance for Nimmy.

Security contract:

* The API secret never leaves this service.
* A token grants exactly one room, one participant identity, and a short TTL.
* The token explicitly dispatches one agent for command audio or a live call.
* Authenticated users get ``user-<supabase uuid>`` identities. Local-only
  installs are allowed only when ``NIMMY_VOICE_ALLOW_LOCAL=true`` and are
  bound to a client-generated device id.
* Identity and room names use opaque ids, never emails or names.
"""

from __future__ import annotations

import json
import re
import secrets
import time
from collections import deque
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from threading import Lock
from typing import Callable, Deque

_SAFE_ID = re.compile(r"[^A-Za-z0-9_-]")
_DEVICE_ID = re.compile(r"^[A-Za-z0-9_-]{8,40}$")


class VoiceTokenError(RuntimeError):
    """Base class for voice-token failures that map to HTTP errors."""

    status_code = 400
    code = "voice_token_error"


class VoiceNotConfigured(VoiceTokenError):
    status_code = 503
    code = "voice_not_configured"


class InvalidIdentityError(VoiceTokenError):
    status_code = 401
    code = "invalid_identity"


@dataclass(frozen=True)
class VoiceTokenConfig:
    url: str
    api_key: str
    api_secret: str
    agent_name: str = "nimmy-voice"
    ttl_seconds: int = 600

    def validate(self) -> None:
        missing = [
            name
            for name, value in (
                ("LIVEKIT_URL", self.url),
                ("LIVEKIT_API_KEY", self.api_key),
                ("LIVEKIT_API_SECRET", self.api_secret),
            )
            if not value.strip()
        ]
        if missing:
            raise VoiceNotConfigured(
                "Voice transport is not configured: " + ", ".join(missing)
            )
        if not 60 <= self.ttl_seconds <= 3600:
            raise VoiceNotConfigured(
                "NIMMY_VOICE_TOKEN_TTL_SECONDS must be between 60 and 3600."
            )

    @property
    def configured(self) -> bool:
        return bool(
            self.url.strip() and self.api_key.strip() and self.api_secret.strip()
        )


@dataclass(frozen=True)
class VoiceToken:
    url: str
    token: str
    room: str
    identity: str
    agent_name: str
    expires_at: datetime


def resolve_identity(*, user_id: str | None, device_id: str | None) -> str:
    """Build an opaque participant identity.

    Supabase user ids are UUIDs. Anything unsafe is stripped before it reaches
    LiveKit logs. A local install must present a valid device id.
    """

    if user_id:
        safe = _SAFE_ID.sub("", user_id)[:64]
        if not safe:
            raise InvalidIdentityError("The authenticated user id is invalid.")
        return f"user-{safe}"

    device = (device_id or "").strip()
    if not _DEVICE_ID.match(device):
        raise InvalidIdentityError(
            "A valid X-Nimmy-Device-Id header is required for local voice access."
        )
    return f"local-{device}"


def build_voice_token(
    config: VoiceTokenConfig,
    *,
    user_id: str | None,
    device_id: str | None = None,
) -> VoiceToken:
    """Mint one short-lived, room-scoped LiveKit token."""

    config.validate()
    realtime = config.agent_name == "Nimmy"
    if realtime and not user_id:
        raise InvalidIdentityError("A signed-in identity is required for Gemini Live.")
    identity = resolve_identity(user_id=user_id, device_id=device_id)
    room = f"nimmy-{identity}-{secrets.token_hex(4)}"
    expires_at = datetime.now(timezone.utc) + timedelta(seconds=config.ttl_seconds)

    # Imported lazily so the rest of the AI brain can boot even when the
    # optional voice dependency is not installed.
    from livekit import api

    token = (
        api.AccessToken(config.api_key, config.api_secret)
        .with_identity(identity)
        .with_name("Nimmy")
        .with_ttl(timedelta(seconds=config.ttl_seconds))
        .with_grants(
            api.VideoGrants(
                room_join=True,
                room=room,
                can_publish=True,
                # Only the command transport needs the nimmy.voice data topic.
                can_publish_data=not realtime,
                can_publish_sources=["microphone"] if realtime else None,
                can_subscribe=True,
            )
        )
        .with_room_config(
            api.RoomConfiguration(
                agents=[
                    api.RoomAgentDispatch(
                        agent_name=config.agent_name,
                        metadata=json.dumps(
                            {"client": "nimmy-mobile"},
                            separators=(",", ":"),
                        ),
                    )
                ]
            )
        )
        .to_jwt()
    )

    return VoiceToken(
        url=config.url,
        token=token,
        room=room,
        identity=identity,
        agent_name=config.agent_name,
        expires_at=expires_at,
    )


class TokenRateLimiter:
    """In-process sliding-window limiter for token minting.

    This bounds abuse of paid inference from a single identity. Multi-instance
    deployments should also enforce a shared limit at the edge.
    """

    def __init__(
        self,
        *,
        limit: int,
        window_seconds: float = 3600.0,
        max_keys: int = 10_000,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self._limit = max(1, limit)
        self._window = window_seconds
        self._max_keys = max_keys
        self._clock = clock
        self._hits: dict[str, Deque[float]] = {}
        self._lock = Lock()

    def allow(self, key: str) -> bool:
        now = self._clock()
        with self._lock:
            if len(self._hits) >= self._max_keys and key not in self._hits:
                self._prune(now)
            queue = self._hits.setdefault(key, deque())
            while queue and now - queue[0] > self._window:
                queue.popleft()
            if len(queue) >= self._limit:
                return False
            queue.append(now)
            return True

    def _prune(self, now: float) -> None:
        stale = [
            key
            for key, queue in self._hits.items()
            if not queue or now - queue[-1] > self._window
        ]
        for key in stale:
            self._hits.pop(key, None)
