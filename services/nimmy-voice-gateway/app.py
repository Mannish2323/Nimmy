"""Realtime-only Nimmy voice token gateway. Never handles model API keys."""
from __future__ import annotations

import asyncio
import base64
from dataclasses import dataclass
import json
import os
import re
from urllib.parse import urlsplit
from uuid import UUID

import httpx
from fastapi import FastAPI, Header, HTTPException, Request
from fastapi.responses import JSONResponse

# Staged byte-for-byte from the existing AI brain, not a second JWT implementation.
from livekit_tokens import TokenRateLimiter, VoiceTokenConfig, VoiceTokenError, build_voice_token

app = FastAPI(title="Nimmy Voice Gateway", docs_url=None, redoc_url=None, openapi_url=None)
app.state.rate_limit = TokenRateLimiter(limit=6)
_BEARER = re.compile(r"[A-Za-z0-9._~+/-]+=*")
_EMAIL = re.compile(r"[^\s@]+@[^\s@]+")
_HOST = re.compile(r"[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}")

def problem(status: int, code: str, message: str) -> HTTPException:
    return HTTPException(status_code=status, detail={"code":code, "message":message})

def origin(value: str, scheme: str) -> bool:
    if any(c.isspace() or ord(c) < 32 for c in value):
        return False
    try:
        u = urlsplit(value)
        return bool(u.scheme == scheme and u.hostname and _HOST.fullmatch(u.hostname)
                    and not u.username and not u.password and not u.query and not u.fragment
                    and u.path in ("", "/") and u.port in (None,443)
                    and not u.hostname.endswith(".localhost"))
    except ValueError:
        return False

def public_key(value: str) -> bool:
    if re.fullmatch(r"sb_publishable_[A-Za-z0-9_-]+", value):
        return True
    try:
        a, b, c = value.split(".")
        if not all(re.fullmatch(r"[A-Za-z0-9_-]+", x) for x in (a,b,c)):
            return False
        payload = json.loads(base64.urlsafe_b64decode(b + "=" * (-len(b) % 4)))
        return isinstance(payload, dict) and payload.get("role") == "anon"
    except (ValueError, UnicodeError, TypeError):
        return False

def normalized_uuid(value: object) -> str | None:
    try:
        if not isinstance(value, str): return None
        result = str(UUID(value))
        return result if result == value.lower() else None
    except (ValueError, AttributeError):
        return None

@dataclass(frozen=True)
class Config:
    supabase_url: str
    supabase_key: str
    owner_email: str
    owner_subject: str
    livekit_url: str
    livekit_key: str
    livekit_secret: str
    ttl: int

    @classmethod
    def read(cls):
        env = lambda name: os.getenv(name, "").strip()
        try: ttl = int(os.getenv("NIMMY_VOICE_TOKEN_TTL_SECONDS", "300"))
        except ValueError: ttl = 0
        return cls(env("SUPABASE_URL").rstrip("/"),
                   env("SUPABASE_PUBLISHABLE_KEY") or env("SUPABASE_ANON_KEY"),
                   env("NIMMY_OWNER_EMAIL").casefold(),
                   env("NIMMY_OWNER_SUBJECT"),
                   env("LIVEKIT_URL").rstrip("/"), env("LIVEKIT_API_KEY"),
                   env("LIVEKIT_API_SECRET"), ttl)

    def errors(self) -> list[str]:
        errors = []
        if not origin(self.supabase_url, "https") or not public_key(self.supabase_key):
            errors.append("auth_unconfigured")
        if not _EMAIL.fullmatch(self.owner_email) or (self.owner_subject and not normalized_uuid(self.owner_subject)):
            errors.append("owner_unconfigured")
        if not origin(self.livekit_url, "wss") or not self.livekit_key or not self.livekit_secret or not 60 <= self.ttl <= 600:
            errors.append("voice_unconfigured")
        return errors

@app.middleware("http")
async def never_cache(request: Request, call_next):
    response = await call_next(request)
    response.headers["Cache-Control"] = "no-store"
    return response

@app.get("/health")
async def health():
    return {"service": "nimmy-voice-gateway", "status": "ok"}

@app.get("/ready")
async def ready():
    errors = Config.read().errors()
    return JSONResponse(status_code=503 if errors else 200,
                        content={"status":"not_configured" if errors else "configured",
                                 "checks":errors, "live_verified":False})

@app.get("/api/v1/voice/status")
async def voice_status():
    c = Config.read()
    return {"configured":not c.errors(), "agent_name":"Nimmy",
            "local_identity_allowed":False, "token_ttl_seconds":c.ttl}

async def verified_owner(authorization: str | None, c: Config) -> str:
    parts = (authorization or "").split()
    if (len(parts) != 2 or parts[0].lower() != "bearer" or len(parts[1]) > 8192
            or not _BEARER.fullmatch(parts[1])):
        raise problem(401,"authentication_required","Sign in to use Nimmy Live.")
    if c.errors():
        raise problem(503,"voice_not_configured","Voice configuration is incomplete.")
    try:
        async with asyncio.timeout(8):
            async with httpx.AsyncClient(timeout=8, follow_redirects=False,
                transport=getattr(app.state,"test_transport",None)) as client:
                result = await client.get(c.supabase_url + "/auth/v1/user",
                    headers={"apikey":c.supabase_key,"Authorization":"Bearer "+parts[1]})
    except (httpx.HTTPError, TimeoutError):
        raise problem(503,"auth_unreachable","Authentication temporarily unavailable.") from None
    if result.status_code in (401,403):
        raise problem(401,"invalid_access_token","Sign in again.")
    if result.status_code != 200:
        raise problem(503,"auth_unreachable","Authentication temporarily unavailable.")
    try:
        data = result.json()
        user_id = normalized_uuid(data.get("id")) if isinstance(data,dict) else None
    except (ValueError, TypeError):
        user_id = None
    if not user_id:
        raise problem(502,"auth_bad_response","Authentication response incomplete.")
    email = data.get("email")
    if (data.get("is_anonymous") is not False or data.get("role") != "authenticated"
            or not isinstance(email,str) or email.casefold() != c.owner_email
            or not isinstance(data.get("email_confirmed_at"),str) or not data["email_confirmed_at"]
            or (c.owner_subject and user_id != c.owner_subject.lower())):
        raise problem(403,"owner_not_allowed","Only the verified Nimmy owner may start a call.")
    return user_id

@app.post("/api/v1/voice/token")
async def token(request: Request, authorization: str | None = Header(default=None)):
    if request.query_params.get("mode") != "realtime":
        raise problem(400,"unsupported_transport","Use Nimmy Live realtime mode.")
    config = Config.read()
    owner = await verified_owner(authorization,config)
    if not app.state.rate_limit.allow(owner):
        raise HTTPException(status_code=429,detail={"code":"rate_limited","message":"Try again later."},
                            headers={"Retry-After":"3600"})
    try:
        issued = build_voice_token(VoiceTokenConfig(
            url=config.livekit_url,api_key=config.livekit_key,api_secret=config.livekit_secret,
            agent_name="Nimmy",ttl_seconds=config.ttl), user_id=owner)
    except VoiceTokenError:
        raise problem(503,"voice_not_configured","Could not create a voice session.") from None
    except Exception:
        raise problem(503,"token_unavailable","Could not create a voice session.") from None
    return {"url":issued.url,"token":issued.token,"room":issued.room,
            "identity":issued.identity,"agent_name":issued.agent_name,
            "expires_at":issued.expires_at.isoformat()}
