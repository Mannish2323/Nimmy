"""Deterministic process-local admission and memory bounds; no service imports."""

import pytest

from app.services.security.rate_limiter import RateLimitConfig, RateLimiter


def test_active_limit_cannot_be_evicted_by_rotating_keys():
    now = [0.0]
    limiter = RateLimiter(
        RateLimitConfig(requests_per_minute=60, burst_size=1, max_keys=2, idle_ttl_seconds=10),
        clock=lambda: now[0],
    )
    assert limiter.check("owner-ip")[0]
    assert limiter.check("another-ip")[0]
    for number in range(100):
        allowed, wait = limiter.check(f"new-ip-{number}")
        assert not allowed and 0 < wait <= 10
    assert len(limiter._buckets) == 2
    assert not limiter.check("owner-ip")[0]
    now[0] = 1.0
    assert limiter.check("owner-ip")[0]


def test_idle_entries_are_pruned_without_resetting_active_bucket():
    now = [0.0]
    limiter = RateLimiter(
        RateLimitConfig(requests_per_minute=60, burst_size=1, max_keys=2, idle_ttl_seconds=10),
        clock=lambda: now[0],
    )
    assert limiter.check("idle-ip")[0]
    assert limiter.check("active-ip")[0]
    now[0] = 9.5
    assert limiter.check("active-ip")[0]
    now[0] = 10.0
    assert limiter.check("new-ip")[0]
    assert not limiter.check("active-ip")[0]
    assert set(limiter._buckets) == {"active-ip", "new-ip"}


def test_short_idle_ttl_cannot_reset_a_slow_refilling_quota():
    now = [0.0]
    limiter = RateLimiter(
        RateLimitConfig(requests_per_minute=1, burst_size=2, max_keys=1, idle_ttl_seconds=1),
        clock=lambda: now[0],
    )
    assert limiter.check("original")[0]
    assert limiter.check("original")[0]
    now[0] = 60.0
    assert not limiter.check("replacement")[0]
    now[0] = 120.0
    assert limiter.check("replacement")[0]
    assert len(limiter._buckets) == 1


def test_disabled_limiter_keeps_no_per_key_state():
    limiter = RateLimiter(RateLimitConfig(enabled=False, max_keys=1))
    for number in range(100):
        assert limiter.check(str(number)) == (True, 0.0)
    assert not limiter._buckets


def test_reset_and_reconfigure_release_capacity():
    config = RateLimitConfig(requests_per_minute=60, burst_size=1, max_keys=1)
    limiter = RateLimiter(config)
    assert limiter.check("first")[0]
    assert not limiter.check("second")[0]
    limiter.reset()
    assert limiter.check("second")[0]
    limiter.reconfigure(config)
    assert limiter.check("third")[0]
    assert len(limiter._buckets) == 1


@pytest.mark.parametrize("values", [
    {"requests_per_minute": 0}, {"requests_per_minute": -1},
    {"burst_size": 0}, {"max_keys": 0}, {"idle_ttl_seconds": 0},
])
def test_invalid_configuration_fails_before_requests(values):
    with pytest.raises(ValueError):
        RateLimitConfig(**values)
