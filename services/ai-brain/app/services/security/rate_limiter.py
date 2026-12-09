"""Thread-safe token bucket rate limiter adapted from OpenJarvis for Nimmy."""

from __future__ import annotations

import threading
import time
from dataclasses import dataclass
from typing import Dict, Optional, Tuple


@dataclass(slots=True)
class RateLimitConfig:
    """Configuration for per-key token bucket rate limiting."""

    requests_per_minute: int = 120
    burst_size: int = 40
    enabled: bool = True


class TokenBucket:
    """Thread-safe token bucket for burst-tolerant throttling."""

    def __init__(self, rate: float, capacity: int) -> None:
        self._rate = max(0.0, rate)
        self._capacity = max(1, capacity)
        self._tokens = float(self._capacity)
        self._last_refill = time.monotonic()
        self._lock = threading.Lock()

    def consume(self, tokens: int = 1) -> Tuple[bool, float]:
        """Attempt to consume *tokens*. Returns `(allowed, retry_after_seconds)`."""
        with self._lock:
            now = time.monotonic()
            elapsed = max(0.0, now - self._last_refill)
            self._tokens = min(self._capacity, self._tokens + elapsed * self._rate)
            self._last_refill = now

            if self._tokens >= tokens:
                self._tokens -= tokens
                return True, 0.0

            wait = (tokens - self._tokens) / self._rate if self._rate > 0 else float("inf")
            return False, wait


class RateLimiter:
    """Per-key token-bucket rate limiter."""

    def __init__(self, config: Optional[RateLimitConfig] = None) -> None:
        self._config = config or RateLimitConfig()
        self._buckets: Dict[str, TokenBucket] = {}
        self._lock = threading.Lock()

    def reconfigure(self, config: RateLimitConfig) -> None:
        with self._lock:
            self._config = config
            self._buckets.clear()

    def check(self, key: str, tokens: int = 1) -> Tuple[bool, float]:
        """Check whether *key* is allowed to proceed."""
        if not self._config.enabled:
            return True, 0.0
        bucket = self._get_bucket(key)
        return bucket.consume(tokens)

    def reset(self) -> None:
        """Clear all bucket state (useful in isolated tests)."""
        with self._lock:
            self._buckets.clear()

    def _get_bucket(self, key: str) -> TokenBucket:
        with self._lock:
            bucket = self._buckets.get(key)
            if bucket is None:
                rate = self._config.requests_per_minute / 60.0
                bucket = TokenBucket(rate=rate, capacity=self._config.burst_size)
                self._buckets[key] = bucket
            return bucket
