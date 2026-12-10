# Nimmy primary development — evidence index

Date: **2026-12-10**. Base: `b9f408229a46911f74b3b00ac0b9828dc0a28fa8`.
Branch: `codex/nimmy-foundation-roadmap`. Scope: existing Flutter/Kotlin mobile
application and FastAPI backend. No second Android app is included.

## Work delivered

1. [42-item feature checklist](../FEATURE_CHECKLIST.md),
   [development roadmap](../DEVELOPMENT_ROADMAP.md), and
   [primary-source research decisions](../RESEARCH_NOTES.md).
2. Default backend authentication, loopback launcher, server-controlled MCP
   private-network policy and safe provider diagnostics.
3. Voice cancellation interface and passive permission-status corrections.
4. Deliberate sync safety gate, local bootstrap across authentication changes,
   explicit unsupported cloud goals/habits and truthful account/sync status.
5. Primary Android workflow and compatibility work, with actual test/build
   results tracked separately from the workflow definition.
6. Unsupported account deletion is exposed as unavailable, not as successful
   data erasure.
7. Existing mobile compile blockers repaired: theme/splash syntax, runtime
   values used as constants, invalid icons/enum references, missing model imports,
   logger API mismatch and analyzer-required brace/import cleanup. The unavailable
   Ideas filter is removed until a corresponding memory category exists.
8. Paper surfaces use a visible Material ink layer. Calendar and reminder-entry
   tests exercise actual scrolling/navigation instead of assuming every item
   is mounted in the initial viewport.
9. Orb motion policies stop scheduled animation work and cancel blink timers;
   the floating bubble now retains its drag gesture when the dismiss bin appears.
   Real proposal/confirmation, drag-to-bin/restore and settings-reload regressions
   exercise the repaired interactions.

## Verification summary

| Check | Actual status | Evidence |
| --- | --- | --- |
| Primary backend targeted regressions | 61 passed, 1 warning | [Backend test output](2026-12-10-backend-hardening-tests.txt) |
| Full primary backend suite | 95 passed, 3 warnings, no skips; asyncio; providers mocked | [Backend report](2026-12-10-backend-hardening.md) |
| Real loopback HTTP process | Health 200; anonymous/device-ID protected requests 401; process stopped | [Process smoke output](2026-12-10-backend-process-smoke.txt) |
| Strict mobile analyzer | Passed, no issues, exit 0 on final source | [Mobile baseline](2026-12-10-mobile-baseline.md) |
| Full primary Flutter suite | 146 passed, exit 0 on final source; host/plugin test seams | [Final test output](2026-12-10-mobile-logs/tests-full-final.txt) |
| Mobile dependency lock | Enforced resolution passed; lock hash unchanged | [Locked resolution](2026-12-10-mobile-logs/pub-get-enforced-final.txt) |
| Primary debug APK | Built successfully, exit 0; 258,084,330 bytes; hash in mobile evidence | [Mobile baseline](2026-12-10-mobile-baseline.md) |
| Initial remote GitHub Actions | Six legacy CI jobs passed, including 95 backend tests; new Android workflow's configuration failure required a follow-up fix | [GitHub CI record](2026-12-10-github-ci.md) and current PR Checks |
| Voice/permission regressions | 12 passed; platform/channel and transport test seams | Mobile baseline below |
| Storage preservation | 31 passed, including real temporary Hive close/reopen; cloud sync still disabled | [Sync safeguard report](2026-12-10-sync-safeguards.md) |
| Account deletion | 7 service tests passed; authenticated unsupported operation preserves session/tokens | [Account deletion report](2026-12-10-account-deletion.md) |
| Orb/studio regressions | 11 passed; lifecycle subset rerun after SDK API update; no physical performance claim | [Orb lifecycle report](2026-12-10-orb-lifecycle.md) |
| Material surfaces/navigation and calendar | 2 and 3 focused cases passed; actual scrolling and dismissal retained | [Surface report](2026-12-10-paper-surface.md), [calendar output](2026-12-10-calendar-tests.txt) |
| Physical Android test matrix | Not run | [QA checklist](../QA_CHECKLIST.md) |
| Live model/Supabase RLS/deployment | Not run | No external account or production deployment used |

The earlier backend counts 65/102 included Trio variants. The final reproducible
test harness explicitly selects asyncio, matching production Uvicorn; no test
functions were removed. Core tests ran in an isolated Python environment; the
full optional ML dependency stack was not installed.

Focused mobile counts above are subsets of the full 146-test suite and must not
be added to it. The final full suite was rerun after the TickerMode API update.

## Integration review

The root review checked the backend default/auth/network/logging diff and the
primary CI action pins against official GitHub tag refs. A separate scoped
review checked the storage adapter and bootstrap/account wiring. That review
found no new mutation-loss path in the guarded adapter and identified the
existing false deletion flow, which is now explicitly unavailable.

A final documentation/source review corrected the distinction between execution
receipts and the existing best-effort backend tool re-execution, and clarified
the Flutter build-time configuration mechanism. The remaining reconciliation
and account-boundary gaps are recorded below rather than described as fixed.

It also identified an unresolved owner-context boundary: device-wide records,
conversation history and pending proposals can survive an account switch while
API calls use the current account's token. F11 is a release blocker. This slice
does not claim account-scoped storage or privacy across multiple device owners.

## Behavior and migration notes

- API clients sending only device IDs now receive 401 by default. Use verified
  Bearer authentication or explicit trusted local development mode.
- Legacy backend `local-*` data is not silently migrated into authenticated
  accounts. Existing local Hive records are not assigned a new owner here.
- Cloud repository synchronization is paused. Cloud-only records are not
  downloaded, and local edits/deletions are not uploaded by that adapter.
- Configured AI requests and best-effort backend tool execution can still
  transmit context and persist server records. The client currently ignores
  execution transport failures and unsuccessful response bodies. Local success
  does not prove acknowledged reconciliation (F13/F26). Paused repository sync
  is not a network-off or all-data-on-device mode.
- Private-LAN MCP access needs server and request opt-in. Sensitive destinations
  remain blocked, but DNS check-to-connect rebinding is still unresolved.
- Account deletion remains unavailable until a real erasure path exists.

## Known release blockers

Custom wake classifier/evaluation, device voice/recording/reminder behavior,
owner lock, account/context isolation, encrypted local migration, bound approval
receipts, atomic mutation/audit, safe sync protocol, live RLS, connection-time MCP
egress enforcement, supported-model migration and a signed/observed release.
See F10–F42 for acceptance.

## Files and reproducibility

The final [changed-file manifest](2026-12-10-files-changed.txt) enumerates every
added/modified path in this development slice. Each subsystem record contains
its exact commands, raw output, test seams and scope. Git history identifies the
reviewed source revision. No whole product phase is `COMPLETE`.

Captured text logs have trailing terminal padding removed for version control;
commands, diagnostic messages, timestamps, pass/failure counts and exit statuses
are otherwise retained. This formatting normalization does not remove failed
attempts or turn partial results into completed checks.
