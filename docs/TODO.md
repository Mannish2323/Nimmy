# Nimmy — master TODO

- [ ] P01/P02/P05/P06 · Record Android and live provider results separately. Confirm fresh dispatch and bidirectional sound in a private LiveKit room. [Checks](phases/PHASE_PLAN0009.md)

- [ ] P05/P06 · Collect APK/CI evidence and physical Android visual/audio timing for Aurora Bloom; keep LiveKit voice acceptance separate. [Evidence](phases/PHASE_PLAN0009.md)

- [ ] P02 · Verify live model access and usage reporting. Add provider-specific cost and quota data where available. [Evidence](phases/PHASE_PLAN0009.md)

- [ ] P01 · Verify Android mic release on slow stop/cancel, denial, final transcript and retry. [Evidence](phases/PHASE_PLAN0009.md)

- [ ] P01 · Run cold launch, background, PIN cancellation and microphone recovery on Android. [Plan0009 evidence](phases/PHASE_PLAN0009.md)

> Current development update (11 December 2026): see [the project audit](PROJECT_AUDIT_2026-12-11.md), [function guide](PROJECT_GUIDE.md), and [fresh upgrade evidence](evidence/2026-12-11-project-upgrade/README.md). Earlier phase/test records below apply to their stated revisions.

Reviewed: **2026-12-10**. Use [FEATURE_CHECKLIST.md](FEATURE_CHECKLIST.md) for
F01–F42 and explicit acceptance criteria, [DEVELOPMENT_ROADMAP.md](DEVELOPMENT_ROADMAP.md)
for order, and [current evidence](evidence/2026-12-10-foundation.md) for results.
A checked software subtask does not complete its whole feature or phase.

## BLOCKING

- [x] Master Control publication and software gates: user explicitly authorized
  publication to PR #8; code `cf63379` passed analyzer, 395 Flutter tests and the
  debug APK build. [Verified upgrade evidence](evidence/2026-12-11-project-upgrade/README.md).
- [x] F43: prepare and integrate the uploaded Purple AI model and matching
  portraits, with asset provenance and identical web/mobile copies.
- [ ] F43: complete/review the current hosted model-rendering and Android gates;
  then collect physical phone WebView, touch, lock/lifecycle, overlay, memory and
  battery evidence. [Model evidence](evidence/2026-12-11-purple-companion/README.md).
- [x] F31 cloud inventory: inspect the connected Vercel team and existing Nimmy
  Supabase project. Supabase is healthy with zero Auth users; the prior gateway
  origin returns 404. [Concrete deployment plan](CLOUD_GATEWAY_DEPLOYMENT_PLAN.md).
- [ ] F31 cloud chat: create the reviewed dedicated gateway deployment,
  verify a configured owner and explicit model with a real provider response,
  and build/test an APK using those verified public settings. [Current code and
  test evidence](evidence/2026-12-10-cloud-chat-readiness/README.md) does not close
  the live-service/device gate. Keep PR #6 streaming disabled for this gateway.
- [ ] F01: review current-revision primary analyzer/test/debug-APK results and CI run.
- [ ] F10–F11 hardware acceptance: verify the implemented direct Home, optional
  app lock, versioned owner admission, encrypted account vault and recoverable
  migration. Exercise credential handoffs, process restart and key-loss recovery.
- [ ] F11 physical account boundary: repeat login/logout/second-login workflows
  with controller history, proposals, native reminders and voice in flight. The
  stale-context/token regression has software coverage; phone acceptance is open.
- [ ] F12–F13: extend and verify recovery across mobile/native effects and local
  audit. Full-backend SQLite mutation/result/audit already shares a transaction;
  that guarantee does not span every direct CRUD path or Android OS effect.
- [ ] F14: exercise live Supabase RLS with disposable owner A/B accounts.
- [ ] F15: verify experimental v3 on the owner's physical phone and accent.
  Training, fresh held-out evaluation and 47 native host checks passed; APK and
  device gates remain separately recorded in the wake evidence. Keep the original
  90/100 intended-activation and at-most-one-false-activation/eight-hours targets
  open. Add representative household/music/TV, interruption and battery trials.
- [ ] F26: keep cloud sync paused until durable queue, revision, tombstone,
  retry, conflict and account-switch acceptance cases pass.
- [ ] F31: migrate the deprecated default Gemini model through a validated API
  adapter before live use. Later streaming work does not postpone this gate.
- [ ] F42: complete applicable physical Android matrix and review a signed build.

## HIGH

- [ ] Master Control: verify the central panel on the owner's Android device,
  including large text, direct preference changes, wake lifecycle, module Back
  navigation and safe installation/update. [Current software evidence](evidence/2026-12-11-master-control/README.md)
  does not certify physical-device behavior or make unavailable integrations live.
- [ ] Auth: persist rotated/restored Supabase refresh tokens through supported
  auth-state events and verify sign-out/account changes plus app restarts.
- [ ] Cloud chat: enforce and verify deployment-wide/provider usage limits;
  the gateway's 20/minute owner limiter is per process only.
- [ ] F02–F03/F09: device verification of voice cancellation, permission reads and
  truthful account/sync status, following the software regressions in this slice.
- [ ] F16–F18: verify the implemented foreground, owner-unlocked activation
  coordinator and acknowledged microphone handoff on hardware, including lock,
  background, notification Turn off, denied permission and interruption. Restored
  consent must not start listening. Measure language quality and responsiveness;
  device speech may use the internet and wake never auto-starts LiveKit.
- [ ] F19–F20: reboot/time-change reminder recovery and honest exact/inexact policy.
- [ ] F21: app visibility/launcher and locked-device verification.
- [ ] F22–F25: visible background recorder, actual transcription, reviewed outputs
  and file retention/deletion checks.
- [ ] F27–F28: goals/habits cloud schema/CRUD and recoverable migrations.
- [ ] F39: export, restore, deletion and retention controls with data-level evidence.
- [ ] F40–F41: measured hydro bubble quality/accessibility and working settings.
- [ ] F05 follow-up: connection-time MCP destination enforcement; DNS precheck
  alone is not comprehensive SSRF protection.
- [ ] Auth migration: do not silently assign legacy `local-*` backend data or
  shared device-local records to a newly authenticated account.

## MEDIUM

- [ ] F29–F33: real grounded search/citations, files/images/PDF ingestion,
  streaming/cost controls, model evaluation and memory provenance.
- [ ] F34–F38: durable scheduler worker, authorized MCP invocation, supported
  external integrations, mobile timeline/search and daily briefing.
- [ ] Verify full backend dependency installation and deployment separately from
  the isolated core test environment.
- [ ] Review the optional Go gateway/docker boundary for auth parity before use.
- [ ] Replace SQL nonempty-file checks with real migration/RLS validation.
- [ ] Maintain phase documents as each phase receives actual work/evidence.

## LOW

- [ ] Release icon/splash assets after core acceptance.
- [ ] Measured R8/packaging optimization and startup/memory profiling.
- [ ] Coverage reporting tied to meaningful behavior, not a vanity target.

## FUTURE

- [ ] Multi-device conflict review after the durable sync protocol is verified.
- [ ] Supabase vector retrieval parity if evaluation demonstrates value.
- [ ] Any Go/Rust/C++ expansion requires a benchmark-backed need.
- [ ] Desktop and wearable support are outside the current Android-only goal.

## Current development records

- [Cloud chat software/CI evidence](evidence/2026-12-10-cloud-chat-readiness/README.md):
  97 gateway, 16 helper and 308 Flutter tests passed; 47 native checks, clean
  analyzer and debug APK build verified on code `410f58b`. Live deployment and
  phone acceptance remain open.

- [Wake model contract and remaining acceptance](WAKE_WORD_MODEL.md).
- [Wake model, native runtime and Flutter evidence](evidence/2026-12-10-wake-model/README.md):
  approved experimental v3; 281 Flutter tests passed and analyzer clean. The
  synthetic/primed-corpus gate is separate from physical-phone acceptance.
- [Backend hardening](evidence/2026-12-10-backend-hardening.md).
- [Mobile baseline](evidence/2026-12-10-mobile-baseline.md).
- [Local sync safeguard](evidence/2026-12-10-sync-safeguards.md).

The earlier TODO's completed source-presence items and historical test claims
remain available in Git history and IMPLEMENTATION_STATUS.md. They are not
carried forward as current release certification.
