# NIMMY — Implementation Status

> Current development update (11 December 2026): see [the project audit](PROJECT_AUDIT_2026-12-11.md), [function guide](PROJECT_GUIDE.md), and [Purple AI/direct-Home evidence](evidence/2026-12-11-purple-companion/README.md). Earlier phase/test records below apply to their stated revisions.

> Previous verification: 2026-12-11 (Purple AI, direct Home, sign-up, hosted gates, APK integrity and signature evidence)
> Rule: Use exact states only — `NOT_STARTED`, `IN_PROGRESS`, `BLOCKED`, `VERIFIED`, `COMPLETE`

## Current development review

### 20 December 2026 · Three.js Jelly and hands-free voice

**IN_PROGRESS.** Android 1.4.0 has a signed ARM64 profile build, clean analysis and 466 passing Flutter tests. Local Vosk packs, foreground ownership and a separate public locked path are included. Physical wake, audio and energy acceptance remain open. See [verification and limitations](evidence/2026-12-20-hands-free.md).

### 19 December 2026 · Jelly and on-device chat

**IN_PROGRESS.** Android 1.3.0 includes local Qwen chat, one-tap device voice and a new Home screen. A signed ARM64 debug APK was built. All 458 Flutter tests passed and the shared Kotlin model ran on a Linux CPU. Physical Android, real speech, live cloud and release gates remain open. See [reproduction and limitations](evidence/2026-12-19-jelly-android.md).

### Current software verification, 11 December 2026

Source: `91bceb2d82be7b7bf6b1dc3e0a49ea2d83746dac`. Software gates:
**VERIFIED** for the results below. APK build, downloaded integrity and hosted
signature verification: **VERIFIED**. Physical/live acceptance remains
**IN_PROGRESS**.
The [source snapshot](evidence/2026-12-11-purple-companion/final-source-inventory.json)
contains **748 tracked files** and **110 changed paths** against `d813114`.
These are repository/change counts, not a completion percentage.

- All seven general workflow jobs passed: AI Brain **231**, web **55**, offline
  bridge **10**, actual web browser **12**, voice **26**, Rust **13**, and
  database **4** static checks plus actual migrations and two-owner/anonymous
  RLS execution. The complete offline viewer browser check is **VERIFIED**.
  Web lint/production build, Go compilation and Compose configuration passed;
  Go has no test files, and Compose validation did not start the containers.
- The gateway workflow passed **97 gateway, 10 public-config and 9 probe-helper
  tests**. These do not establish a live authenticated provider call.
- Android analysis was clean and **436 Flutter tests** passed in
  [run `48750371435`](https://github.com/Mannish2323/Nimmy/actions/runs/48750371435).
  Native results: **47 wake/audio checks**, reminder **16 cases/150 assertions**,
  companion **112 assertions**, and owner access **8 cases/62 assertions**.
  All **12 Android build-helper cases** passed. The APK built on its first
  attempt in **314 seconds**; hosted `apksigner` verified its v2 signature
  (v3-family verification was false).

The [current APK artifact](https://github.com/Mannish2323/Nimmy/actions/runs/48750371435/artifacts/16503831115)
is a **local-mode PR debug build**, not a promoted or cloud-configured release.
It expires **18 December 2026 at 14:41:04 IST (09:11:04 UTC)**. The downloaded
APK is **272,723,659 bytes**, SHA-256
`9429875ffc51b3629964dd356ff48725645e8f499de1fb2ec86eb0048d06206e`,
matching CI. All nine packaged companion/viewer/Flutter portrait files match
the source, including the actual GLB. Source/mode provenance and the downloaded
artifact archives were independently checked.

The hosted signer certificate SHA-256 is
`9b240726a389972820d70fb8d49e6efed026b17840197e88d6a66ab6bea7f02b`.
Local public-certificate extraction agrees; no local `apksigner` or
cryptographic verification is claimed. This differs from the certificates
recorded for the verified 1.2.0 preview and the 1.1 preview, and from the public
certificate extracted from the `cf63379` APK. Normal in-place updating over
those builds is unsupported. Keep an existing installation with valuable data;
do not uninstall it solely to try this build. A supported migration has not
been verified.

The [current evidence index](evidence/2026-12-11-purple-companion/README.md)
retains the successive runs and corrections. Physical installation, live
provider calls and cloud acceptance remain unverified. Earlier APK artifacts
predate Purple AI and the direct-Home continuation.

### Direct Home and cloud sign-up, 11 December 2026

Startup now enters Home directly without the optional introductory tour or a
separate Nimmy password. App lock defaults off and can be enabled in Settings
using existing phone-owner verification. Native admission still tracks the
current foreground, unlocked-phone session. Inactive/background transitions
hide private content and stop private interaction; resume reads fresh native
state without starting audio. Sign-up without an authenticated session keeps
the account screen open for confirmation followed by explicit sign-in.
Current source/hosted results and physical checks are recorded with the
[Purple AI continuation](evidence/2026-12-11-purple-companion/README.md).

### Purple AI uploaded model, 11 December 2026

The user-supplied model is reduced to 99,998 triangles / 6,140,260 bytes, with
its actual PBR material, a full-body poster and a bust portrait. The same GLB is
integrated into the web HUD/Studio and an offline Android viewer; compact
surfaces use the portrait. Master Control includes a direct `/companion` entry.
The model has no rig or animation clips. The software/render/build evidence
and remaining physical-device gates are recorded in
[Purple AI evidence](evidence/2026-12-11-purple-companion/README.md).
Feature F43 remains `IN_PROGRESS` until applicable phone acceptance is observed.

### Android Master Control, 11 December 2026

Status: **IN_PROGRESS**. A central `/control` surface brings existing modules,
search and effective voice/bubble preferences together. Home and More provide
entry points. Productivity query routes select Tasks, Projects, Goals or Habits
directly, with a Tasks fallback for an unknown value. Full-backend-only tools
are distinguished from a configured chat-only gateway.

This slice adds no backend, database schema, new platform permission or cloud
integration. Routine controls reuse existing methods; owner/session boundaries
and sensitive-action review remain in place. See the
[feature/function dictionary](MASTER_CONTROL.md) and
[current verification record](evidence/2026-12-11-master-control/README.md).
Software and physical-device acceptance remain separate.

The earlier publication block was resolved by explicit user authorization.
Master Control and the project upgrade were published in draft PR #8. At the
historical 11 December `cf63379` checkpoint, the analyzer, 395 Flutter tests and
APK build passed.
See [revision-specific hosted evidence](evidence/2026-12-11-project-upgrade/README.md).
That older APK predates Purple AI and the direct-Home continuation.

### Cloud chat integration, 10 December 2026

Status: **IN_PROGRESS**. The 10 December PR #8 continuation hardened the stateless
Vercel gateway and mobile `chat_only` boundary. Its historical local verification records
**97 gateway tests, 7 public-build configuration tests and 9 deployment-probe
tests passing**. Upstream Supabase/Gemini HTTP is mocked in gateway tests.
See [commands, raw results and remaining gates](evidence/2026-12-10-cloud-chat-readiness/README.md)
and the [deployment/build guide](../services/nimmy-cloud-gateway/README.md).

The mobile changes isolate general-chat history from local records/actions,
reject remote action responses, cancel in-flight chats and bind tokens to the
active owner. Local analysis/test setup was blocked by automatic approval review of an
unexpected metadata request. At the historical 10 December `410f58b` checkpoint,
the GitHub workflow verified that exact mobile tree: analyzer clean, **308 Flutter tests**, **47 native
checks** and **10 build-helper tests** passed; the debug APK was built and
uploaded. [Hosted output and source provenance](evidence/2026-12-10-cloud-chat-readiness/hosted-ci.json)
record code commit `410f58b`. No local Android result is inferred from formatting. The previously reported gateway
origin returned HTTP 404 at the recorded check. No live provider, cloud-configured APK,
cloud record sync or physical phone acceptance is certified.

### Earlier foundation review

This slice builds on `93388452ceaa732f7ea7c925dc0b203982d68a14` on
`codex/nimmy-foundation-roadmap`. An environment reset required source recovery;
pre-reset results do not certify the reconstructed files. The
[historical master-build evidence](evidence/2026-12-10-master-build.md) records
that foundation checkpoint's software results and open gates. Use the
[Purple AI/direct-Home index](evidence/2026-12-11-purple-companion/README.md) for
the current source. See also the [feature checklist](FEATURE_CHECKLIST.md),
[development roadmap](DEVELOPMENT_ROADMAP.md), [API contracts](API.md),
[controlled tools](AI_TOOLS.md) and
[fresh backend/web recovery evidence](evidence/2026-12-10-action-runtime.md).
The [foundation report](evidence/2026-12-10-foundation.md) remains dated history.
The [wake model contract](WAKE_WORD_MODEL.md) and
[wake-model evidence](evidence/2026-12-10-wake-model/README.md) cover the subsequent
classifier, native runtime, owner-startup regression and app-wide activation work.

- API authentication fails closed by default. Local development namespaces
  require an explicit opt-in and are not owner identity. An optional server
  allowlist restricts verified owner subjects; client context cannot supply
  authorization, available tools or approval tokens to the runtime policy.
- Mobile bootstrap selects an encrypted Hive namespace for the current owner,
  using a key held through secure storage. Legacy device data stays with the
  local profile. Missing keys or failed migration block startup instead of
  creating an empty replacement vault. The Android device-credential gate and
  owner-session invalidation are reconstructed source contracts; device unlock,
  interruption, key-loss, migration and account-switch guarantees must be
  assessed against the current evidence and physical-device matrix.
- AI mutations use an owner-bound proposal with canonical argument hash,
  expiry and one-use approval token. Backend execution validates the stored
  action and target version. SQLite business mutation, final audit and durable
  result share a transaction; exact retries return the recorded outcome. This
  guarantee is limited to that executor and database, and does not encompass
  direct CRUD routes or external Android effects.
- Mobile mutations execute in the owner-local registry after review. The client
  may then report a success receipt to the authenticated backend. That endpoint
  records a client report only: it never repeats the business action or
  synchronizes the underlying task, memory or reminder. Receipt delivery failure
  is separate from the local result, and there is no durable receipt outbox.
- Cloud repository sync remains disabled. Cloud-only records are not fetched;
  local changes and deletions are not synchronized. Configured AI calls can
  still transmit selected context, while web/backend-approved actions can create
  separate server records. Cloud goals/habits remain explicitly unsupported.
- Voice now includes an experimentally trained Nimmy/Hey Nimmy classifier,
  cached Java ONNX Runtime sessions and one app-wide wake-to-Voice coordinator.
  Wake requires an explicitly started run, a foreground unlocked owner session
  and an idle device voice path. Command capture waits for acknowledged native
  microphone release; stale/duplicate detections and revoked sessions are ignored.
  Restoring consent does not start listening. This does not establish the owner's
  physical-phone recognition, microphone/TTS, latency or battery results.
- Notification results distinguish a saved record from native scheduling
  acceptance. Cancellation failures preserve the local record; audit failures
  retain the actual business result with a warning. Recurrence currently has
  a one-shot scheduling limitation. Fresh recovered test status is recorded in
  the [notification evidence](evidence/2026-12-10-notification-outcomes.md).
- No phase is `COMPLETE`. Historical counts below do not establish the current
  build, Android behavior, live provider integration or data security.

### Experimental wake software evidence — 10 December 2026 checkpoint

The frozen `nimmy-experimental-20261210-v3` classifier passed its documented
experimental integration gate. Fresh synthetic speakers produced **350/400
Nimmy detections (87.5%)**, **388/400 Hey Nimmy detections (97.0%)**, and **22/1,600
near-miss false clips (1.375%)**. Fresh real negatives produced **one false event
in 6.452658 hours (0.1550/hour)**: one in 5.341547 hours of LibriSpeech test-other
and zero in 1.111111 hours of ESC-50 environmental clips. These were separately
primed recordings; artificial context was excluded from exposure. They are not a
continuous household test. No owner recordings or physical-phone results exist.

The historical 10 December wake checkpoint reported **281 Flutter tests passed**
and **No issues found**. The
approved bundled v3 assets passed **47 native host checks**, including real ONNX
streaming parity, using the normal activation gate without an inspection
override. This is host evidence, not an Android APK/device result. The rejected
v2 numerical inspection remains separate in the
[wake evidence](evidence/2026-12-10-wake-model/README.md). The
original 90/100 owner-activation and at-most-one-false-activation-in-eight-hours
acceptance targets remain open. Phase 6 remains `IN_PROGRESS`.

## Historical evidence log

| Date | Event |
|------|-------|
| 2026-10-10 | `flutter analyze --no-pub` → **No issues found** (historical baseline) |
| 2026-10-18 | Phase 4 Calendar + Reminders + Scheduling software baseline verified (`81/81` Flutter tests passing at that commit). |
| 2026-10-24 | Android debug APK produced on Windows host (`app-debug.apk`, 211.7 MB); Web build verified. |
| 2026-11-29 | Repository audit caught mobile compile regressions (`voice_screen.dart` broken `boxShadow` syntax, `NimmyOrbState.confirmation` enum mismatch, `jadugar_theme.dart` invalid `scaffoldBackgroundImage`/`backgroundFilterColor`, `app_shell.dart` tab mismatch vs `app_shell_test.dart`), plus hardcoded mock data in `what_happened_engine.py`, `memory_vault.py`, and web `dashboard/page.tsx`. |
| 2026-11-29 | Upgraded `services/ai-brain` (`v2.0.0`): persistent user-scoped SQLite store (`storage_store.py`), Supabase/JWT/device auth guard (`auth_guard.py`), hybrid semantic search (`memory_vault.py`), native Gemini function-calling + Hinglish/English NLU + self-correction (`llm_engine.py`, `nlp_datetime.py`), controlled `ToolEngine` (`tool_engine.py`, `/api/v1/tools/*`), real `"What Happened?"` synthesizer, and 7-day recording retention deletion. |
| 2026-11-29 | `services/ai-brain` pytest suite: **26/26 passed** in Ubuntu proot `.venv` (`test_ai_brain.py`, `test_voice_tokens.py`, `test_cognitive_os.py`). |
| 2026-11-29 | `services/voice-agent` pytest suite: **16/16 passed** (`test_protocol.py`). |
| 2026-11-29 | Fixed mobile regressions (`voice_screen.dart`, `jadugar_theme.dart`, `app_shell.dart`, `app_config.dart`), extended `ConfirmationSheet` for all 15 tools, added `CreateNoteInput`, wired `NimmyController` + `NimmyApiClient` + multi-turn voice chat + `"Correct Nimmy"` dialog, and added `ai_controller_integration_test.dart`. (Flutter rerun pending Flutter SDK on Termux.) |
| 2026-11-29 | Upgraded `apps/web` (`/chat`, `/dashboard`, `/library`, `/tools`, `api.ts`) to remove fake data, enforce confirmation gates on all `ToolProposal`s, and wire Web Speech API + persistent backend calls. `./node_modules/.bin/tsc --noEmit`, `npm run lint` (0 errors, 32 warnings in pre-existing untouched UI files), `hydroBubblePhysics.test.ts` (4/4), and `npm run build` (`next build --webpack`, 9/9 static pages) verified cleanly. |
| 2026-12-04 | Mapped OpenJarvis (`docs/OPENJARVIS_INTEGRATION_MAP.md`) and integrated 5 slices into `services/ai-brain` behind Nimmy's `ToolProposal` & `user_id` isolation contracts: (1) Security scanners, SSRF guard & token-bucket rate limiter (`app/services/security/`), (2) Local-first `OllamaEngine` & `OpenAICompatEngine` (`app/services/inference/`), (3) SQLite FTS5 + RRF hybrid memory & document chunking (`storage_store.py`, `memory_vault.py`, `chunking.py`), (4) Execution traces FTS5 & query complexity router (`app/services/traces/`), (5) Phase 10 automation scheduler, TOML skill manifest loader & SSRF-guarded HTTP MCP discovery (`app/services/automation/`, `app/routers/automations.py`). |
| 2026-12-04 | `services/ai-brain` pytest suite: **43/43 passed** in Ubuntu proot `.venv`; `services/voice-agent` pytest suite: **16/16 passed**. |
| 2026-12-04 | Upgraded `apps/web` Control Center (`/dashboard`, `NimmyOrb3D.tsx`, `AudioVisualizerHUD.tsx`, `HudControlsBar.tsx`, `AutomationsHudPanel.tsx`, `hudTheme.ts`, `api.ts`) using `openclaw-jarvis-ui` HUD patterns + `ui-ux-pro-max-skill` accessibility/motion tokens wired to live `ai-brain` APIs (Automations, Skills, MCP, FTS5 Memory/Traces). Verified `./node_modules/.bin/tsc --noEmit`, `node --test tests/*.ts` (**9/9**), `npm run lint`, and `npm run build` (`next build --webpack`, 10/10 static pages). |

## Phase status

| Phase | Name | Status | Blocker / Notes |
|-------|------|--------|-----------------|
| 0 | Foundation + Architecture | IN_PROGRESS | Current source and hosted gates are tracked in the Purple AI/direct-Home evidence. Earlier master-build/pre-reset results are historical; physical and release gates remain separate. |
| 1 | Design System + App Shell | IN_PROGRESS | Existing shell retained; actual Purple AI companion, direct Home and interaction recovery are verified in software/build gates. Physical accessibility and measured performance remain separate gates. |
| 2 | Authentication + User + Security | IN_PROGRESS | API auth is required by default, with optional verified-owner allowlist. Direct Home, optional OS app lock, per-owner encrypted vault and fail-closed migration source exist. Physical owner lifecycle, secure-key recovery and live Supabase RLS still require verification. |
| 3 | Tasks + Projects + Goals + Habits | IN_PROGRESS | Owner-local productivity source and typed action mapping exist. Cloud goals/habits are explicitly unsupported; safe cloud schema/sync and device workflows remain open. |
| 4 | Calendar + Reminders + Scheduling | IN_PROGRESS | Registry outcomes distinguish local persistence, native acceptance and audit warnings. Recurrence schedules one occurrence; reboot reconciliation, exact/inexact policy and physical delivery/cancellation remain open. |
| 5 | AI Brain + Tool System | IN_PROGRESS | Trusted runtime context, bound proposal lifecycle, target-version checks and atomic SQLite execution/result/audit are reconstructed and covered by fresh backend tests. Direct CRUD is not wholly approval-gated; live provider validation and deprecated-default migration remain open. |
| 6 | Voice + STT + TTS + Nimmy Orb | IN_PROGRESS | Experimental v3 classifier and foreground, owner-unlocked app-wide wake/ACK handoff are implemented. Held-out evaluation and the historical 10 December 281-test Flutter checkpoint are recorded in wake evidence. Owner pronunciation, physical microphone/TTS/lifecycle, latency and battery gates remain open; background wake is unsupported. |
| 7 | Memory + Learning + Corrections | IN_PROGRESS | FTS5/RRF retrieval and corrections exist. Explicit tool saves no longer silently merge similar memories; retrieval evaluation, comprehensive provenance/conflict review and cloud vector parity remain open. |
| 7B | Correction Engine | IN_PROGRESS | Pending action correction produces a new bound review. Committed/expired actions require clarification or a new targeted proposal. Existing feedback/candidate persistence has backend tests; end-to-end owner/device correction behavior remains open. |
| 8 | Recording + Transcription + AI Summary | IN_PROGRESS | Foreground Android recorder source exists. Actual audio-to-text processing, reviewed outputs and supported screen-off/interruption lifecycle remain incomplete or unverified. |
| 8B | 7-Day Retention | IN_PROGRESS | Backend database retention has dated test evidence; actual audio-file deletion, restart cleanup and device retention behavior need verification. |
| 9 | "What Happened?" + Timeline | IN_PROGRESS | Persisted `WhatHappenedEngine` is wired into web/backend paths. A dedicated mobile timeline and current end-to-end data coverage remain open. |
| 9B | Universal Search | IN_PROGRESS | Backend SQLite FTS5/RRF memory, trace and task search have software coverage. Cross-entity mobile UI and retrieval-quality evaluation remain open; local retrieval is not current-web search. |
| 10 | Automation Engine | IN_PROGRESS | Manual `run_due`, TOML previews and MCP discovery exist. Mutation-producing rules yield bounded review and defer while another review is live. No durable autonomous worker or MCP `tools/call` execution is implemented. |
| 11 | Messaging + App Launcher + Integrations | IN_PROGRESS | Device app-launch path exists; the backend explicitly rejects device-only launch execution. Package visibility, physical behavior and supported messaging integrations remain open. |
| 12 | Offline-first + Sync + Conflict Resolution | IN_PROGRESS | Per-owner local vault retained; unsafe cloud sync remains disabled. Local-success receipts do not synchronize business records. Durable outbox, revisions, tombstones, conflict handling and actual reconnect demonstration remain incomplete. |
| 13 | Analytics + Daily Briefing + Focus | IN_PROGRESS | Database-based planning, briefing and trace statistics exist in the backend/web HUD. Mobile charts and current end-to-end behavior remain open. |
| 14 | Web Control Center | IN_PROGRESS | Existing HUD/chat/library/tools retained. Updated callers send canonical hashes and follow approve/token/execute, with retry binding. Current web tests, lint, production build and actual companion rendering passed in the Purple AI evidence; the device-header client is not production web login. |
| 15 | Security + Privacy + Data Controls | IN_PROGRESS | Default auth, owner allowlist, encrypted owner vault, bound actions, MCP policy and sanitized provider logs exist. Direct-write coverage, DNS connection race, physical owner lifecycle, live RLS, export/deletion and secure recovery remain release gates. |
| 16 | Performance + Native Optimization | NOT_STARTED | No target-device startup, latency, animation, thermal or battery benchmark has established performance. |
| 17 | Testing + Real Device QA | IN_PROGRESS | Current recovered-source software/CI results are recorded separately from historical runs. The physical Android matrix and live-service evidence remain open. |
| 18 | Production Hardening + Release | NOT_STARTED | Requires current software/CI gates, physical/live-service verification and an explicit signing/release/distribution plan. A debug artifact is not a signed release. |

## Immediate blocking gaps

1. Establish a supported installation/data-migration path. The `91bceb2` APK,
   integrity and hosted signature checks passed, but its different signer does
   not support a normal in-place update over the earlier previews. Preserve
   valuable existing app data. The analyzer, 436 Flutter tests, native gates,
   general/gateway workflows and actual browser checks are recorded in the
   [current evidence](evidence/2026-12-11-purple-companion/README.md); physical
   installation and migration remain separate acceptance steps.
2. Record the physical Android matrix: device unlock/background lock, account
   switch, encrypted-vault migration/key loss, wake, STT/TTS, interruption,
   notification delivery/cancellation, recorder lifecycle and accessibility.
   Measure frame timing and battery behavior before claiming performance.
3. Verify APK packaging and evaluate the experimental
   `wakeword/nimmy.onnx` on the owner's phone. Keep the original F15 owner/noise
   acceptance targets open; synthetic recall and independently primed negative
   clips do not establish household reliability or speaker authentication.
4. Keep cloud sync disabled until durable outbox, revision/deletion/conflict
   handling, owner-isolation and actual offline-edit/reconnect evidence exist.
   A client success receipt neither synchronizes a record nor proves an OS effect.
5. Close the remaining authorization/lifecycle scope: direct CRUD and other
   writes are not universally protected by the proposal ledger; mobile storage,
   Android effects and local audit cannot share the backend SQLite transaction.
   Account deletion/export and recovery need explicit supported workflows.
6. Validate live authenticated providers and Supabase RLS with an isolated test
   deployment. The configured Gemini default is deprecated; no untested model
   migration or fallback should be represented as a working live provider.
7. Add a durable automation worker only with restart/retry/approval evidence;
   manual `run_due` and MCP discovery do not provide autonomous tool execution.
8. Complete release signing, packaging and distribution decisions after the
   software, device, privacy and live-service gates. Do not treat a debug build
   as a production-ready personal assistant.
