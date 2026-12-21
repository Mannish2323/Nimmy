"""Voice transport endpoints.

Issues short-lived, room-scoped LiveKit tokens. The LiveKit API secret stays in
this service and is never returned to a client.
"""

from __future__ import annotations

from dataclasses import replace

from fastapi import APIRouter, HTTPException, Request

from ..config import settings
from ..schemas import VoiceStatusResponse, VoiceTokenResponse
from ..services.livekit_tokens import (
    TokenRateLimiter,
    VoiceTokenConfig,
    VoiceTokenError,
    build_voice_token,
)

from ..services.auth_guard import AuthContext, enforce_owner_policy
from ..services.supabase_auth import verify_supabase_user

router = APIRouter()

_rate_limiter = TokenRateLimiter(limit=settings.NIMMY_VOICE_TOKEN_RATE_LIMIT)
_RATE_LIMIT_WINDOW_SECONDS = 3600


def _token_config() -> VoiceTokenConfig:
    return VoiceTokenConfig(
        url=settings.LIVEKIT_URL,
        api_key=settings.LIVEKIT_API_KEY,
        api_secret=settings.LIVEKIT_API_SECRET,
        agent_name=settings.LIVEKIT_AGENT_NAME,
        ttl_seconds=settings.NIMMY_VOICE_TOKEN_TTL_SECONDS,
    )


def _detail(code: str, message: str) -> dict[str, str]:
    return {"code": code, "message": message}


@router.get("/status", response_model=VoiceStatusResponse)
async def voice_status() -> VoiceStatusResponse:
    config = _token_config()
    return VoiceStatusResponse(
        configured=config.configured,
        agent_name=config.agent_name,
        local_identity_allowed=settings.NIMMY_VOICE_ALLOW_LOCAL,
        token_ttl_seconds=config.ttl_seconds,
    )


async def _resolve_supabase_user(request: Request) -> str | None:
    """Return the Supabase user id for a bearer token, or None without auth.

    The token is validated against Supabase Auth so this service never has to
    trust a client-supplied user id.
    """

    header = request.headers.get("authorization", "").strip()
    if not header:
        return None

    if not header.lower().startswith("bearer "):
        raise HTTPException(
            status_code=401,
            detail=_detail("invalid_auth_scheme", "Expected a Bearer token."),
        )

    access_token = header[7:].strip()
    if not access_token:
        raise HTTPException(
            status_code=401,
            detail=_detail("missing_access_token", "Bearer token is empty."),
        )

    if not settings.SUPABASE_URL or not settings.SUPABASE_ANON_KEY:
        raise HTTPException(
            status_code=503,
            detail=_detail(
                "auth_not_configured",
                "SUPABASE_URL and SUPABASE_ANON_KEY are required to verify users.",
            ),
        )

    return await verify_supabase_user(
        access_token,
        supabase_url=settings.SUPABASE_URL,
        public_key=settings.SUPABASE_ANON_KEY,
    )


@router.post("/token", response_model=VoiceTokenResponse)
async def create_voice_token(request: Request) -> VoiceTokenResponse:
    config = _token_config()
    realtime = request.query_params.get("mode") == "realtime"
    if realtime:
        # The hosted conversational agent is separate from the tool transport.
        config = replace(config, agent_name="Nimmy")
    if not config.configured:
        raise HTTPException(
            status_code=503,
            detail=_detail(
                "voice_not_configured",
                "LIVEKIT_URL, LIVEKIT_API_KEY, and LIVEKIT_API_SECRET are required.",
            ),
        )

    user_id = await _resolve_supabase_user(request)
    enforce_owner_policy(AuthContext(
        user_id=user_id or "local-voice", is_authenticated=user_id is not None,
        auth_mode="supabase" if user_id else "local",
    ))

    if user_id is None and (realtime or not settings.NIMMY_VOICE_ALLOW_LOCAL):
        raise HTTPException(
            status_code=401,
            detail=_detail(
                "authentication_required",
                "Sign in to use voice.",
            ),
        )

    try:
        issued = build_voice_token(
            config,
            user_id=user_id,
            device_id=request.headers.get("x-nimmy-device-id"),
        )
    except VoiceTokenError as exc:
        raise HTTPException(
            status_code=exc.status_code,
            detail=_detail(exc.code, str(exc)),
        ) from exc

    if not _rate_limiter.allow(issued.identity):
        raise HTTPException(
            status_code=429,
            detail=_detail(
                "rate_limited", "Too many voice sessions. Try again later."
            ),
            headers={"Retry-After": str(_RATE_LIMIT_WINDOW_SECONDS)},
        )

    return VoiceTokenResponse(
        url=issued.url,
        token=issued.token,
        room=issued.room,
        identity=issued.identity,
        agent_name=issued.agent_name,
        expires_at=issued.expires_at.isoformat(),
    )
