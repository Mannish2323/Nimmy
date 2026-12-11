# Reminder owner follow-up evidence — 11 December 2026

**Status: IN_PROGRESS.** This follows published combined upgrade `fecec511`.
It closes the source-level unscoped-alarm/account-transition gap and adds
startup reconciliation based on native acceptance. It also fixes the two
hosted brace lint findings and the PostgreSQL fixture CASE syntax error.

## Implemented scope

- Production Java authority and Android adapter with durable owner epochs,
  complete delivery identities, consumed revisions and scoped cleanup.
- Receiver rejection of legacy/stale/foreign/duplicate/early delivery.
- Startup restore only when native accepted time matches the current record.
- Auth cleanup barrier, captured old-owner retries and partial-bootstrap cleanup.
- Ordinary app disposal/device locking retain accepted reminder behavior.
- Explicit unavailable/uncertain outcomes and startup review warnings.

See [REMINDER_OWNERSHIP.md](../../REMINDER_OWNERSHIP.md) for the contract and
privacy/OS boundaries. No live account or production database was modified.

## Local verification

| Check | Actual result | Raw record |
| --- | --- | --- |
| Production Java authority with existing Java21 compiler, source/target17 | 16 cases, 150 assertions passed; exact Java17 APIs not established | [java-local-logic.txt](java-local-logic.txt) |
| Checked-in strict host runner, `--release 17` | Failed locally because release17 API signatures are absent; no install or fallback reported as strict pass | [java17-local-gate.txt](java17-local-gate.txt) |
| Cached pinned Dart parser/formatter | Exit 0; package-lint include unresolved locally | [dart-parse.txt](dart-parse.txt) |
| New Flutter cases | 36 written: 24 scheduler/channel, 8 auth, 4 bootstrap | Hosted execution required |
| Existing notification-outcome suite | 14 cases adapted to owner binding | Hosted execution required |

The Android workflow now runs the strict production Java harness using its
complete JDK17 before Flutter setup. It still runs analyzer, native wake checks,
the full Flutter suite and APK build. Hosted outcomes and source/artifact hashes
will be added after publishing this follow-up.

The Java store is mocked; Android APIs are not exercised by that harness.
Real PendingIntent replacement, notification display/removal, process death,
reboot, Doze, permissions and phone behavior remain unverified.
