# Project upgrade evidence — 11 December 2026

**Software verification: PASSED for reviewed code `cf63379`.** All three hosted
workflows passed, and a local-mode Android debug APK was built. Live provider,
physical-phone and wider roadmap acceptance remain in progress. This report
distinguishes those gates from the completed source/software upgrade.

## Final verified code and artifact

- Reviewed code source: `cf6337957bb9c9cb6ce9dc7b3427d812cb4ccea1`.
- Full tree: `a149763aef5036d136476d6fe1e9134f89c432b0`.
- Android PR merge checkout: `ab19371be2fecaede03ccbf1d22148f51a212e2e`.
- Matching mobile tree: `502a07997a8d2bff662e2992f74d9256e0cfb2fd`.
- [Fixed-source change inventory](final-changed-files.txt): 120 unique changed
  files versus the pre-Master-Control source `c40b4d5`; 678 tracked files at
  the reviewed code revision. Later evidence-only edits do not alter components.
- [Machine-readable final results](final-hosted-results.json) record component
  hashes, workflow/job IDs, actual scopes, archive/APK hashes and limitations.

| Hosted gate | Verified result |
| --- | --- |
| Android analyzer | Clean, no issues |
| Flutter regression suite | 395 passed |
| Strict JDK17 reminder authority | 16 cases, 150 assertions passed |
| Native wake/audio frontend | 47 host checks passed, including real ONNX parity |
| Android debug APK | Built on attempt 1 |
| AI Brain | 231 passed, four deprecation warnings |
| Web | 40 passed; lint and Next.js/TypeScript build passed |
| Voice protocol | 26 passed |
| Rust | 13 passed |
| Go | Compiled; no test files |
| PostgreSQL | All migrations, four static checks and actual two-owner/anonymous RLS assertions passed |
| Compose | All optional profiles passed configuration validation; images were not started |
| Stateless gateway | 97 passed, one upstream deprecation warning |
| Build/probe helpers | 10 cloud-config, 9 probe-helper and 12 Android build-helper cases passed |

Runs: [Android](https://github.com/Mannish2323/Nimmy/actions/runs/48711187077),
[general CI](https://github.com/Mannish2323/Nimmy/actions/runs/48711187432),
[gateway](https://github.com/Mannish2323/Nimmy/actions/runs/48711187254).
Download the [APK archive](https://github.com/Mannish2323/Nimmy/actions/runs/48711187077/artifacts/16486488012)
or [verification logs](https://github.com/Mannish2323/Nimmy/actions/runs/48711187077/artifacts/16486766002).
Both Actions artifacts expire on 18 December 2026. The APK archive contains
`app-debug.apk`; its archive SHA is distinct from the APK file SHA.

APK SHA-256 recorded in the verified checks archive:

```text
07806f690dbcc93de2abbf6d34d0aa54489177ff85037216d985e2f5d18015bd
```

Both archives were independently downloaded and matched their GitHub SHA-256
digests and sizes. The APK archive contained exactly `app-debug.apk`; the
extracted **267,754,892-byte APK** matched the CI APK checksum above. The fetched
PR merge checkout's **full Git tree** also matched the reviewed code tree,
in addition to the mobile-tree record. This verifies download/source integrity,
separately from Android signature or physical-device acceptance.

The build records `build_mode=local`, `cloud_ai_configured=false` and
`live_provider_tested=false`. It is a development PR artifact, not a promoted
release. APK signature validity, in-place update compatibility and physical
installation were not independently verified in this pass. Existing local
Android inspection binaries were unavailable; no custom signature verifier or
replacement toolchain was substituted.

The pinned Flutter build succeeded with a forward-compatibility warning about
Kotlin Gradle Plugin use in `device_info_plus` and `flutter_webrtc`, plus generic
deprecated/unchecked Java API notes. Those are not compiler errors, and the log
does not identify the new reminder code as their source.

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

The initial mobile upgrade added 24 cases (6 note/completion, 7 forms, 10 auth and one
Settings warning regression), in addition to the 26 Master Control cases from
the preceding change. The reminder follow-up added 36 and the routing fix added
one more real-router case. These cases now run within the passing 395-case
hosted Flutter suite. The database workflow also passed actual migrations and
owner/anonymous SQL checks in a disposable PostgreSQL service.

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
fixes. The final verified results above supersede the failed gates in these
historical runs. Live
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
- Rust's numeric boundary fix passed the hosted Rust test job; it does not wire
  the library into Android audio.
- Actual owner login, live model output and Android voice/alarm/recording
  behavior require their own evidence.

See the [audit](../../PROJECT_AUDIT_2026-12-11.md) and
[project guide](../../PROJECT_GUIDE.md) for the full work and function map.
