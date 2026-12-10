# Nimmy — feature and development checklist

Reviewed: **2026-12-10**. Scope: existing Android Flutter/Kotlin application and
FastAPI backend at baseline `b9f408229a46911f74b3b00ac0b9828dc0a28fa8`.

This is a build backlog with acceptance gates. `FIX` repairs existing behavior;
`FINISH` connects a partial implementation; `ADD` introduces missing capability;
`VERIFY` collects evidence. P0 protects buildability, identity and data. P1 makes
Nimmy useful daily. P2 adds intelligence and integrations. Suggested measurement
targets are proposed acceptance targets, not results already achieved.

## Current development slice

| ID | Kind / priority | Work | Acceptance gate | Status |
| --- | --- | --- | --- | --- |
| F01 | FIX / P0 | Primary Android build and CI | Locked dependency resolution, analyzer, full Flutter tests, debug APK on this revision; logs/artifact retained | IN_PROGRESS |
| F02 | FIX / P0 | Consistent voice stop contract | Device/LiveKit both implement `Future<bool>`; cancellation does not reconnect; native failure surfaced | IN_PROGRESS |
| F03 | FIX / P0 | Permission status without prompts | Reading status never requests microphone/notification access; only explicit request may prompt | IN_PROGRESS |
| F04 | FIX / P0 | Authenticated backend defaults | Fresh config rejects anonymous/copied-device-ID calls; valid Bearer path preserved; local mode explicit | IN_PROGRESS |
| F05 | FIX / P0 | Server-controlled MCP networking | Request cannot enable private networks without server permission; loopback/metadata/link-local/DNS failures denied | IN_PROGRESS |
| F06 | FIX / P0 | Safe provider failure logs | No keys, auth headers, private prompts or raw provider errors logged; safe diagnostics retained | IN_PROGRESS |
| F07 | FIX / P0 | Stop destructive repository sync | No automatic remote merge/upload on startup/sign-in; local edits/deletes survive; blocked adapter fails before mutation | IN_PROGRESS |
| F08 | FIX / P0 | Explicit unsupported cloud goals/habits | Reads/writes/deletes fail explicitly instead of fake empty/success results | IN_PROGRESS |
| F09 | FIX / P0 | Truthful account/sync UI | Sign-in does not imply active sync; unsupported deletion cannot report erasure | IN_PROGRESS |

The [evidence index](evidence/2026-12-10-foundation.md) records the narrower checks
actually run. Feature status stays `IN_PROGRESS` while applicable runtime,
deployment, or device gates remain open.

## Before trusting personal data or external actions

- [ ] **F10 — ADD / P0: Owner app lock.** Owner setup, biometric/device-credential
  unlock, timeout/relock, private lock-screen content. Test failed unlock, process
  restart and notification previews. A personal backend also needs a configured
  owner-subject allowlist and credential lifecycle. A wake word never authorizes
  an action.
- [ ] **F11 — ADD / P0: Encrypted, account-scoped local data.** Protect keys with
  Android Keystore, use per-owner storage, migrate existing records with a
  recoverable backup, and test account switch/key loss. Decide any Hive-to-Drift
  migration from actual transaction requirements, not package preference.
  Current blocker: the controller retains history and local context while its
  token provider follows account changes. Test that owner A's data/proposals are
  never sent or executed under owner B before enabling multiple account use.
- [ ] **F12 — FINISH / P0: Bound action approvals.** Server-issued proposal ID,
  owner, canonical arguments, expiry and one-use receipt. Reject argument changes,
  another owner's proposal, expired approvals and replay. A client-provided
  `confirmed=true` boolean is not approval provenance.
- [ ] **F13 — FIX / P0: Atomic action and audit.** Commit mutation, idempotency
  receipt and audit together; use an outbox across service boundaries. Crash/retry
  must not duplicate actions or lose their audit history.
  Resolve the current best-effort backend re-execution after a local tool:
  define the authoritative executor/shared entity IDs and handle transport or
  unsuccessful response bodies instead of treating local success as server sync.
- [ ] **F14 — VERIFY / P0: Live RLS and data isolation.** Disposable Supabase
  project; owner A/B access, expired JWT, anonymous calls, deletion and every
  exposed table. Retain sanitized migration and negative-test results.

## Voice and Android daily use

- [ ] **F15 — FINISH / P1: Real “Nimmy” classifier.** Supply
  `apps/mobile/android/app/src/main/assets/wakeword/nimmy.onnx`, provenance,
  license, SHA-256, tensor contract and held-out evaluation. Test the owner's
  accent, noise, similar words and recorded speech. Suggested initial gate:
  90/100 held-out intended activations and at most one false activation in eight
  hours of representative negative audio, then a larger evaluation. These are
  initial targets, not current results or statistically universal guarantees.
- [ ] **F16 — FINISH / P1: Microphone state/lifecycle.** One audio owner across
  wake, STT, interruption and recorder. Test cancel, phone interruption, revoked
  permission, background and screen-off. Use visible services within Android's
  start restrictions; do not promise unlimited background activation.
- [ ] **F17 — FINISH / P1: Hindi/Hinglish/English controls.** Wire language, voice,
  speed and volume to STT/TTS. Show unsupported/offline-recognizer states. Test
  mixed-language commands, names, dates and corrections on actual hardware.
- [ ] **F18 — FINISH / P1: Responsive conversation.** Partial transcripts,
  streaming replies where supported, barge-in, cancel, timeout/retry and tap
  fallback. Measure p50/p95 wake-to-listen and reply latency. Distinguish on-device
  speech from recognition that requires the network.
- [ ] **F19 — FINISH / P1: Reminder recovery.** Persist schedule intent and
  reconcile after kill, reboot, update, timezone/clock change. Cancel/reschedule
  must update both local records and Android scheduling.
- [ ] **F20 — FINISH / P1: Honest alarm timing.** Exact alarms only when justified
  and permitted; otherwise show inexact timing. Test notification/alarm-access
  denial, battery saver and missed reminders on device.
- [ ] **F21 — FINISH / P1: App launcher reliability.** Package visibility,
  installed-app detection, missing-app errors, chooser and locked-device policy.
  App launch must not be described as a completed message or in-app action.

## Record, understand, and save

- [ ] **F22 — FINISH / P1: Background recorder.** Extend the real foreground
  recorder; implement `AudioRecordingDaemon.kt` with visible recording state,
  pause/resume/stop and interruption cleanup. Verify playable nonempty files and
  storage/permission failures. No silent recording on wake.
- [ ] **F23 — ADD / P1: Audio transcription.** Actual audio-to-text engine with
  consent, duration/size limits, cancel and language controls. An endpoint that
  accepts an already-written transcript does not implement transcription.
- [ ] **F24 — FINISH / P1: Reviewed recording outputs.** Timestamps, grounded
  summary, decisions and proposed tasks with source spans. Review consequential
  saves; evaluate summaries against held-out recordings.
- [ ] **F25 — FINISH / P1: Audio retention.** Align files and records with
  seven-day temporary retention; retain saved recordings. Prove actual deletion
  across interrupted/restarted cleanup, not merely hiding a list entry.

## Durable data and intelligence

- [ ] **F26 — ADD / P1: Safe sync protocol.** Transactional mutation queue,
  idempotency keys, server revisions/compare-and-swap, tombstones, retry/backoff,
  conflict review and acknowledged sync state. Before re-enabling: stale-local
  and stale-remote conflicts, delete replay, restart, disconnect and cross-user
  cases pass. Blind local-wins upserts are not a safe substitute.
- [ ] **F27 — FINISH / P1: Cloud goals/habits.** Schema, RLS, CRUD, completion
  history and migration tests, then inclusion in F26. Never return a fake empty
  list to represent an unsupported successful sync.
- [ ] **F28 — ADD / P1: Recoverable migrations.** Versioning, integrity checks,
  backup/restore rehearsal and rollback strategy. Demonstrate survival of
  pre-upgrade records, including those created offline.
- [ ] **F29 — ADD / P2: Live research with citations.** Real search/grounding
  executor, normalized source URLs/time/claim spans and explicit failure states.
  The current knowledge router choosing “external search” does not run search.
- [ ] **F30 — ADD / P2: Files, images and PDFs.** Import permissions, MIME/size
  validation, OCR/vision, ingestion jobs, source/page citations, deletion and
  malicious-document tests.
- [ ] **F31 — FINISH / P1: Supported model gateway.** First migrate the deprecated
  default Gemini model through an explicit, documented API adapter; verify
  request/response/error fixtures and an authorized live integration before
  release. Add streaming, cancellation, bounded tool rounds/context/output,
  backpressure, network recovery and token/latency budgets. Label provider
  failures and heuristic fallback accurately. Model migration is a release
  blocker even if streaming is deferred; see the model-lifecycle research note.
- [ ] **F32 — VERIFY / P2: Model evaluation.** Compare available models on the
  same Nimmy corpus: intent, grounded answer, task success, latency and cost.
  Bigger prompts do not prove smarter reasoning. Keep provider keys server-side.
- [ ] **F33 — FINISH / P2: Memory provenance.** Retrieval evaluation, sources,
  confidence, revisions, reconfirmation, export/delete and non-destructive
  corrections. Related facts must not overwrite distinct facts.

## Actions, workflow, and release

- [ ] **F34 — FINISH / P2: Durable automation worker.** Run the existing schedule
  engine with leases, retries, deduplication, timezone/DST policy, cancel and
  receipts. Verify restart recovery. Manual `run_due` is not a running scheduler.
- [ ] **F35 — FINISH / P2: MCP execution.** Connect `tools/call` to registered
  schemas and F12 approvals, server auth, per-tool permission, bounded outputs
  and errors. Discovery is not execution. Close the DNS check-to-connect race
  with enforced egress or a verified connection-pinning strategy.
- [ ] **F36 — ADD / P2: Supported messaging/calendar integrations.** One official
  API or Android intent at a time. Preview recipient/content/time and obtain
  applicable confirmation; display service receipts or required external-app
  completion accurately.
- [ ] **F37 — FINISH / P2: Universal search/timeline.** Mobile UI for authorized
  memories/tasks/events/recordings, filters, sources, empty states and deletion
  propagation. Timeline claims must refer to actual stored events.
- [ ] **F38 — FINISH / P2: Daily briefing/focus.** Real reminders, priorities and
  calendar context; configurable schedule, quiet hours and reviewed plans.
  Deliver through F19/F34 and record notification outcomes.
- [ ] **F39 — ADD / P1: Export/restore/delete.** Owner-authenticated export,
  previewed restore, complete local/server file and record deletion, token
  revocation and retention controls. Exercise a seeded disposable account.
- [ ] **F40 — VERIFY / P1: Hydro bubble quality.** Preserve the liquid identity
  with tiny water-drop particles forming the orb, touch deformation and a calm
  spring-back response. Tie listening/thinking/speaking states to real operations.
  Measure frame time, battery, memory and thermal impact. Check reduced motion,
  TalkBack, contrast, font scaling and touch targets before increasing particle
  density. The current lifecycle fix still needs physical performance evidence.
- [ ] **F41 — FINISH / P1: Effective settings.** Every exposed control must have
  an observable effect and persist correctly. Remove or explicitly disable
  controls without runtime behavior.
- [ ] **F42 — VERIFY / P1: Personal release candidate.** Signed APK, dependency
  inventory, reproducible build record, secret scan and Android matrix, followed
  by seven days of owner use with crash/action/reminder/battery records.

## What needs to be created

These are proposed responsibilities, not files claimed to exist already.

| Create or extend | Reuse | Dependency |
| --- | --- | --- |
| Owner gate and key/data migration | Auth, native bridge, local repository | F10–F11 before private release |
| Immutable proposal store and receipts | Tool engine, storage store, audit | F12–F13 before external automation |
| Local outbox, revision API, conflict UI | Repository interfaces and migrations | F11–F14 before F26 rollout |
| Wake model manifest/evaluation bundle | ONNX runtime and wake bridge | F15 before wake device tests |
| Voice session state machine and locales | Device/LiveKit gateways and settings | F02–F03, F16–F18 |
| Schedule reconciler and receivers | Reminder scheduler and saved reminders | F19–F20 |
| Audio jobs and review screen | Recorder, recording processor, tools | F22–F25 |
| Search/citation and file adapters | Knowledge router, models, memory vault | F29–F33 |
| Worker and authorized MCP executor | Automation engine and MCP discovery | F12–F13, F34–F35 |
| Export/delete/release checks | Existing data services and CI | F39–F42 |

## Completion rule

Check an item only with implementation, negative-path tests, persistence/API
evidence and applicable device observations attached to the exact revision.
Use [DEVELOPMENT_ROADMAP.md](DEVELOPMENT_ROADMAP.md) for dependencies and staged
acceptance, and [RESEARCH_NOTES.md](RESEARCH_NOTES.md) for external sources.
