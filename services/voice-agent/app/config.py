"""Environment-driven configuration for the Nimmy LiveKit voice agent.

Kept dependency-free so it can be imported and tested without installing the
LiveKit SDK. Secrets are read from the environment and never logged.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Mapping
import os

DEFAULT_AGENT_NAME = "nimmy-voice"
DEFAULT_STT_MODEL = "assemblyai/assemblyai-stt-3-7-realtime-agent"
DEFAULT_STT_LANGUAGE = "multi"
DEFAULT_TTS_MODEL = "fishaudio/s2.1-pro"
# Documented LiveKit Inference default voice for fishaudio/s2.1-pro.
DEFAULT_TTS_VOICE = "fa4c9eb3dccc4806b382b40d61c6b10a"


@dataclass(frozen=True)
class VoiceAgentConfig:
    agent_name: str = DEFAULT_AGENT_NAME
    stt_model: str = DEFAULT_STT_MODEL
    stt_language: str = DEFAULT_STT_LANGUAGE
    tts_model: str = DEFAULT_TTS_MODEL
    tts_voice: str = DEFAULT_TTS_VOICE
    log_level: str = "INFO"

    def missing_livekit_settings(self) -> tuple[str, ...]:
        """Return the LiveKit settings that must be present to connect."""

        missing: list[str] = []
        for key in ("LIVEKIT_URL", "LIVEKIT_API_KEY", "LIVEKIT_API_SECRET"):
            if not os.getenv(key, "").strip():
                missing.append(key)
        return tuple(missing)


def _env(env: Mapping[str, str], key: str, default: str) -> str:
    value = env.get(key, "")
    value = value.strip() if isinstance(value, str) else ""
    return value or default


def load_config(env: Mapping[str, str] | None = None) -> VoiceAgentConfig:
    values = os.environ if env is None else env
    return VoiceAgentConfig(
        agent_name=_env(values, "NIMMY_VOICE_AGENT_NAME", DEFAULT_AGENT_NAME),
        stt_model=_env(values, "NIMMY_VOICE_STT_MODEL", DEFAULT_STT_MODEL),
        stt_language=_env(values, "NIMMY_VOICE_STT_LANGUAGE", DEFAULT_STT_LANGUAGE),
        tts_model=_env(values, "NIMMY_VOICE_TTS_MODEL", DEFAULT_TTS_MODEL),
        tts_voice=_env(values, "NIMMY_VOICE_TTS_VOICE", DEFAULT_TTS_VOICE),
        log_level=_env(values, "NIMMY_VOICE_LOG_LEVEL", "INFO").upper(),
    )
