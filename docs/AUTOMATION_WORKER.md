# Nimmy durable workflow worker (review candidate)

The full AI Brain now has an opt-in polling worker for a persistent Python
host sharing the same SQLite database as the API. Disabled by default.
It does not run inside the stateless Vercel chat-only gateway, install itself,
deliver notifications, or execute proposed business actions.

## Transaction contract

- Bounded batch selection and schedule advancement share an existing
  BEGIN IMMEDIATE SQLite transaction. Workers sharing that file cannot commit
  the same occurrence twice; this is not a distributed exactly-once claim.
- Nested savepoints roll back a failed rule's partial proposals/audits.
  SQLite failures roll back the batch for retry; deterministic rule errors
  stop the rule until reviewed and resumed.
- Creation and audit, pause/resume, history and advancement are atomic.
- Recurring schedules coalesce missed periods; one-shot schedules pause after
  a run. Resume can schedule a completed one-shot again.
- Live reviews defer new scheduled proposals and skills; due daily briefings
  continue. The manual endpoint is bounded at 50 runs per call.
- Rule pause/delete does not revoke a previously issued action review.
  Use the existing cancellation flow. The approval ledger remains the only
  route to business actions. Scheduler execution status describes a read or
  review preparation, not execution of that proposed action.
- Caller-provided now_iso is allowed only in explicit local development.

## Persistent-host setup

Start the reviewed API first so its database exists. Use the same absolute
NIMMY_DB_PATH and NIMMY_OWNER_SUBJECTS settings for the worker. Configure only
on an authorized persistent host, not the Vercel function.

| Setting | Requirement |
| --- | --- |
| NIMMY_WORKER_ENABLED | false by default; true opts in |
| NIMMY_WORKER_OWNER_SUBJECTS | explicit comma-separated subset of configured authenticated owners, 1–16 |
| NIMMY_DB_PATH | existing absolute persistent database file |
| NIMMY_ALLOW_LOCAL_BRAIN | false |
| NIMMY_WORKER_POLL_SECONDS | 15, range 1–300 |
| NIMMY_WORKER_MAX_RUNS | 20, range 1–100 per owner/poll |
| NIMMY_WORKER_MAX_BACKOFF_SECONDS | max(120, poll), up to 900 |

From services/ai-brain with the project's pinned Python dependencies:

```sh
python -m app.automation_worker --check-config
python -m app.automation_worker --once
python -m app.automation_worker
```

Check-config validates configuration without opening the DB. Once performs
due reads/review preparation; inspect rules first. The continuous worker
handles SIGINT/SIGTERM and finishes an entered batch before stopping.
Use a reviewed non-root service supervisor with restricted DB permissions.
Log counts and sanitized exception classes, not owner IDs or rule contents.

## Verification

Run the full AI Brain suite, including tests/test_automation_worker.py and
tests/test_automation_skills_mcp.py. The 30 focused tests previously ran in a
narrow SQLite fixture with the reviewed scheduler/worker and fake tool
boundary. Actual full-store integration CI is required. No production worker
startup, live owner authentication, or notification delivery is claimed.
