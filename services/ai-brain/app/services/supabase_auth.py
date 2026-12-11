"""Fail-closed Supabase identity verification shared by API and voice auth.

This module has no application configuration or database imports. Only a
successful, non-anonymous identity response is authentication evidence; an
upstream outage must not be reported as an invalid user credential.
"""

from __future__ import annotations

import asyncio
import re

import httpx
from fastapi import HTTPException

AUTH_TIMEOUT_SECONDS = 8.0
_SUBJECT = re.compile(r"[A-Za-z0-9_-]{1,128}")


def _problem(status: int, code: str, message: str) -> HTTPException:
    return HTTPException(status_code=status, detail={"code": code, "message": message})


async def verify_supabase_user(
    access_token: str, *, supabase_url: str, public_key: str
) -> str:
    """Verify one token without forwarding credentials through redirects."""
    try:
        # HTTPX timeouts bound individual operations. This deadline also caps
        # a response that keeps sending small amounts of data indefinitely.
        async with asyncio.timeout(AUTH_TIMEOUT_SECONDS):
            async with httpx.AsyncClient(
                timeout=AUTH_TIMEOUT_SECONDS, follow_redirects=False
            ) as client:
                response = await client.get(
                    f"{supabase_url.rstrip('/')}/auth/v1/user",
                    headers={
                        "apikey": public_key,
                        "Authorization": f"Bearer {access_token}",
                    },
                )
    except (httpx.HTTPError, httpx.InvalidURL, TimeoutError):
        # Do not expose exception text, URLs, tokens or the upstream body.
        raise _problem(
            503, "auth_unreachable", "Authentication is temporarily unavailable."
        ) from None

    if response.status_code in {401, 403}:
        raise _problem(
            401, "invalid_access_token", "The access token was rejected."
        )
    if response.status_code != 200:
        raise _problem(
            503, "auth_unreachable", "Authentication is temporarily unavailable."
        )

    try:
        identity = response.json()
    except ValueError:
        identity = None
    if not isinstance(identity, dict):
        raise _problem(
            502, "auth_bad_response", "The authentication response was incomplete."
        )

    user_id = identity.get("id")
    anonymous = identity.get("is_anonymous", False)
    if (
        not isinstance(user_id, str)
        or not _SUBJECT.fullmatch(user_id)
        or not isinstance(anonymous, bool)
    ):
        raise _problem(
            502, "auth_bad_response", "The authentication response was incomplete."
        )
    if anonymous:
        raise _problem(
            403, "anonymous_not_allowed", "Sign in with a non-anonymous account."
        )
    return user_id
