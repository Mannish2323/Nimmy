# Nimmy — feature and development checklist

> Current development update (11 December 2026): see [the project audit](PROJECT_AUDIT_2026-12-11.md), [function guide](PROJECT_GUIDE.md), and [fresh upgrade evidence](evidence/2026-12-11-project-upgrade/README.md). Earlier phase/test records below apply to their stated revisions.

Reviewed: **2026-12-10**. Scope: existing Android Flutter/Kotlin application and
FastAPI backend, with the master-prompt slice reconstructed from
`93388452ceaa732f7ea7c925dc0b203982d68a14`. Pre-reset verification does not
certify recovered source; current results belong to the master-build evidence.

This is a build backlog with acceptance gates. `FIX` repairs existing behavior;
`FINISH` connects a partial implementation; `ADD` introduces missing capability;
`VERIFY` collects evidence. P0 protects buildability, identity and data. P1 makes
Nimmy useful daily. P2 adds intelligence and integrations. Suggested measurement
targets are proposed acceptance targets, not results already achieved.

## Current development slice

**F45 — Hands-free voice and live Three.js Jelly.** [Host checks and open physical acceptance](evidence/2026-12-20-hands-free.md) cover microphone authority, the public voice path, live deformation and offline speech.

**F44 — Jelly Home and local Android chat.** ARM64 debug build and software checks are covered in [the Android review](evidence/2026-12-19-jelly-android.md). Device inference, mic, speaker and resource checks remain open.

**F43 — user-requested Purple AI model integration:** actual uploaded GLB,
shared web/offline Android renderer, model-derived small portraits, effective
camera/motion controls, real assistant-state mapping and explicit failure/retry.
Software/build evidence is tracked in [Purple AI evidence](evidence/2026-12-11-purple-companion/README.md).
Phone WebView, touch, lifecycle/lock, overlay, memory and battery acceptance keep
this feature `IN_PROGRESS`. Rigging and lip sync are not present in the source.

| ID | Kind / priority | Work | Acceptance gate | Status |
| --- | --- | --- | --- | --- |
| F01 | FIX / P0 | Primary Android build and CI | Locked dependency resolution, analyzer, full Flutter tests, debug APK on this revision; logs/artifact retained | IN_PROGRESS |
| F02 | FIX / P0 | Consistent voice stop contract | Device/LiveKit both implement `Future<bool>`; cancellation does not reconnect; native failure surfaced | IN_PROGRESS |
| F03 | FIX / P0 | Permission status without prompts | Reading status never requests microphone/notification access; only explicit request may prompt | IN_PROGRESS |
| F04 | FIX / P0 | Authenticated backend defaults | Fresh config rejects anonymous/copied-device-ID calls; valid Bearer path preserved; local mode explicit | IN_PROGRESS |
| F05 | FIX / P0 | Server-controlled MCP networking | Request cannot enable private networks without server permission; loopback/metadata/link-local/DNS failures denied | IN_PROGRESS |
| F06 | FIX / P0 | Safe provider failure logs | Chat and tutor paths use header-based Gemini keys and bounded diagnostics; retain redaction regressions and verify deployed logging | IN_PROGRESS |
| F07 | FIX / P0 | Stop destructive repository sync | No automatic remote merge/upload on startup/sign-in; local edits/deletes survive; blocked adapter fails before mutation | IN_PROGRESS |
| F08 | FIX / P0 | Explicit unsupported cloud goals/habits | Reads/writes/deletes fail explicitly instead of fake empty/success results | IN_PROGRESS |
| F09 | FIX / P0 | Truthful account/sync UI | Sign-in selects an owner-local vault without implying sync; unsupported account deletion stays disabled and cannot report erasure | IN_PROGRESS |

The [current evidence index](evidence/2026-12-10-master-build.md) records recovered
source checks and remaining gates. The [action-runtime report](evidence/2026-12-10-action-runtime.md)
covers fresh backend/web tests, including tutor redaction and proposal/receipt
contracts; the [foundation report](evidence/2026-12-10-foundation.md) is historical.
F10–F13, F16–F18, F28 and F40–F41 remain `IN_PROGRESS` despite the source work
noted below. Applicable device, deployment and live-service gates are still open;
no item is checked off from source presence or a historical test count.
The later [wake-model evidence](evidence/2026-12-10-wake-model/README.md) records
the experimental classifier, owner-startup fix, 281 passing Flutter tests and a
clean analyzer. Its [model contract](WAKE_WORD_MODEL.md) keeps software approval,
APK verification and personal-device acceptance separate.

## Before trusting personal data or external actions

- [ ] **F10 — FINISH / P0: Direct Home and optional owner app lock.** Startup
  enters Home on an unlocked foreground phone; app lock defaults off and there
  is no separate Nimmy password. `OwnerLockService`, `OwnerLockGate` and Android
  `OwnerAccess` provide optional device-credential/strong-biometric verification,
  versioned native admission and stale-result rejection. Inactive/background
  content is concealed; resume reads the current bound session. Lock changes
  require OS verification and acknowledged persistence. The backend supports an
  optional verified-subject allowlist (`NIMMY_OWNER_SUBJECTS`), which deployment
  must configure when required. Still test failed unlock, process restart,
  interrupted credential UI, lock-screen previews and credential lifecycle on
  hardware. A wake word never authorizes an action; device unlock is not a cloud
  account token.
- [ ] **F11 — FINISH / P0: Encrypted, account-scoped local data.** Bootstrap now
  chooses an encrypted Hive business-data namespace and secure-storage-backed
  key for the current owner. Legacy unscoped records migrate only to `local-user`;
  missing keys, corruption and migration conflict block startup instead of
  resetting data. Account changes invalidate the previous controller/session and
  build the next owner's context; the former shared-context/token-switch path is
  removed. Verify these recovery and stale-callback boundaries on actual hardware,
  including owner A/B, in-flight AI/voice calls and key loss. Backup/restore remains
  F28/F39, and live cloud isolation remains F14; source does not certify all of them.
- [ ] **F12 — FINISH / P0: Bound action approvals.** The server ledger now binds
  proposal ID, owner, canonical arguments/hash, target version and expiry. Approval
  issues a one-use token; execution rejects changed arguments, foreign ownership,
  expired/consumed approval and stale targets. Exact committed retries recover
  their result. All 15 device-local tools retain review; local review has an expiry
  and spoken confirmation is tied to the exact proposal and owner session.
  `confirmed=true` alone cannot execute a backend action. Direct CRUD/other write
  routes are not universally ledger-gated, and device/live review remains a gate.
- [ ] **F13 — FINISH / P0: Atomic action and audit.** Backend tool execution now
  commits SQLite mutation, final audit and durable result together, with rollback
  and retry regressions. Mobile performs the local action once and may report it
  to the nonexecuting `/api/v1/tools/receipts`; it no longer replays the business
  mutation on the backend. The report is client-asserted, not synchronization or
  OS proof. Local storage, native effects and local audit do not share one atomic
  transaction; audit failure preserves the actual business result with a warning.
  Durable cross-service outbox, receipt retry and F26 record reconciliation remain
  open. A saved reminder, native acceptance and observed delivery stay distinct.
- [ ] **F14 — VERIFY / P0: Live RLS and data isolation.** Disposable Supabase
  project; owner A/B access, expired JWT, anonymous calls, deletion and every
  exposed table. Retain sanitized migration and negative-test results.

## Voice and Android daily use

- [ ] **F15 — FINISH / P1: Real “Nimmy” classifier.** Experimental v3 is trained
  for Nimmy and Hey Nimmy and approved for experimental integration, with model
  provenance, licenses, SHA-256, tensor contract and fresh held-out evaluation in
  [WAKE_WORD_MODEL.md](WAKE_WORD_MODEL.md). Fresh synthetic recall is 350/400
  (87.5%) for Nimmy and 388/400 (97.0%) for Hey Nimmy; near-miss false clips are
  22/1,600 (1.375%). Fresh real negatives produced one false event in 6.452658
  hours (0.1550/hour), using independently primed speech/environment recordings.
  No real-owner, physical-phone or fresh music/TV acceptance is established.
  Test the owner's accent, noise, similar words and recorded speech. Initial gate:
  90/100 held-out intended activations and at most one false activation in eight
  hours of representative negative audio, then a larger evaluation. These are
  still-open personal acceptance targets, not results of the experimental gate.
- [ ] **F16 — FINISH / P1: Microphone state/lifecycle.** One app-wide coordinator
  admits only fresh, deduplicated detections during an explicitly started run,
  while Nimmy is foreground, owner-unlocked and idle. Home-to-Voice and an already
  open Voice screen consume one activation token. Native pause and
  `audioReleased=true` must acknowledge release before command STT acquires the
  shared microphone lease. Lock/background changes revoke tokens and native
  generations; notification Turn off revokes run intent. Restored consent does
  not start capture, and wake does not auto-connect LiveKit. Host regressions
  cover these paths; recorder interaction, phone interruption, denied/revoked
  permissions and the supported physical lifecycle matrix remain to be verified.
  Background and screen-off wake are unsupported.
- [ ] **F17 — FINISH / P1: Hindi/Hinglish/English controls.** Device speech now
  receives the selected language (`en_IN` or `hi_IN`) and configured volume;
  those preferences do not reconfigure server-managed LiveKit voices. Wake opt-in
  is owner-scoped and restored without silently starting capture. Full voice/rate
  selection, installed/offline language support and mixed-language names, dates,
  corrections and approvals still need supported-engine/device verification.
- [ ] **F18 — FINISH / P1: Responsive conversation.** Partial transcript display,
  tap entry, explicit cancellation and bounded review/start handling exist in the
  recovered source. Spoken approval is explicit and bound to the reviewed action;
  arbitrary speech or the wake phrase does not confirm it. Streaming generation,
  robust barge-in and measured p50/p95 wake-to-listen/reply latency remain open.
  A delivered remote stop request is not remote playback acknowledgment. Device
  speech may still use a network recognizer; do not promise offline recognition.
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
- [ ] **F28 — FINISH / P1: Recoverable migrations.** The owner-vault migration
  now uses an encrypted journal, copy/flush/value verification and re-verification
  of existing markers before deleting plaintext source boxes. Conflicts or missing
  keys block opening rather than overwrite/reset records. This narrow migration
  is not a general backup/restore system. Version evolution, interrupted upgrade,
  restored-file/key mismatch, corruption and offline-record survival still need
  current evidence, physical rehearsal and an explicit recovery/rollback strategy.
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
- [ ] **F40 — VERIFY / P1: Hydro bubble quality.** `HydroDropletOrb` now supplies
  the particle-based liquid orb, touch deformation and spring response through the
  shared orb facade; the companion style remains an explicit option. Motion obeys
  reduced-motion/TickerMode/battery settings, and absent audio input is not shown
  as a fabricated amplitude meter. Current recovered widget/interaction evidence
  belongs in the master-build report. Physical frame time, battery, memory,
  thermal, TalkBack, contrast, font scaling and touch-target gates remain open.
- [ ] **F41 — FINISH / P1: Effective settings.** Recovered settings wire device
  speech language/volume and TTS enablement, owner wake opt-in, orb motion/style
  and reminder-alert behavior to their actual consumers. Native rejection and
  persistence failure must remain visible; a visible toggle is not proof of an
  Android effect. Some companion preferences remain device-scoped, and cloud
  voice configuration is separate. Verify each exposed control after restart and
  owner change; remove or explicitly disable unsupported controls.
- [ ] **F42 — VERIFY / P1: Personal release candidate.** Signed APK, dependency
  inventory, reproducible build record, secret scan and Android matrix, followed
  by seven days of owner use with crash/action/reminder/battery records.

## Existing foundations and remaining work

This maps both reconstructed foundations and unfinished responsibilities. It does
not label existing modules as missing or imply their acceptance gates have passed.

| Create or extend | Reuse | Dependency |
| --- | --- | --- |
| Verify owner gate/key migration; finish recovery | OwnerAccess, owner session bootstrap, encrypted local repository | F10–F11/F28 before private release |
| Extend write-path coverage and durable reporting | Implemented proposal ledger, atomic SQLite executor, nonexecuting receipt endpoint | F12–F13 before external automation |
| Local outbox, revision API, conflict UI | Repository interfaces and migrations | F11–F14 before F26 rollout |
| Owner/device evaluation of the experimental model | Bundled v3 model, frozen frontend, manifest and held-out evidence | F15 personal acceptance still open |
| Physical audio/lifecycle and locale verification | App-wide activation coordinator, ACK lease and Device/LiveKit gateways | F02–F03, F16–F18 |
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
