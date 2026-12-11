"""Thread-safe token bucket rate limiter adapted from OpenJarvis for Nimmy."""

from __future__ import annotations

import threading
import time
from dataclasses import dataclass
from typing import Callable, Dict, Optional, Tuple


@dataclass(slots=True)
class RateLimitConfig:
    """Configuration for per-key token bucket rate limiting."""

    requests_per_minute: int = 120
    burst_size: int = 40
    enabled: bool = True
    max_keys: int = 10_000
    idle_ttl_seconds: float = 300.0

    def __post_init__(self) -> None:
        if self.requests_per_minute <= 0 or self.burst_size <= 0:
            raise ValueError("Rate and burst size must be positive; use enabled=False to disable")
        if self.max_keys <= 0 or self.idle_ttl_seconds <= 0:
            raise ValueError("Rate limiter capacity and idle lifetime must be positive")


class TokenBucket:
    """Thread-safe token bucket for burst-tolerant throttling."""

    def __init__(self, rate: float, capacity: int, *, clock: Callable[[], float] = time.monotonic) -> None:
        self._rate = max(0.0, rate)
        self._capacity = max(1, capacity)
        self._tokens = float(self._capacity)
        self._clock = clock
        self._last_refill = self._clock()
        self._lock = threading.Lock()

    def consume(self, tokens: int = 1) -> Tuple[bool, float]:
        """Attempt to consume *tokens*. Returns `(allowed, retry_after_seconds)`."""
        with self._lock:
            now = self._clock()
            elapsed = max(0.0, now - self._last_refill)
            self._tokens = min(self._capacity, self._tokens + elapsed * self._rate)
            self._last_refill = now

            if self._tokens >= tokens:
                self._tokens -= tokens
                return True, 0.0

            wait = (tokens - self._tokens) / self._rate if self._rate > 0 else float("inf")
            return False, wait


class RateLimiter:
    """Bounded process-local token buckets, with conservative admission at capacity.

    This is an instance guard, not a distributed quota. Full stores reject new
    keys until idle entries expire; rotating callers cannot evict active limits.
    """

    def __init__(self, config: Optional[RateLimitConfig] = None, *, clock: Callable[[], float] = time.monotonic) -> None:
        self._config = config or RateLimitConfig()
        self._buckets: Dict[str, TokenBucket] = {}
        self._last_seen: Dict[str, float] = {}
        self._clock = clock
        self._next_prune = 0.0
        self._lock = threading.Lock()

    def reconfigure(self, config: RateLimitConfig) -> None:
        with self._lock:
            self._config = config
            self._buckets.clear()
            self._last_seen.clear()
            self._next_prune = 0.0

    def check(self, key: str, tokens: int = 1) -> Tuple[bool, float]:
        """Check whether *key* is allowed to proceed."""
        with self._lock:
            if not self._config.enabled:
                return True, 0.0
            now = self._clock()
            # Never discard an idle bucket before it could have fully refilled.
            idle_ttl = max(
                self._config.idle_ttl_seconds,
                self._config.burst_size * 60.0 / self._config.requests_per_minute,
            )
            if now >= self._next_prune:
                stale = [key for key, seen in self._last_seen.items() if now - seen >= idle_ttl]
                for stale_key in stale:
                    self._buckets.pop(stale_key, None)
                    self._last_seen.pop(stale_key, None)
                self._next_prune = now + min(60.0, idle_ttl)
            bucket = self._buckets.get(key)
            if bucket is None:
                if len(self._buckets) >= self._config.max_keys:
                    return False, max(1.0, self._next_prune - now)
                bucket = TokenBucket(
                    rate=self._config.requests_per_minute / 60.0,
                    capacity=self._config.burst_size,
                    clock=self._clock,
                )
                self._buckets[key] = bucket
            self._last_seen[key] = now
            return bucket.consume(tokens)

    def reset(self) -> None:
        """Clear all bucket state (useful in isolated tests)."""
        with self._lock:
            self._buckets.clear()
            self._last_seen.clear()
            self._next_prune = 0.0
