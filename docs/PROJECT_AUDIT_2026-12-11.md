# Nimmy project audit and upgrade — 11 December 2026

## Outcome and scope

This upgrade audits the existing repository, fixes concrete correctness gaps,
adds the missing Master Control navigation and cloud-build path, and records
the remaining work explicitly. It is a development change on PR #8, not a claim
that the whole personal-assistant roadmap or a production release is complete.

The baseline was `651c5299e0cde3c44f419b0e5e7ff0057dc7de34`, whose reviewed tree
was subsequently published as `c3ec53de41df5e2045b5a9a50aab2e6f02e9c4f3` after
explicit user authorization. The two commits have the same full tree. Source,
tests and documentation for the follow-up upgrade are reviewed together.
Exact verification/CI/artifact records belong in the
[upgrade evidence index](evidence/2026-12-11-project-upgrade/README.md).

The [project guide](PROJECT_GUIDE.md) provides the architecture, module/function
dictionary, data vocabulary, document index and build paths.

The reviewed implementation is published as
`cf6337957bb9c9cb6ce9dc7b3427d812cb4ccea1`: **120 unique changed files** against
the pre-Master-Control source `c40b4d5`, with **678 tracked files** at this code
revision. All three hosted workflows passed, including 395 Flutter cases and
the Android debug APK build. Later evidence-only documentation preserves the
same component source trees. Exact source, component hashes, test scopes and
artifact integrity are recorded in
[final hosted results](evidence/2026-12-11-project-upgrade/final-hosted-results.json).
These software gates are closed; live-provider and physical-phone acceptance
remain separate work.

## Repository inventory

| Baseline area | Tracked files | Audit focus |
| --- | ---: | --- |
| Android app | 192 | Screens, saves, owner/auth lifecycle, native boundaries, tests |
| Web app | 46 | Real persistence, cancellation, error/response contracts, auth gap |
| AI Brain | 58 | Identity, storage/actions, model output, limits, automation/skills |
| Chat-only gateway | 6 | Existing owner/auth/provider contract and regression baseline |
| Voice worker | 8 | Transport types, Unicode packet size, worker integration |
| Go gateway | 7 | Proxy and incomplete legacy WebSocket path |
| Rust helpers | 5 | Audio numeric boundaries and actual integration scope |
| SQL migrations | 15 | Table ownership-policy coverage and real migration verification |
| Build/release scripts | 11 | Public-only cloud config, retry/provenance contracts |
| Wake tooling | 47 | Existing model evidence and still-open phone acceptance |
| Documentation/evidence | 207 | Current status versus historical checkpoints |
| Root/workflow/agent files | 25 | Repository configuration, Compose and CI |
| **Total at baseline** | **627** | Inventory is not a completion percentage |

The audit reviewed critical behavior and component boundaries, with independent
cross-review of changes. It does not assert that every historical evidence file
or every code path was independently executed. New files added in this upgrade
are recorded separately in the final changed-file evidence.

## Concrete fixes and additions

The table describes implemented source work. Passing software, deployment and
device gates are recorded separately; source presence alone is not completion.

| Area | Proven problem | Change |
| --- | --- | --- |
| Master Control | Tools scattered across screens; no central searchable directory/direct productivity tab routes | 22 catalog entries, Home/More entry, capability gates, real preference controls and routing tests |
| Typed notes | Save could confirm a different pending chat action and close after failure | Exact typed-note operation, no shared proposal confirmation, retained draft/error |
| Productivity forms | Task/project/goal/habit saves could close before storage finished | Await result, prevent duplicate submission, keep failed draft and surface error |
| Completion models | `copyWith` could not clear nullable completion dates | Explicit nullable clearing for reopened tasks/unchecked habits |
| Native reminders | Unscoped alarm payloads outlived account transitions; saved schedule flags could be stale | Durable owner/session/revision authority, scoped cleanup, auth transition barrier and startup restoration only against matching native acceptance |
| Mobile auth | Restored/rotated refresh credentials stayed stale; SDK sign-out events were ignored; deletion failures were swallowed | Serialized credential mutations, restored/refreshed session persistence, stale-owner guards, blocked-restore marker and visible cleanup retry |
| Web errors/cancellation | Auth failures were labeled offline; cancellation failures looked successful | Classified errors, exact cancellation acknowledgment, retained uncertain state/recovery |
| Web Paper | Hardcoded sample notes and reload-losing React-only writes | Backend agenda notes and bound proposal/approval/execution flow; preserve draft and retry identity |
| Web response boundary | Valid JSON with missing/wrong fields could be treated as success | Runtime shape and request/tool correlation checks, including strict boolean execution results |
| Full-backend auth | Non-object identity JSON crashed; provider outages looked like bad credentials | Shared verifier for API/voice, bounded deadline, no redirects, typed failure classes |
| Full-backend rate limits | A rotating device ID bypassed quota; bucket map could grow indefinitely | Process-local admission keyed by observed client IP, bounded map, idle pruning and capacity behavior; clients sharing an address share capacity, and trusted-proxy configuration remains a deployment responsibility |
| Gemini response handling | Thought-marked provider text could reach the user/history | Exclude thought parts and verify reply/history boundary |
| Cognitive endpoints | Empty skill arguments could crash; display strings sorted timeline events incorrectly; correction acknowledgment claimed an unperformed record change | Accept the default empty JSON object and preserve escaped/named templates, classify invalid positional templates, sort timestamps and describe actual ledger persistence |
| Voice protocol | List/dict message types raised unhandled errors; Unicode transcripts exceeded wire budget | Type checks and actual serialized UTF-8 packet sizing/truncation |
| SQL ownership | 13 product/intelligence tables lacked RLS in the migration set | Additive migration 016, owner/linked-record checks and append-only audit policies |
| Database CI | Non-empty files were reported as valid SQL | Disposable pgvector/PostgreSQL migration execution and two-owner/anonymous RLS assertions |
| Cloud APK | Helper existed but normal Actions build never accepted public cloud defines | Explicit manual cloud mode, validated public variables, literal file argument, separate artifact names/provenance |
| Development containers | Three Dockerfiles missing; web proxy targeted container-local loopback; public key mapped from ambiguous server key | Build recipes, service-DNS route, explicit anon-key mapping, loopback host ports, persistent server-data volume and optional profiles |
| Rust DSP | Full-scale negative i16 audio overflowed absolute-value calculation | Saturating peak ABI and unsigned magnitude for the noise gate |

No production database migration or provider/account setting is implied by
publishing these source changes. The database CI service is disposable, uses
synthetic owners and rolls back fixtures. Detailed private account reports are
not part of this public code/documentation change.

## How to read verification

1. **Source reviewed:** behavior and failure paths inspected; does not prove a
   compiled artifact works.
2. **Local component tests:** real implementation exercised with stated fake
   provider/platform boundaries; does not prove live credentials/hardware.
3. **Hosted regression/build:** exact checkout and component trees recorded;
   only passing jobs establish their tested scope.
4. **Live integration:** actual deployed owner login/model response and error
   cases; independent from unit mocks and a readiness response.
5. **Phone acceptance:** actual microphone, alarms, lifecycle, install/update,
   voice, wake and persistence behavior on the selected Android device.

The initial Master Control Android run failed on one test-only
`use_super_parameters` lint, before regressions/APK. It is corrected in this
upgrade. Local Flutter dependency bootstrap was previously stopped by automatic
approval review and is not retried; the cached Dart parser is not an analyzer.
Use fresh hosted results rather than prior revision pass counts.

The manual cloud build validates public config and compiles it. It does not
verify a deployed gateway, authenticate an owner, exercise Gemini, enable sync
or publish a production release. An ordinary PR APK remains local-configured.

## Remaining engineering work

| Priority / work | Current boundary | What establishes completion |
| --- | --- | --- |
| P0 — Live cloud endpoint and owner acceptance | Previously supplied origin did not answer as a gateway; current project URL needed | Reachable endpoint, real owner login, wrong-owner denial, chosen model reply, phone retry/cancel |
| P1 — Reminder device/reboot recovery | Owner binding, scoped revocation and accepted-time startup reconciliation passed hosted gates; autonomous boot/timezone restoration and recurring delivery remain absent | Owner-switch/visible-notification/OS-delivery device checks and a later reviewed reboot/recurrence policy |
| P1 — Web sign-in/session lifecycle | No complete browser Supabase sign-in/refresh provider | Actual sign-in, refresh, logout, session expiry and server owner checks |
| P1 — Safe record synchronization | Mobile/cloud/server stores are separate; sync remains paused | Durable outbox, revisions, tombstones, idempotency, conflict review, restart and cross-owner tests |
| P1 — Backup/restore/delete | General export/restore and complete owner-account deletion remain unfinished | Verified export, previewed restore/recovery, all file/record deletion and revocation evidence |
| P1 — Reminder/voice/wake/device acceptance | Host tests do not measure Android hardware behavior | Owner A/B, denied permissions, lock/background, reboot, battery saver, speech interruption and real wake measurements |
| P1 — Background recording/transcription/retention | Foreground recorder exists; backend accepts transcript text; cleanup is caller-invoked | Actual audio ingestion/STT jobs, source spans, restart-safe cleanup of files and records |
| P1 — Full AI Brain provider lifecycle | Default model/configuration and live provider compatibility need deployment selection; sequential provider/API-key fallbacks lack one end-to-end deadline and can exceed the client's wait budget | Explicit supported model, bounded total request duration, real provider call/error fixtures and measured response behavior |
| P1 — Container startup acceptance | New recipes/wiring passed hosted Compose configuration validation; image build/startup remains untested | Build each image, authenticated startup/proxy and persisted-volume restart checks |
| P2 — Durable automation | Manual `run-due` is not a continuously running worker | Leases, retries, deduplication, timezone policy, restart recovery and action receipts |
| P2 — MCP execution/integrations | Discovery/proposal support is not authorized `tools/call` execution | Registered contracts, authenticated execution, bounded outputs and actual integration receipts |
| P2 — Grounded research/files | No complete search/citation, PDF/OCR or document-ingestion pipeline | Real source acquisition, citations, deletion and adversarial document tests |
| P2 — Retrieval quality | Backend memory uses SQLite FTS/token/trigram ranking; schema presence is not an embedding pipeline | Versioned retrieval corpus, quality measurements and implemented indexing if required |
| P2 — Day planning | Existing plan-day logic can assign fixed morning slots without respecting all existing event dates/times | Date/time-aware conflict handling, owner timezone and realistic calendar fixtures |
| P2 — Legacy Go WebSocket | Missing production auth/origin/framing/write-pump behavior; logger also blocks raw upgrade | Designed authenticated transport and protocol tests, or retirement of this optional prototype |
| Release — Personal daily-use candidate | Debug artifacts and the older preview are not a signed accepted release | Signing/update plan, device matrix and seven-day owner-use report with failures/recovery |

The F01–F42 checklist is the wider acceptance backlog. Existing implemented
foundations should be reused, while gates remain open until their actual evidence
exists. No honest overall percentage follows from file count or passing unit
tests alone.

## Next work in dependency order

**First, finish the live chat connection and phone acceptance.** The upgraded
local-mode APK is built and verified against its source/digest evidence.
Establish the actual gateway URL/owner/model and test the upgraded app on the
intended phone. This gives a daily-use baseline and real failure observations.

**Second, verify reminder lifecycle on the phone and finish autonomous recovery.**
Owner binding, transition cleanup and startup reconciliation now have source and
host tests. Reboot/timezone recovery and observed inexact notification delivery
still require additional work and device evidence. Saved schedule intent and
successful notification delivery remain separate.

**Third, complete durable data behavior.** Build export/restore first, then the
outbox/revision/tombstone sync protocol and supported cloud goals/habits. Avoid
re-enabling the old sync adapter just to display a successful sync label.

**Fourth, finish browser identity and audio jobs.** Wire real web sign-in/session
refresh, then audio capture/transcription/retention with recoverable jobs and
reviewable outputs.

**Fifth, add the remaining intelligence and automation.** Grounded search/files,
authorized MCP execution, actual automation workers and model/retrieval
evaluation require concrete external contracts and durable job infrastructure.

These are multiple engineering slices with separate acceptance gates. An exact
finish date needs agreed release scope, a working deployment and the target
device; it cannot be inferred from the current repository inventory.
