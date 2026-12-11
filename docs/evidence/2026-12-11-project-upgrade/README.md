# Project upgrade evidence — 11 December 2026

**Status: IN_PROGRESS.** Source fixes and local component checks are complete
for this batch. Hosted Android/full-backend/database/build gates are next.
This report distinguishes software tests from live provider and phone evidence.

## Source and review

- Baseline published commit: `c3ec53de41df5e2045b5a9a50aab2e6f02e9c4f3`.
- Baseline inventory: [627 tracked files with blob IDs](baseline-inventory.json).
- The parent Master Control tree matches reviewed local commit `651c529`.
- The user explicitly authorized reviewed code publication to `Mannish2323/Nimmy`
  and tests/builds. No private live-account report is included in this change.
- Parallel mobile/backend/web audits and independent cross-reviews identified
  and corrected extra response-shape, SQL recursion and Docker startup bugs.
- The final changed-file list and hosted source/component hashes are recorded
  with the CI outcome. No historical APK is treated as this upgrade's artifact.

## Local component evidence

| Command / scope | Result | Raw record |
| --- | --- | --- |
| Stateless cloud gateway pytest | 97 passed; one upstream deprecation warning | [gateway.txt](gateway.txt) |
| Full-brain shared auth + limiter isolated suites | 47 passed | [backend-auth-limiter.txt](backend-auth-limiter.txt) |
| Voice data protocol pytest | 26 passed | [voice-protocol.txt](voice-protocol.txt) |
| Web Node regression suites | 40 passed | [web-node.txt](web-node.txt) |
| Public cloud APK config helper | 10 passed | [cloud-build-config.txt](cloud-build-config.txt) |
| Android build retry/config-argument helper | 12 passed | [android-retry.txt](android-retry.txt) |
| Redacted live-probe helper tests | 9 passed | [cloud-probe-helper.txt](cloud-probe-helper.txt) |
| Database static policy checks | 4 passed; not SQL execution | [database-static.txt](database-static.txt) |
| Cached pinned Dart formatter on 13 new/changed mobile files | Parsed, zero formatting changes, exit 0; unresolved package-lint include warning | [mobile-parse.txt](mobile-parse.txt) |
| Full AI Brain suite in existing local environment | Blocked at import: missing `dotenv` | [backend-full-local.txt](backend-full-local.txt) |

The successful component suites total **245 test cases**, with different scopes.
They are not a substitute for the Flutter/full-application suites. Provider HTTP,
platform effects and transport responses are mocked where stated in tests.
No local Flutter bootstrap, package installation, PostgreSQL execution, Docker
image build or Rust toolchain run is claimed.

The mobile upgrade adds 24 cases (6 note/completion, 7 forms, 10 auth and one
Settings warning regression), in addition to the 26 Master Control cases from
the preceding change. Those 50 new mobile cases require hosted Flutter execution.
The database workflow now runs actual migrations and owner/anonymous SQL checks
in a disposable PostgreSQL service; its result must be collected separately.

## Hosted verification

The first Master Control run, before these follow-up fixes, was
[48705178741](https://github.com/Mannish2323/Nimmy/actions/runs/48705178741).
It failed only at a test-file `use_super_parameters` lint and skipped tests/APK.
That lint is fixed in this batch. The old result is not reported as a pass.

The batch was published as `fecec511eacf42c8ab6dd0d6fc99fb5660a6b7c0`, with
full tree `2f2162ee742f4604a564b9f9ddfd708e97d41c1b` matching the local reviewed
commit `7eca523`. [First hosted results](hosted-first-run.json) establish:

- AI Brain: **231 passed**; web: lint, **40 tests** and build passed.
- Voice: **26 passed**; Rust: **13 passed**; Go compiled (no test files).
- Compose configuration validation passed; no image/startup claim.
- All SQL migrations executed successfully; the RLS fixture hit a CASE-expression
  syntax error before its main assertions. The follow-up parenthesizes the CASE.
- Android stopped at two brace lint infos; Flutter tests/APK were skipped. Those
  lint findings are corrected in the reminder follow-up.

The [reminder-owner follow-up](../2026-12-11-reminder-owner/README.md) adds the
native ownership/startup slice, the SQL fixture correction and the analyzer
fixes. Its fresh hosted outcomes will supersede the failed gates above. Live
cloud owner/model checks, a cloud-configured APK and physical-device acceptance
remain separate gates.

## Important remaining boundaries

- Cloud record sync and browser sign-in/session refresh are unfinished.
- The reminder follow-up implements owner/startup behavior; autonomous reboot
  recovery and actual device delivery still need acceptance.
- The Docker workflow checks Compose configuration, not running image behavior.
- PostgreSQL fixtures model authenticated subjects; they do not certify a live
  Supabase project's complete grants/storage/auth configuration.
- The Go WebSocket prototype is not made functional by its Dockerfile.
- Rust's numeric boundary fix needs the hosted Rust test job; it does not wire
  the library into Android audio.
- Actual owner login, live model output and Android voice/alarm/recording
  behavior require their own evidence.

See the [audit](../../PROJECT_AUDIT_2026-12-11.md) and
[project guide](../../PROJECT_GUIDE.md) for the full work and function map.
