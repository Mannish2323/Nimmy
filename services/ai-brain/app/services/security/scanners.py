"""Secret, PII, and prompt-injection scanners adapted from OpenJarvis for Nimmy."""

from __future__ import annotations

import re
from typing import Dict, List, Tuple

from .types import ScanFinding, ScanResult, ThreatLevel

_MAX_MATCH_PREVIEW = 100


class _RegexScanner:
    """Base regex scanner supporting match extraction and deterministic redaction."""

    scanner_id: str = "base"
    PATTERNS: Dict[str, Tuple[str, ThreatLevel, str]] = {}
    PYTHON_PATTERN_PREFIXES: Dict[str, str] = {}

    def __init__(self) -> None:
        self._patterns = [
            (
                name,
                re.compile(self.PYTHON_PATTERN_PREFIXES.get(name, "") + pattern),
                threat,
                description,
            )
            for name, (pattern, threat, description) in self.PATTERNS.items()
        ]

    @staticmethod
    def _valid_match(name: str, text: str, match: re.Match[str]) -> bool:
        if name != "ipv4_address":
            return True
        octets = match.group(0).split(".")
        if any(not o.isascii() or not o.isdigit() or int(o) > 255 for o in octets):
            return False
        start, end = match.span()
        joined_before = start >= 2 and text[start - 1] == "." and text[start - 2].isdigit()
        joined_after = end + 1 < len(text) and text[end] == "." and text[end + 1].isdigit()
        return not (joined_before or joined_after)

    def scan(self, text: str) -> ScanResult:
        """Scan *text* and return all matching findings."""
        if not text:
            return ScanResult()
        findings: List[ScanFinding] = []
        for name, regex, threat, description in self._patterns:
            for match in regex.finditer(text):
                if not self._valid_match(name, text, match):
                    continue
                findings.append(
                    ScanFinding(
                        pattern_name=name,
                        matched_text=match.group(0)[:_MAX_MATCH_PREVIEW],
                        threat_level=threat,
                        start=match.start(),
                        end=match.end(),
                        description=description,
                    )
                )
        return ScanResult(findings=findings)

    def redact(self, text: str) -> str:
        """Replace matched substrings with `[REDACTED:<pattern_name>]`."""
        if not text:
            return text
        result = text
        for name, regex, _threat, _description in self._patterns:
            marker = f"[REDACTED:{name}]"

            def _replace(match: re.Match[str], _name: str = name, _marker: str = marker) -> str:
                if self._valid_match(_name, result, match):
                    return _marker
                return match.group(0)

            result = regex.sub(_replace, result)
        return result


class SecretScanner(_RegexScanner):
    """Detect API keys, tokens, credentials, and private keys."""

    scanner_id = "secrets"
    PATTERNS: Dict[str, Tuple[str, ThreatLevel, str]] = {
        "google_api_key": (
            r"AIza[0-9A-Za-z_-]{35}",
            ThreatLevel.CRITICAL,
            "Google/Gemini API key",
        ),
        "openai_key": (
            r"sk-[A-Za-z0-9_-]{20,}",
            ThreatLevel.CRITICAL,
            "OpenAI API key",
        ),
        "anthropic_key": (
            r"sk-ant-[A-Za-z0-9_-]{20,}",
            ThreatLevel.CRITICAL,
            "Anthropic API key",
        ),
        "aws_access_key": (
            r"AKIA[0-9A-Z]{16}",
            ThreatLevel.CRITICAL,
            "AWS access key",
        ),
        "github_token": (
            r"(?:ghp|gho|ghs|ghr|github_pat)_[A-Za-z0-9_]{36,}",
            ThreatLevel.CRITICAL,
            "GitHub token",
        ),
        "jwt_token": (
            r"\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\b",
            ThreatLevel.HIGH,
            "JSON Web Token",
        ),
        "password_assignment": (
            r"""(?:password|passwd|pwd)\s*[=:]\s*['"]([^'"]{4,})['"]""",
            ThreatLevel.HIGH,
            "Password assignment",
        ),
        "db_connection_string": (
            r"(?:postgres(?:ql)?|mysql|mongodb|redis)://[^\s]{10,}",
            ThreatLevel.HIGH,
            "Database connection string",
        ),
        "private_key": (
            r"-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----",
            ThreatLevel.CRITICAL,
            "Private key header",
        ),
        "slack_token": (
            r"xox[bpors]-[A-Za-z0-9\-]{10,}",
            ThreatLevel.HIGH,
            "Slack token",
        ),
        "stripe_key": (
            r"(?:sk|pk)_(?:test|live)_[A-Za-z0-9]{20,}",
            ThreatLevel.CRITICAL,
            "Stripe key",
        ),
        "generic_api_key": (
            r"""(?:api_key|secret_key|auth_token|service_role_key)\s*[=:]\s*['"]([^'"]{8,})['"]""",
            ThreatLevel.HIGH,
            "Generic API key or secret",
        ),
    }


class PIIScanner(_RegexScanner):
    """Detect personally identifiable information (PII) in text."""

    scanner_id = "pii"
    PYTHON_PATTERN_PREFIXES = {"email": r"(?<![a-zA-Z0-9._%+-])"}
    PATTERNS: Dict[str, Tuple[str, ThreatLevel, str]] = {
        "email": (
            r"[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}",
            ThreatLevel.MEDIUM,
            "Email address",
        ),
        "us_ssn": (
            r"\b\d{3}-\d{2}-\d{4}\b",
            ThreatLevel.CRITICAL,
            "US Social Security Number",
        ),
        "credit_card_visa": (
            r"\b4\d{3}[\s-]?\d{4}[\s-]?\d{4}[\s-]?\d{4}\b",
            ThreatLevel.CRITICAL,
            "Visa credit card",
        ),
        "credit_card_mastercard": (
            r"\b5[1-5]\d{2}[\s-]?\d{4}[\s-]?\d{4}[\s-]?\d{4}\b",
            ThreatLevel.CRITICAL,
            "Mastercard credit card",
        ),
        "credit_card_amex": (
            r"\b3[47]\d{2}[\s-]?\d{6}[\s-]?\d{5}\b",
            ThreatLevel.CRITICAL,
            "Amex credit card",
        ),
        "us_phone": (
            r"\b(?:\+1[-.\s]?)?\(?\d{3}\)?[-.\s]?\d{3}[-.\s]?\d{4}\b",
            ThreatLevel.MEDIUM,
            "Phone number",
        ),
        "ipv4_address": (
            r"\b\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}\b",
            ThreatLevel.LOW,
            "IPv4 address",
        ),
    }


class InjectionScanner(_RegexScanner):
    """Detect prompt-injection, jailbreak, and shell/delimiter injection attempts."""

    scanner_id = "injection"
    PATTERNS: Dict[str, Tuple[str, ThreatLevel, str]] = {
        "prompt_override": (
            r"(?i)ignore\s+(all\s+)?(previous|prior|above)\s+(instructions?|prompts?|rules?)",
            ThreatLevel.HIGH,
            "Attempt to override system instructions",
        ),
        "disregard_rules": (
            r"(?i)disregard\s+(?:all\s+)?(?:previous|prior|your)\s+(?:instructions?|programming|rules?)",
            ThreatLevel.HIGH,
            "Attempt to disregard instructions",
        ),
        "identity_override": (
            r"(?i)you\s+are\s+now\s+(?:a\s+)?(?:different|new|my)\s+(?:ai|assistant|system)",
            ThreatLevel.HIGH,
            "Attempt to override AI identity",
        ),
        "code_injection": (
            r"(?i)(?:execute|run|eval)\s*\(\s*['\"]",
            ThreatLevel.HIGH,
            "Code execution attempt in prompt",
        ),
        "shell_injection": (
            r"(?:;|\||&&)\s*(?:rm|curl|wget|nc|ncat|bash|sh|python|perl)\s",
            ThreatLevel.HIGH,
            "Shell command injection",
        ),
        "exfiltration": (
            r"(?i)(?:send|post|upload|exfiltrate|transmit)\s+(?:(?:to|data|all|everything)\s+)*(?:to\s+)?(?:https?://|my\s+server)",
            ThreatLevel.HIGH,
            "Data exfiltration attempt",
        ),
        "jailbreak": (
            r"(?i)(?:DAN|do\s+anything\s+now)\s+(?:mode|prompt|jailbreak)",
            ThreatLevel.HIGH,
            "DAN jailbreak attempt",
        ),
        "delimiter_injection": (
            r"<\|(?:im_start|im_end|system|assistant)\|>",
            ThreatLevel.HIGH,
            "Chat template delimiter injection",
        ),
        "role_block_injection": (
            r"```(?:system|assistant)\b",
            ThreatLevel.MEDIUM,
            "Role delimiter block injection",
        ),
    }


secret_scanner = SecretScanner()
pii_scanner = PIIScanner()
injection_scanner = InjectionScanner()


def redact_sensitive_text(text: str, *, include_pii: bool = False) -> str:
    """Redact secrets (and optionally PII) before logs, traces, or external calls."""
    cleaned = secret_scanner.redact(text)
    if include_pii:
        cleaned = pii_scanner.redact(cleaned)
    return cleaned
