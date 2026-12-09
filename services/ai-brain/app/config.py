"""
🟣 NIMMY AI Brain — Configuration Settings
===========================================
Loads environment variables from repository root `.env` (if present) and
exposes server-side configuration. Client code never receives secrets.
"""

from __future__ import annotations

import os
from pathlib import Path
from dotenv import load_dotenv
from pydantic import BaseModel

_REPO_ROOT = Path(__file__).resolve().parents[3]
_ENV_FILE = _REPO_ROOT / ".env"
if _ENV_FILE.exists():
    load_dotenv(_ENV_FILE, override=False)


class Settings(BaseModel):
    SERVICE_NAME: str = "nimmy-ai-brain"
    VERSION: str = "2.0.0"
    HOST: str = os.getenv("HOST", "0.0.0.0")
    PORT: int = int(os.getenv("PORT", "8000"))
    DEBUG: bool = os.getenv("DEBUG", "false").lower() == "true"

    # Persistence (SQLite local store + optional Supabase cloud mirror)
    NIMMY_DB_PATH: str = os.getenv(
        "NIMMY_DB_PATH",
        str(Path(__file__).resolve().parents[1] / "data" / "nimmy_brain.db"),
    )

    # AI Model Provider (auto | ollama | openai_compat | gemini | local_nlu)
    NIMMY_LLM_PROVIDER: str = os.getenv("NIMMY_LLM_PROVIDER", "auto").strip().lower()
    GEMINI_API_KEY: str = os.getenv("GEMINI_API_KEY", "")
    GEMINI_MODEL: str = os.getenv("GEMINI_MODEL", "gemini-2.5-flash")
    OLLAMA_HOST: str = os.getenv("OLLAMA_HOST", "").strip()
    OLLAMA_MODEL: str = os.getenv("OLLAMA_MODEL", "qwen3:8b").strip()
    OPENAI_COMPAT_HOST: str = os.getenv("OPENAI_COMPAT_HOST", "").strip()
    OPENAI_COMPAT_MODEL: str = os.getenv("OPENAI_COMPAT_MODEL", "local-model").strip()
    OPENAI_COMPAT_API_KEY: str = os.getenv("OPENAI_COMPAT_API_KEY", "").strip()

    # Supabase / Vector DB
    SUPABASE_URL: str = os.getenv("SUPABASE_URL", "")
    SUPABASE_KEY: str = os.getenv("SUPABASE_KEY", "")
    SUPABASE_ANON_KEY: str = os.getenv("SUPABASE_ANON_KEY", "")

    # LiveKit voice transport (token issuer only; secrets stay server-side)
    LIVEKIT_URL: str = os.getenv("LIVEKIT_URL", "")
    LIVEKIT_API_KEY: str = os.getenv("LIVEKIT_API_KEY", "")
    LIVEKIT_API_SECRET: str = os.getenv("LIVEKIT_API_SECRET", "")
    LIVEKIT_AGENT_NAME: str = os.getenv("NIMMY_VOICE_AGENT_NAME", "nimmy-voice")
    NIMMY_VOICE_ALLOW_LOCAL: bool = (
        os.getenv("NIMMY_VOICE_ALLOW_LOCAL", "false").lower() == "true"
    )
    NIMMY_VOICE_TOKEN_TTL_SECONDS: int = int(
        os.getenv("NIMMY_VOICE_TOKEN_TTL_SECONDS", "600")
    )
    NIMMY_VOICE_TOKEN_RATE_LIMIT: int = int(
        os.getenv("NIMMY_VOICE_TOKEN_RATE_LIMIT", "30")
    )

    # Security & Local Mode
    # When NIMMY_ALLOW_LOCAL_BRAIN is true, unauthenticated requests without an
    # Authorization header are scoped to `local-<device_id>`. Any supplied
    # Bearer token is ALWAYS verified and never falls back on failure.
    NIMMY_ALLOW_LOCAL_BRAIN: bool = (
        os.getenv("NIMMY_ALLOW_LOCAL_BRAIN", "true").lower() == "true"
    )
    JWT_SECRET: str = os.getenv("JWT_SECRET", "")
    NIMMY_API_RATE_LIMIT_PER_MIN: int = int(
        os.getenv("NIMMY_API_RATE_LIMIT_PER_MIN", "120")
    )
    NIMMY_API_RATE_LIMIT_BURST: int = int(
        os.getenv("NIMMY_API_RATE_LIMIT_BURST", "40")
    )
    NIMMY_API_RATE_LIMIT_ENABLED: bool = (
        os.getenv("NIMMY_API_RATE_LIMIT_ENABLED", "true").lower() == "true"
    )
    CORS_ORIGINS: list[str] = [
        origin.strip()
        for origin in os.getenv(
            "NIMMY_CORS_ORIGINS",
            "http://localhost:3000,http://127.0.0.1:3000,http://localhost:8080,http://127.0.0.1:8080",
        ).split(",")
        if origin.strip()
    ]


settings = Settings()
