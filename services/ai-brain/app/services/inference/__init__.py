"""Local-first inference engines for Nimmy AI Brain."""

from .base import EngineResult, InferenceEngine, to_openai_tools
from .ollama_engine import OllamaEngine
from .openai_compat_engine import OpenAICompatEngine

__all__ = [
    "EngineResult",
    "InferenceEngine",
    "OllamaEngine",
    "OpenAICompatEngine",
    "to_openai_tools",
]
