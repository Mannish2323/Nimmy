"""Query complexity analyzer and local-first routing helper adapted from OpenJarvis."""

from __future__ import annotations

import re
from dataclasses import dataclass
from typing import Dict, List, Tuple

_CODE_PATTERNS = re.compile(
    r"```|`[^`]+`|\bdef\s|\bclass\s|\bimport\s|\bfunction\s|\bconst\s|\bvar\s|\blet\s|"
    r"\bif\s*\(|->|=>|\{\s*\}|\bfor\s+\w+\s+in\s|#include",
    re.IGNORECASE,
)
_MATH_PATTERNS = re.compile(
    r"\bsolve\b|\bintegral\b|\bequation\b|\bproof\b|\bderivative\b|\bmatrix\b|"
    r"\btheorem\b|\bcalculate\b|\bcompute\b|\bsum\b|\bprobability\b",
    re.IGNORECASE,
)
_REASONING_PATTERNS = re.compile(
    r"\bexplain\b|\banalyze\b|\bcompare\b|\bwhy\b|\bstep[- ]by[- ]step\b|"
    r"\breason\b|\bthink\b|\bpros\s+and\s+cons\b|\btrade-?\s*offs?\b|\bevaluate\b",
    re.IGNORECASE,
)
_MULTI_STEP_PATTERNS = re.compile(
    r"\bstep\s*\d|\b(?:and\s+also|additionally|furthermore)\b|\b\d+\.\s",
    re.IGNORECASE | re.DOTALL,
)
_CREATIVE_PATTERNS = re.compile(
    r"\bcreate\b|\bdesign\b|\bdraft\b|\bcompose\b|\bplan\b",
    re.IGNORECASE,
)

_TOKEN_TIERS = {
    "trivial": 512,
    "simple": 900,
    "moderate": 1400,
    "complex": 2048,
    "very_complex": 4096,
}


@dataclass(frozen=True, slots=True)
class ComplexityResult:
    """Numeric complexity score and routing hints for a user query."""

    score: float
    tier: str
    suggested_max_tokens: int
    signals: Dict[str, bool]


def score_complexity(query: str) -> ComplexityResult:
    """Analyze *query* into a 0.0-1.0 complexity score and token budget."""
    text = (query or "").strip()
    length = len(text)
    has_code = bool(_CODE_PATTERNS.search(text))
    has_math = bool(_MATH_PATTERNS.search(text))
    has_reasoning = bool(_REASONING_PATTERNS.search(text))
    is_multi_step = bool(_MULTI_STEP_PATTERNS.search(text))
    is_creative = bool(_CREATIVE_PATTERNS.search(text))

    score = 0.0
    if length > 40:
        score += 0.12
    if length > 160:
        score += 0.16
    if length > 400:
        score += 0.14
    if has_code:
        score += 0.28
    if has_math:
        score += 0.22
    if has_reasoning:
        score += 0.22
    if is_multi_step:
        score += 0.18
    if is_creative:
        score += 0.10
    score = round(min(1.0, score), 3)

    if score <= 0.12:
        tier = "trivial"
    elif score <= 0.28:
        tier = "simple"
    elif score <= 0.50:
        tier = "moderate"
    elif score <= 0.75:
        tier = "complex"
    else:
        tier = "very_complex"

    return ComplexityResult(
        score=score,
        tier=tier,
        suggested_max_tokens=_TOKEN_TIERS[tier],
        signals={
            "has_code": has_code,
            "has_math": has_math,
            "has_reasoning": has_reasoning,
            "is_multi_step": is_multi_step,
            "is_creative": is_creative,
        },
    )


def rank_providers_for_complexity(
    candidates: List[Tuple[str, object, str]],
    complexity: ComplexityResult,
) -> List[Tuple[str, object, str]]:
    """Order `(kind, engine, model)` candidates based on query complexity.

    In `auto` mode when both local and cloud engines are configured:
    - Simple/trivial queries prefer local engines first to save latency/cost.
    - Complex/very_complex queries keep configured order (or cloud if local is absent).
    """
    if complexity.tier in ("trivial", "simple", "moderate"):
        return sorted(candidates, key=lambda item: 0 if item[0] in ("ollama", "openai_compat") else 1)
    return list(candidates)
