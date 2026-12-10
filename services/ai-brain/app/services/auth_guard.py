"""
🟣 NIMMY AI Brain — Authentication & User Isolation Guard
=========================================================
Resolves the caller identity from verified Bearer credentials or, when the
development local mode is explicitly enabled, a client-selected namespace.

Security invariants:
- Never trust a client-supplied `user_id` inside JSON request bodies.
- Any supplied `Authorization` header MUST be a valid Bearer token; invalid or
  expired tokens always fail closed with HTTP 401.
- Authentication is required by default. A device ID never substitutes for
  verified credentials while authentication is required.
- Development local mode (`NIMMY_ALLOW_LOCAL_BRAIN=true`) namespaces data by
  `X-Nimmy-Device-Id`. Anyone can copy this header; it provides no access control.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from typing import Optional

import httpx
from fastapi import HTTPException, Request
from jose import JWTError, jwt

from ..config import settings

_SAFE_DEVICE_ID = re.compile(r"^[A-Za-z0-9_-]{4,64}$")


@dataclass(frozen=True)
class AuthContext:
    user_id: str
    is_authenticated: bool
    auth_mode: str  # "supabase" | "jwt" | "local"
    device_id: Optional[str] = None


def _detail(code: str, message: str) -> dict[str, str]:
    return {"code": code, "message": message}


def enforce_owner_policy(context: AuthContext) -> AuthContext:
    """Optional server-only subject allowlist; dev namespaces cannot bypass it."""
    owners = settings.NIMMY_OWNER_SUBJECTS
    if owners and (not context.is_authenticated or context.user_id not in owners):
        raise HTTPException(status_code=403, detail=_detail(
            "owner_not_allowed", "This identity is not enabled for this private Nimmy instance."
        ))
    return context


async def _verify_supabase_token(access_token: str) -> str:
    try:
        async with httpx.AsyncClient(timeout=8.0) as client:
            response = await client.get(
                f"{settings.SUPABASE_URL.rstrip('/')}/auth/v1/user",
                headers={
                    "apikey": settings.SUPABASE_ANON_KEY,
                    "Authorization": f"Bearer {access_token}",
                },
            )
    except httpx.HTTPError as exc:
        raise HTTPException(
            status_code=503,
            detail=_detail("auth_unreachable", "Could not verify the user with Supabase."),
        ) from exc

    if response.status_code != 200:
        raise HTTPException(
            status_code=401,
            detail=_detail("invalid_access_token", "The access token was rejected."),
        )

    try:
        user_id = response.json().get("id")
    except ValueError as exc:
        raise HTTPException(
            status_code=502,
            detail=_detail("auth_bad_response", "Supabase returned an invalid user."),
        ) from exc

    if not isinstance(user_id, str) or not user_id.strip():
        raise HTTPException(
            status_code=502,
            detail=_detail("auth_bad_response", "Supabase returned no user id."),
        )
    return user_id.strip()


def _verify_local_jwt(access_token: str) -> str:
    secret = settings.JWT_SECRET.strip()
    if not secret:
        raise HTTPException(
            status_code=401,
            detail=_detail("invalid_access_token", "Bearer token could not be verified."),
        )
    try:
        claims = jwt.decode(access_token, secret, algorithms=["HS256"])
    except JWTError as exc:
        raise HTTPException(
            status_code=401,
            detail=_detail("invalid_access_token", "The access token is invalid or expired."),
        ) from exc

    sub = claims.get("sub")
    if not isinstance(sub, str) or not sub.strip():
        raise HTTPException(
            status_code=401,
            detail=_detail("invalid_access_token", "Token subject claim is missing."),
        )
    return sub.strip()


async def resolve_auth_context(request: Request) -> AuthContext:
    """Resolve verified identity, or an explicitly opted-in dev namespace."""
    raw_header = request.headers.get("authorization")
    header = (raw_header or "").strip()
    raw_device = request.headers.get("x-nimmy-device-id", "").strip()

    if raw_header is not None:
        if not header.lower().startswith("bearer "):
            raise HTTPException(
                status_code=401,
                detail=_detail("invalid_auth_scheme", "Expected a Bearer token."),
            )
        token = header[7:].strip()
        if not token:
            raise HTTPException(
                status_code=401,
                detail=_detail("missing_access_token", "Bearer token is empty."),
            )

        if settings.SUPABASE_URL and settings.SUPABASE_ANON_KEY:
            user_id = await _verify_supabase_token(token)
            return enforce_owner_policy(AuthContext(
                user_id=user_id,
                is_authenticated=True,
                auth_mode="supabase",
                device_id=raw_device or None,
            ))

        user_id = _verify_local_jwt(token)
        return enforce_owner_policy(AuthContext(
            user_id=user_id,
            is_authenticated=True,
            auth_mode="jwt",
            device_id=raw_device or None,
        ))

    if not settings.NIMMY_ALLOW_LOCAL_BRAIN:
        raise HTTPException(
            status_code=401,
            detail=_detail(
                "authentication_required",
                "Authentication is required. Provide a valid Bearer token.",
            ),
        )

    if raw_device:
        if not _SAFE_DEVICE_ID.match(raw_device):
            raise HTTPException(
                status_code=400,
                detail=_detail(
                    "invalid_device_id",
                    "X-Nimmy-Device-Id must be 4-64 alphanumeric, '-' or '_' characters.",
                ),
            )
        return enforce_owner_policy(AuthContext(
            user_id=f"local-{raw_device}",
            is_authenticated=False,
            auth_mode="local",
            device_id=raw_device,
        ))

    return enforce_owner_policy(AuthContext(
        user_id="local-default",
        is_authenticated=False,
        auth_mode="local",
        device_id=None,
    ))
