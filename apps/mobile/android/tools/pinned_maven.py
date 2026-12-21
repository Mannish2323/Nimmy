"""Bounded, checksum-pinned Maven Central downloads for host wake tests."""
from __future__ import annotations

from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
import hashlib
from http.client import IncompleteRead
from pathlib import Path
import tempfile
import time
from urllib.error import HTTPError, URLError
import urllib.request

BASE_URL = "https://repo.maven.apache.org/maven2/"
ATTEMPTS = 4
MAX_DELAY = 60
RETRYABLE_HTTP = {429, 500, 502, 503, 504}


def _retry_delay(attempt: int, retry_after: str | None) -> float:
    delay = float(5 * 2 ** (attempt - 1))
    if retry_after:
        try:
            seconds = int(retry_after)
        except ValueError:
            try:
                date = parsedate_to_datetime(retry_after)
                if date.tzinfo is None:
                    date = date.replace(tzinfo=timezone.utc)
                seconds = (date - datetime.now(timezone.utc)).total_seconds()
            except (ValueError, TypeError, OverflowError):
                seconds = 0
        delay = max(delay, seconds)
    if delay > MAX_DELAY:
        raise RuntimeError("Maven requests a longer retry interval; rerun CI later.")
    return delay


def _verify(path: Path, expected: str, name: str) -> None:
    with path.open("rb") as source:
        actual = hashlib.file_digest(source, "sha256").hexdigest()
    if actual != expected:
        raise RuntimeError(f"Pinned dependency checksum mismatch: {name}")


def ensure_artifact(cache: Path, name: str, path: str, expected: str) -> Path:
    """Use a verified cache entry, or download and verify before publishing it.

    The caller provides the repository's fixed Maven paths and SHA-256 pins.
    Retry transient network/HTTP failures only. Never retry checksum failures,
    change the dependency version, switch sources, or skip wake verification.
    """
    destination = cache / name
    if destination.exists():
        _verify(destination, expected, name)
        return destination
    for attempt in range(1, ATTEMPTS + 1):
        temporary = None
        try:
            with urllib.request.urlopen(BASE_URL + path, timeout=45) as response:
                with tempfile.NamedTemporaryFile(
                    mode="wb", prefix=f".{name}.", suffix=".download",
                    dir=cache, delete=False,
                ) as output:
                    temporary = Path(output.name)
                    while chunk := response.read(1024 * 1024):
                        output.write(chunk)
            _verify(temporary, expected, name)
            temporary.replace(destination)
            return destination
        except HTTPError as error:
            retry_after = error.headers.get("Retry-After") if error.headers else None
            error.close()
            if error.code not in RETRYABLE_HTTP or attempt == ATTEMPTS:
                raise
            delay = _retry_delay(attempt, retry_after)
            reason = f"HTTP {error.code}"
        except (URLError, TimeoutError, IncompleteRead) as error:
            if attempt == ATTEMPTS:
                raise
            delay = _retry_delay(attempt, None)
            reason = type(error).__name__
        finally:
            if temporary is not None:
                temporary.unlink(missing_ok=True)
        print(f"Maven download {name}: {reason}; retry {attempt + 1}/{ATTEMPTS} in {delay:g}s", flush=True)
        time.sleep(delay)
    raise AssertionError("Unreachable retry state")
