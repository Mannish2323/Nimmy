"""Security types shared by Nimmy's guardrails, scanners, and SSRF checks."""

from __future__ import annotations

from dataclasses import dataclass, field
from enum import Enum
from typing import List


class ThreatLevel(str, Enum):
    """Severity ordering for detected secrets, PII, or prompt injections."""

    LOW = "low"
    MEDIUM = "medium"
    HIGH = "high"
    CRITICAL = "critical"


_THREAT_RANK = {
    ThreatLevel.LOW: 1,
    ThreatLevel.MEDIUM: 2,
    ThreatLevel.HIGH: 3,
    ThreatLevel.CRITICAL: 4,
}


def max_threat(levels: List[ThreatLevel]) -> ThreatLevel:
    """Return the highest ThreatLevel in *levels*, defaulting to LOW."""
    if not levels:
        return ThreatLevel.LOW
    return max(levels, key=lambda lvl: _THREAT_RANK.get(lvl, 0))


@dataclass(frozen=True, slots=True)
class ScanFinding:
    """A single security or privacy match within scanned text."""

    pattern_name: str
    matched_text: str
    threat_level: ThreatLevel
    start: int
    end: int
    description: str


@dataclass(slots=True)
class ScanResult:
    """Outcome of scanning a piece of text."""

    findings: List[ScanFinding] = field(default_factory=list)

    @property
    def is_clean(self) -> bool:
        return len(self.findings) == 0

    @property
    def highest_threat(self) -> ThreatLevel:
        return max_threat([f.threat_level for f in self.findings])
