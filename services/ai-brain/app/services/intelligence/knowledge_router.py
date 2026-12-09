"""
🟣 NIMMY Intelligence Layer — Knowledge Source Router
======================================================
Partitions queries into appropriate data sources (English, Hindi, Hinglish):
Personal -> Memory/Database; Current/Live -> Verified External APIs; Conceptual -> Foundation AI.
"""

from __future__ import annotations

from enum import Enum
from typing import Any, Dict


class KnowledgeSourceType(str, Enum):
    PERSONAL = "personal"
    CURRENT_EXTERNAL = "current_external"
    CONCEPTUAL_AI = "conceptual_ai"


class KnowledgeRouter:
    PERSONAL_KEYWORDS = [
        "my", "mera", "meri", "mere", "mujhe", "maine", "task", "todo", "kaam",
        "reminder", "yaad", "schedule", "meeting", "calendar", "note", "remember",
        "project", "goal", "habit", "nimmy", "kal kya hua", "what happened",
        "what did i do", "what should i do", "abhi kya karu", "preference",
        "profile", "plan my day", "aaj ka plan", "briefing", "audit", "recording",
    ]

    CURRENT_EXTERNAL_KEYWORDS = [
        "weather", "temperature", "mausam", "aaj ka mausam", "news", "khabar",
        "stock", "price", "score", "who is the current", "latest", "today in",
        "currency", "exchange rate", "live match",
    ]

    @classmethod
    def route_query(cls, query: str) -> Dict[str, Any]:
        q_lower = query.lower()

        if any(k in q_lower for k in cls.PERSONAL_KEYWORDS):
            return {
                "route": KnowledgeSourceType.PERSONAL,
                "target": "memory_vault_and_database",
                "requires_external_search": False,
                "provenance_needed": "user_data",
                "rationale": "Query refers to user's personal context, tasks, schedule, or memory.",
            }

        if any(k in q_lower for k in cls.CURRENT_EXTERNAL_KEYWORDS):
            return {
                "route": KnowledgeSourceType.CURRENT_EXTERNAL,
                "target": "trusted_external_api",
                "requires_external_search": True,
                "provenance_needed": "source_url_and_timestamp",
                "rationale": "Query requires verified real-time or external world information.",
            }

        return {
            "route": KnowledgeSourceType.CONCEPTUAL_AI,
            "target": "foundation_ai_knowledge",
            "requires_external_search": False,
            "provenance_needed": "ai_general_knowledge",
            "rationale": "General knowledge, language tutoring, or conceptual reasoning query.",
        }


knowledge_router = KnowledgeRouter()
