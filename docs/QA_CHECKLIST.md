# NIMMY — Master QA Checklist

- [ ] P01/P02/P05/P06 · Verify unlocked launch, permission return, actual screen lock, chat isolation, audio handoff and all three battery modes on hardware. [Checks](phases/PHASE_PLAN0009.md)

- [ ] P05/P06 · Build and install Aurora Bloom; verify actual state expressions, Aoede playback sync, interruption, reduced motion, narrow layout and background/resume. [Evidence](phases/PHASE_PLAN0009.md)

- [ ] P02 · Verify a scoped Gemini account, Hindi/English chat, voice activation, and provider usage on Android. [Evidence](phases/PHASE_PLAN0009.md)

- [ ] P01 · Verify Android mic release on slow stop/cancel, denial, final transcript and retry. [Evidence](phases/PHASE_PLAN0009.md)

- [ ] P01 · Confirm private routes stay hidden on a real phone through manual lock and resume until native admission. [Plan0009 evidence](phases/PHASE_PLAN0009.md)

> Current development update (11 December 2026): see [the project audit](PROJECT_AUDIT_2026-12-11.md), [function guide](PROJECT_GUIDE.md), and [Purple AI/direct-Home evidence](evidence/2026-12-11-purple-companion/README.md). Earlier phase/test records below apply to their stated revisions.

> Every page, workflow, and phase must be tracked here.
> Status: ⬜ Not Tested | 🟡 Partial | ✅ Pass | ❌ Fail | 🚫 N/A
> 2026-12-10: legacy per-page/workflow marks below are historical component
> observations. They are not a current release pass. Use the current evidence
> index and exact revision before certifying any workflow.

## Current development verification

### Purple AI uploaded companion (F43)

- [x] Source/optimized frontal renders and final portrait visually inspected.
- [x] Eight packaged model/poster/portrait copies match the reviewed SHA-256 manifest.
- [x] Current web/offline real-browser rendering, controls, reduced motion,
  hidden/offscreen pause, fallback/retry and disposal evidence reviewed.
- [x] Current native resource policy, 436 Flutter regressions, analyzer and APK inspected at `91bceb2`.
- [ ] Phone: cold-load the 3D view in airplane mode, rotate/zoom/reset, and return
  through Back to Master Control/Studio without losing navigation state.
- [ ] Phone: test reduced motion, battery setting, background/resume and lock;
  confirm no microphone or assistant action starts just by opening the viewer.
- [ ] Phone: disabled/failed System WebView shows the portrait and Retry without
  trapping navigation; retained classic styles and Purple AI overlay render.
- [ ] Phone: record memory/battery behavior and install/update result.

Exact commands and source revision belong to
[Purple AI evidence](evidence/2026-12-11-purple-companion/README.md).

### Android Master Control

- [x] Home/More entry points and Back navigation verified with the real router in Flutter tests.
- [x] Tasks/Projects/Goals/Habits query routes and creation forms select correctly in Flutter tests.
- [x] Search, empty state and configured/unconfigured/chat-only capability states pass.
- [x] Preference persistence, operation failures and duplicate taps verified in software tests.
- [x] Host checks show opening the panel does not start audio, request permission or execute tools.
- [x] Narrow layout, large text and reduced-motion host checks pass.
- [x] Current full mobile analyzer/regressions/debug APK recorded at the exact source `91bceb2`.
- [ ] Owner-phone navigation, voice/wake/bubble behavior and installation/update verified.

See [Master Control evidence](evidence/2026-12-11-master-control/README.md).

### Stateless cloud chat candidate

- [x] Gateway negative auth/configuration, privacy, request/response, timeout and
  per-process rate tests: 97 passed with simulated upstream HTTP.
- [x] Public APK configuration validation: 7 passed; rejects privileged keys.
- [x] Deployment probe safeguards: 9 passed; no real tokens in public-only mode,
  no secret/answer text output, no live-provider claim from health alone.
- [x] Code `410f58b`: Android analyzer clean; 308 Flutter tests, 47 native checks
  and 10 build-helper tests passed; debug APK built and uploaded in
  [run 48600024818](https://github.com/Mannish2323/Nimmy/actions/runs/48600024818).
- [ ] Live Vercel deployment responds at the verified origin; previous origin 404.
- [ ] Live owner login, other-owner rejection and real Gemini response.
- [ ] Build with verified public settings and test chat/local tools on the phone.
- [ ] Validate platform-wide quotas and refresh-token persistence across rotation.

See [raw evidence and limitations](evidence/2026-12-10-cloud-chat-readiness/README.md).
The source-only review and Dart formatting do not close Android acceptance.

### Foundation and device gates

- [x] F01 current primary analyzer, full tests, APK build, hosted signature and downloaded-model evidence reviewed at `91bceb2`.
- [ ] F02–F03 voice cancellation and passive permission behavior checked on Android.
- [ ] F04–F06 authenticated deployment, live provider failures and network egress checked.
- [ ] F07–F09 local-data preservation and sync-paused UI checked on a real device.
- [ ] Owner lock, protected local data and negative account-switch checks pass.
- [ ] Server proposal approval, replay and atomic mutation/audit tests pass.
- [ ] Live Supabase RLS negative tests pass in a disposable project.
- [x] Frozen v3 experimental classifier manifest and fresh held-out software
  evaluation reviewed; see [model contract](WAKE_WORD_MODEL.md) and
  [raw evidence](evidence/2026-12-10-wake-model/README.md).
- [x] Approved bundled v3 assets passed the normal native host gate: 47 checks,
  including real ONNX streaming parity; no inspection override.
- [ ] APK verification and physical owner-phone acceptance reviewed. The original
  90/100 activation and at-most-one-false-activation/eight-hours targets remain open.
- [ ] Actual notification/recording/voice outcomes recorded for every applicable condition.
- [ ] Signed release and seven-day personal-use evidence reviewed.

Narrow software checks are recorded in [the evidence index](evidence/2026-12-10-foundation.md).
These boxes include runtime or review gates and must not be checked from source
presence or a workflow definition alone.

### Current wake verification scope

| Check | Recorded result | Remaining boundary |
| --- | --- | --- |
| Flutter analyzer and full tests | No issues found; 281 tests passed | Host tests use fake platform/gateway surfaces; no phone microphone proof |
| Fresh synthetic speakers | Nimmy 350/400; Hey Nimmy 388/400; near-miss false clips 22/1,600 | Owner pronunciation/accent and natural positive speech untested |
| Fresh real negatives | LibriSpeech 1 event/5.341547h; ESC-50 0/1.111111h; combined 0.1550 events/hour | Independently primed clips, not one continuous household recording; fresh music/TV absent |
| Native numerical and activation checks | Approved bundled v3: 47 host checks, including real ONNX streaming parity | JVM/CPU result, not APK/device execution; rejected-v2 inspection remains historical |

The app-wide coordinator's host regressions cover fresh/duplicate/stale events,
locked/background/busy sessions, Home-to-Voice and already-open Voice activation,
delayed release acknowledgment, revoked activation and notification Turn off.
Physical verification must show wake stops when backgrounded or locked, never
starts from restored consent alone, and never starts LiveKit automatically.

---

## Pages

| Page | UI | Navigation | Loading | Empty | Error | Offline | Permissions | Backend | Database | API | Security | Audit | Tests |
|------|-----|-----------|---------|-------|-------|---------|-------------|---------|----------|-----|----------|-------|-------|
| Home/Dashboard | 🟡 | 🟡 | 🟡 | 🟡 | 🟡 | 🟡 | 🚫 | ⬜ | 🟡 | ⬜ | ⬜ | ⬜ | ⬜ |
| Voice Center | 🟡 | 🟡 | 🟡 | ⬜ | 🟡 | 🟡 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| Tasks | ⬜ | 🟡 | ⬜ | ⬜ | ⬜ | ⬜ | 🚫 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| Calendar | ⬜ | 🟡 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| Memory Vault | 🟡 | 🟡 | 🟡 | 🟡 | 🟡 | 🟡 | 🚫 | ⬜ | 🟡 | ⬜ | ⬜ | 🟡 | ⬜ |
| More | 🟡 | 🟡 | 🚫 | 🚫 | 🚫 | 🚫 | 🚫 | 🚫 | 🚫 | 🚫 | 🚫 | 🚫 | ⬜ |
| Reminders | 🟡 | 🟡 | 🟡 | 🟡 | 🟡 | 🟡 | ⬜ | ⬜ | 🟡 | ⬜ | ⬜ | 🟡 | ⬜ |
| Audit | 🟡 | 🟡 | 🟡 | 🟡 | ⬜ | 🟡 | 🚫 | ⬜ | 🟡 | ⬜ | ⬜ | ✅ | ⬜ |
| Permissions | 🟡 | 🟡 | ⬜ | ⬜ | ⬜ | 🚫 | 🟡 | 🚫 | 🚫 | 🚫 | ⬜ | 🚫 | ⬜ |
| Notes | ⬜ | 🟡 | ⬜ | ⬜ | ⬜ | ⬜ | 🚫 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| Settings | ⬜ | 🟡 | ⬜ | ⬜ | ⬜ | ⬜ | 🚫 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |

## Core Workflows

| Workflow | Input | Intent | Tool | Confirmation | Execution | Database | Audit | Response | Tests |
|----------|-------|--------|------|--------------|-----------|----------|-------|----------|-------|
| Create reminder (voice) | 🟡 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Create reminder (text) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Save memory (voice) | 🟡 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Save memory (text) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Edit memory | ✅ | 🚫 | 🚫 | 🚫 | ✅ | ✅ | ✅ | ✅ | ⬜ |
| Delete memory | ✅ | 🚫 | 🚫 | 🚫 | ✅ | ✅ | ✅ | ✅ | ⬜ |
| Delete reminder | ✅ | 🚫 | 🚫 | 🚫 | ✅ | ✅ | ✅ | ✅ | ⬜ |
| Cancel confirmation | ✅ | 🚫 | 🚫 | ✅ | 🚫 | 🚫 | ✅ | ✅ | ⬜ |

## Phase Verification

| Phase | Architecture | Implementation | Testing | Documentation | Verification |
|-------|-------------|---------------|---------|---------------|-------------|
| 0 — Foundation | 🟡 | 🟡 | 🟡 | 🟡 | 🟡 (Current evidence/device gates pending) |
| 1 — App Shell | 🟡 | 🟡 | 🟡 | 🟡 | 🟡 (Current evidence/device gates pending) |
| 2 — Auth | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 3 — Tasks | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 4 — Calendar | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 5 — AI Brain | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 6 — Voice | 🟡 | 🟡 | 🟡 | 🟡 | 🟡 (Experimental software evidence; physical acceptance open) |
| 7 — Memory | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 8 — Recording | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 9 — Timeline | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 10 — Automation | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 11 — Messaging | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 12 — Offline/Sync | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 13 — Analytics | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 14 — Web | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 15 — Security | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 16 — Performance | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 17 — QA | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 18 — Release | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |

## Android Test Matrix

| Condition | Tested | Device | Android Version | Result | Notes |
|-----------|--------|--------|-----------------|--------|-------|
| Screen ON | ⬜ | — | — | — | — |
| Screen OFF | ⬜ | — | — | — | — |
| App foreground | ⬜ | — | — | — | — |
| App background | ⬜ | — | — | — | — |
| App killed | ⬜ | — | — | — | — |
| Device restart | ⬜ | — | — | — | — |
| Battery saver | ⬜ | — | — | — | — |
| Low battery | ⬜ | — | — | — | — |
| Wi-Fi | ⬜ | — | — | — | — |
| Mobile data | ⬜ | — | — | — | — |
| Offline | ⬜ | — | — | — | — |
| Permission denied | ⬜ | — | — | — | — |
| Notification denied | ⬜ | — | — | — | — |
| Microphone denied | ⬜ | — | — | — | — |
| App update | ⬜ | — | — | — | — |
| Logout/login | ⬜ | — | — | — | — |

## Re-checkable Android scenario record

For each physical result record: device model, Android version, app revision,
configuration, permission state, exact steps, expected outcome, observed outcome,
logs/screenshots with private data removed, and pass/fail. A blank row is untested.
Distinguish app dismissal, process death, force-stop, reboot and screen-off; they
are not interchangeable lifecycle conditions.

### Data and identity regressions

- [ ] Local offline edit survives close/reopen and account login/logout.
- [ ] A newer remote item cannot overwrite an unsynced local edit.
- [ ] Local deletion is not resurrected from stale remote data.
- [ ] Paused sync shows no success or synced badge.
- [ ] Cloud-only records are not falsely described as downloaded.
- [ ] AI/network status does not imply all data remains on-device.
- [ ] Account switch cannot reveal or upload another owner's personal data.
- [ ] Export/restore/deletion matches actual files and records.

Cloud-sync success tests stay blocked while the safety gate is active. Local
preservation tests can pass without claiming that pending mutations are uploaded.
