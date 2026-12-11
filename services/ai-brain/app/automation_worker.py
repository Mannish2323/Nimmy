"""Opt-in persistent-host worker. Executes reads and queues reviews, not actions."""
from __future__ import annotations

import argparse
import logging
import os
import signal
import threading
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Mapping, Protocol

log = logging.getLogger(__name__)


class DueRunner(Protocol):
    def run_due(self, *, user_id: str, max_runs: int) -> list[dict]: ...


def bounded_int(env: Mapping[str, str], key: str, default: int, low: int, high: int) -> int:
    try:
        value = int(env.get(key, str(default)))
    except (ValueError, TypeError):
        raise ValueError(f"Invalid integer setting: {key}") from None
    if not low <= value <= high:
        raise ValueError(f"Out-of-range setting: {key}")
    return value


@dataclass(frozen=True, slots=True)
class WorkerConfig:
    owners: tuple[str, ...]
    db_path: Path
    poll_seconds: int = 15
    max_runs: int = 20
    max_backoff_seconds: int = 120

    @classmethod
    def from_env(cls, env: Mapping[str, str], *, allowed_owners: tuple[str, ...],
                 db_path: str, allow_local: bool) -> WorkerConfig | None:
        enabled = env.get("NIMMY_WORKER_ENABLED", "false").strip().lower()
        if enabled == "false":
            return None
        if enabled != "true":
            raise ValueError("NIMMY_WORKER_ENABLED must be true or false")
        if allow_local or not allowed_owners:
            raise ValueError("Worker requires authenticated owner allowlist and disabled local mode")
        owners = tuple(dict.fromkeys(x.strip() for x in
                       env.get("NIMMY_WORKER_OWNER_SUBJECTS", "").split(",") if x.strip()))
        if (not owners or len(owners) > 16 or not set(owners).issubset(allowed_owners)
                or any(len(x) > 256 or any(ord(c) < 32 for c in x) for x in owners)):
            raise ValueError("Worker subjects must be an explicit subset of configured owners (1-16)")
        path = Path(db_path)
        if not path.is_absolute() or not path.is_file():
            raise ValueError("Worker requires the existing absolute persistent API database path")
        poll = bounded_int(env, "NIMMY_WORKER_POLL_SECONDS", 15, 1, 300)
        return cls(owners, path, poll,
                   bounded_int(env, "NIMMY_WORKER_MAX_RUNS", 20, 1, 100),
                   bounded_int(env, "NIMMY_WORKER_MAX_BACKOFF_SECONDS", max(120, poll), poll, 900))


class AutomationWorker:
    def __init__(self, config: WorkerConfig, runner: DueRunner, *, clock=time.monotonic):
        self.config = config
        self.runner = runner
        self.clock = clock
        self._failures = [0] * len(config.owners)
        self._next_poll = [float("-inf")] * len(config.owners)

    def tick(self, stop: threading.Event | None = None) -> tuple[int, int]:
        """Return counts only: (processed runs, owner polling failures)."""
        processed = failed = 0
        for slot, owner in enumerate(self.config.owners):
            if stop is not None and stop.is_set():
                break
            if self.clock() < self._next_poll[slot]:
                continue
            try:
                # No caller-supplied clock, no unscoped database enumeration.
                runs = self.runner.run_due(user_id=owner, max_runs=self.config.max_runs)
                processed += len(runs)
            except Exception as exc:
                failed += 1
                self._failures[slot] = min(self._failures[slot] + 1, 16)
                delay = min(self.config.max_backoff_seconds,
                            self.config.poll_seconds * (2 ** (self._failures[slot] - 1)))
                self._next_poll[slot] = self.clock() + delay
                # Never log exception messages, subjects, credentials or workflow contents.
                log.warning("Workflow poll failed for owner slot %d (%s); retry in %ds",
                            slot, type(exc).__name__, delay)
            else:
                self._failures[slot] = 0
                self._next_poll[slot] = self.clock() + self.config.poll_seconds
        if processed:
            log.info("Processed %d workflow runs (reads or proposals only)", processed)
        return processed, failed

    def run(self, stop: threading.Event) -> None:
        while not stop.is_set():
            self.tick(stop)
            if stop.is_set():
                return
            delay = max(0.05, min(self._next_poll) - self.clock())
            stop.wait(delay)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--once", action="store_true", help="Poll each configured owner once")
    mode.add_argument("--check-config", action="store_true", help="Validate configuration without opening the database")
    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")
    try:
        from .config import settings
        config = WorkerConfig.from_env(os.environ, allowed_owners=settings.NIMMY_OWNER_SUBJECTS,
                                       db_path=settings.NIMMY_DB_PATH, allow_local=settings.NIMMY_ALLOW_LOCAL_BRAIN)
    except Exception as exc:
        log.error("Worker configuration rejected (%s)", type(exc).__name__)
        return 2
    if config is None:
        log.info("Workflow worker disabled")
        return 0 if not args.once and not args.check_config else 2
    if args.check_config:
        log.info("Worker configuration accepted for %d owner slot(s)", len(config.owners))
        return 0
    try:
        from .services.automation.scheduler import automation_engine
        worker = AutomationWorker(config, automation_engine)
    except Exception as exc:
        log.error("Worker initialization failed (%s)", type(exc).__name__)
        return 2
    if args.once:
        _, failed = worker.tick()
        return int(bool(failed))
    stop = threading.Event()
    signal.signal(signal.SIGINT, lambda *_: stop.set())
    signal.signal(signal.SIGTERM, lambda *_: stop.set())
    worker.run(stop)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
