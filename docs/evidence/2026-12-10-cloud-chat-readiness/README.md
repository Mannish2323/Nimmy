# Cloud chat integration evidence — 10 December 2026

**Phase 5 / F31 status: IN_PROGRESS.** This continues PR #8 from
`9a90bb13797f6b29ff4b3f90255a27f20d8891da`; its `main` base is
`d986569a544cab6410c9b8a2bdf63d05acd01fae`. This is an integration candidate,
not a completed live assistant or production release.

## Goal and implementation

Connect the existing Android local action flow to an owner-authenticated,
stateless general-chat gateway. Preserve reviewed local actions and prevent
private local records from being automatically attached to cloud conversations.

| Change | Implementation |
| --- | --- |
| Required owner/model configuration, authenticated identity, body limits and sanitized responses | `services/nimmy-cloud-gateway/app.py` |
| Distinct liveness and configuration checks; no implied live dependency proof | Gateway `/health` and `/ready` |
| Dedicated cloud history, local clarification/advice, remote action rejection | `apps/mobile/lib/core/state/nimmy_controller.dart` |
| Authenticated buffered requests, safe origin, no redirect, cancellation and 40-second receive budget | `apps/mobile/lib/core/network/api_client.dart` |
| Owner-matching token and local startup fallback for invalid cloud config | `auth_service.dart`, `app_bootstrap.dart` |
| Public-only APK fields, required HTTPS and explicit chat-only mode | `scripts/build_cloud_apk.py` |
| Redacted deployment probes; separate public/config/provider/device results | `scripts/check_cloud_gateway.py` |

[Implementation locations](implementation-locations.txt) record exact symbols
and line numbers. [Changed files](changed-files.txt) list the complete slice.

## Commands and actual results

| Command | Actual result | Raw output |
| --- | --- | --- |
| `python -m pytest tests -q` in `services/nimmy-cloud-gateway` | 97 passed, 1 warning | [Gateway](gateway-tests.txt) |
| `python3 scripts/test_build_cloud_apk.py -v` | 7 tests, OK | [Build configuration](build-config-tests.txt) |
| `python3 scripts/test_check_cloud_gateway.py -v` | 9 tests, OK | [Deployment probe](smoke-script-tests.txt) |
| Pinned Dart `format` of six changed mobile files | Syntax parsed; package-lint resolution warning | [Formatting](mobile-format.txt) |
| `git diff --check` | Exit 0, no whitespace errors | [Whitespace](diff-check.txt) |
| `NIMMY_AI_BASE_URL=https://nimmy-cloud-gateway.vercel.app python3 scripts/check_cloud_gateway.py --public-only` | Exit 1; all four public checks HTTP 404 | [Public endpoint](public-endpoint.json) |

Gateway tests run the actual ASGI routes, JSON/Pydantic validation, body-limiting
middleware and authorization decisions. Only outbound Supabase/Gemini HTTP is
mocked. They cover invalid/missing credentials, empty/wrong owner restrictions,
anonymous identity, malformed upstream responses, provider failure, overall
timeouts, per-owner process-local limits, context exclusion, thought filtering
and long/Unicode follow-up conversations. This is not a live provider test.

Runtime versions: Python 3.12.16; FastAPI 0.166.0, HTTPX 0.29.0, Pydantic 2.14.4,
pytest 9.2.0. Runtime and test direct dependencies are pinned. The warning is
Starlette's deprecation of its HTTPX TestClient integration; no skipped or
failing gateway tests were reported.

The deployment-probe tests use isolated HTTP fixtures and verify that failures
cannot become a live pass. Public-only mode sends no real owner tokens. Probe
output contains no tokens, prompts or response text. The actual previous
deployment origin was separately queried without real tokens and returned 404.

## Android and regression boundary

The mobile slice adds 21 chat-only cases and one owner-token case. They cover
privacy/history isolation, local actions, action-output refusal, real transport
cancellation, late-result suppression, length/role contracts and owner identity.
These are written tests, not an assertion they ran on this local host.

The official Flutter 3.47.2 checkout was verified at
`d3b14c876900e553bc736ca19295fc09e3853e8e`. Local tool bootstrap/dependency setup
was stopped by **automatic approval review** because it unexpectedly targeted
the link-local cloud metadata service, a credential-sensitive boundary unrelated
to this task. That request was not repeated or worked around. Read-only checks
showed that Flutter's tool stamp, engine tester and mobile package configuration
were absent. Direct Dart formatting was available and does not establish type
checking or test success.

The repository's existing `Primary Android checks` workflow is the verification
gate for the pushed code. It runs analyzer, native model checks, all Flutter tests
and the debug APK build. See the exact revision's checks on
[PR #8](https://github.com/Mannish2323/Nimmy/pull/8/checks); do not reuse earlier
PR success as evidence for these changes. This record is prepared before that
run, so no hosted result is claimed here.

The persistent AI Brain, web app, native wake model and database schemas were
not changed. Their previous results are historical; required repository CI
regressions remain authoritative for this integration.

## Independent source review

A separate review inspected gateway, mobile and helper changes. It identified
and rechecked fixes for malformed HTTP exception sanitization, real-token use in
public-only probes, invalid-cloud-origin startup failure and URL control-character
normalization. The reviewer independently ran the 7 build and 9 probe tests.
Its review found no further commit-blocking source defects; it did not certify
Flutter behavior, live authentication, deployment or a physical phone.

## Database, privacy, offline and security boundaries

- No database migration, cloud record write or cloud synchronization was made.
- Local commands retain their existing reviewed execution path. The chat-only
  service cannot receive local action receipts or invoke full-brain endpoints.
- Gateway owner and invalid-token tests use mocked upstream identities. Live
  Supabase isolation and RLS are still separate unverified gates.
- The limiter is 20 attempts/minute per owner **per process**, not a distributed
  quota or a provider billing cap.
- Public build configuration never includes provider keys, service-role keys or
  owner session tokens. No live credentials were supplied or used in this slice.
- Supabase rotated-refresh-token persistence is a pre-existing follow-up item.
- Personal API-key adapters/storage in the inherited PR require their own live
  provider and physical-device lifecycle review.

## Remaining acceptance and next steps

1. Review current Android CI analysis, full regression, native and package results.
2. Connect the actual Vercel/Supabase projects, inspect existing project settings
   and credentials, and deploy the reviewed gateway root with explicit model and
   verified owner configuration.
3. Run real unauthenticated, invalid-token, other-owner and allowed-owner probes.
4. Build with the verified public origins/key using `scripts/build_cloud_apk.py`.
5. Record phone model/Android version and actual sign-in, conversation, local
   action review, cancellation, logout, offline/retry and update behavior.

No cloud-configured APK, deployed provider response, phone installation,
whole-device wake, cloud sync, global quota enforcement or completed phase is
claimed by this evidence.
