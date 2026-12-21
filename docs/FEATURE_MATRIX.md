# NIMMY — Master Feature Matrix

P01/P02/P05/P06 · IN_PROGRESS · Personal Android permission return, opt-in chat follow-ups, Aoede playback eligibility and automatic battery mode. [Scope and evidence](phases/PHASE_PLAN0009.md)

P05/P06 · IN_PROGRESS · Aurora Bloom Home/Voice mascot, PCM-following Aoede expression, natural-only quick-sheet replies. [Evidence and remaining gates](phases/PHASE_PLAN0009.md)

P02 · IN_PROGRESS · Gemini model listing, optional same-key backup and session usage. [Evidence](phases/PHASE_PLAN0009.md)

P01 · IN_PROGRESS · LiveKit capture cleanup and single final delivery passed fixture tests. [Evidence](phases/PHASE_PLAN0009.md)

P01 · IN_PROGRESS · Owner access ignores older session snapshots on resume and refresh. Android device acceptance remains open. [Plan0009 evidence](phases/PHASE_PLAN0009.md)

> Every feature must appear. No feature may exist only in UI without a corresponding status and evidence link.
> Status: `NOT_STARTED`, `IN_PROGRESS`, `BLOCKED`, `VERIFIED`, `COMPLETE`
> Reviewed: 2026-12-10. Component checkmarks below describe historical source/test
> coverage, not a current full-feature pass. All former component `VERIFIED`
> labels are reopened pending this revision's applicable gates. Historical counts
> remain for traceability; current results are in the evidence index.

## Current foundation changes and new work

See [FEATURE_CHECKLIST.md](FEATURE_CHECKLIST.md) for F01–F42, acceptance criteria,
new modules and dependencies. See [current evidence](evidence/2026-12-10-foundation.md)
for exact commands, mocks, results and unverified device/deployment boundaries.
Current wake work is detailed in [WAKE_WORD_MODEL.md](WAKE_WORD_MODEL.md) and
[the wake evidence](evidence/2026-12-10-wake-model/README.md). Experimental v3
passed fresh held-out software gates; owner/device acceptance remains open.

| Feature | Screen | Frontend | Backend | Database | API | Permission | Confirmation | Offline | Sync | Audit | Tests | Real Device | Evidence | Status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| F01 Primary Android CI | All | Workflow | — | — | — | — | — | — | — | — | Current run tracked | Pending | `.github/workflows/android-primary.yml`; mobile baseline evidence | IN_PROGRESS |
| F01 Master Control and direct module navigation | Home/More → `/control` | Searchable hub, real quick controls and productivity deep links | Existing services reused | Existing preferences/local records | Capability-aware existing routes | Explicit existing requests | Sensitive-action review retained | Directory and local modules | No sync added | Existing operations | New widget/navigation cases; current run recorded in evidence | Pending | [Dictionary](MASTER_CONTROL.md), [evidence](evidence/2026-12-11-master-control/README.md) | IN_PROGRESS |
| F43 Purple AI uploaded 3D companion | Web HUD/Studio; Android `/companion`; compact bubbles | Actual optimized GLB, same-model portraits, camera controls and lifecycle cleanup | None | Appearance preferences only | Bounded native rendering bridge | No new permission | No new action | Android model/viewer packaged locally | None | Asset provenance | Current browser/native/Flutter checks recorded in evidence | Pending | [Guide](PURPLE_AI_COMPANION.md), [evidence](evidence/2026-12-11-purple-companion/README.md) | IN_PROGRESS |
| F02 Voice stop contract | Voice | Changed | — | — | Bridge | Microphone | — | Device path | — | — | New regression cases | Pending | `voice_stop_contract_test.dart` | IN_PROGRESS |
| F03 Passive permission reads | Permissions | Changed | — | — | Android status | Explicit request only | — | Yes | — | — | New regression cases | Pending | `permission_service_test.dart` | IN_PROGRESS |
| F04–F06 Backend access/network/logs | All API clients | Existing | Changed | Temporary DB tested | Auth required | Server policy | Existing | Dev opt-in | — | Existing | Current backend evidence | Deployment pending | `evidence/2026-12-10-backend-hardening.md` | IN_PROGRESS |
| F07–F09 Local data protection | Bootstrap/Auth/Settings | Changed | Adapter blocked | Local retained | Cloud goals/habits unsupported | — | — | Local available | Paused | Local existing | New data preservation cases | Pending | `evidence/2026-12-10-sync-safeguards.md` | IN_PROGRESS |
| F10 Direct Home and optional app lock | Home/Auth/Settings | Direct startup, optional OS lock, fresh session on resume | Native versioned admission | Acknowledged lock preference | Current owner session | Existing phone verification for lock changes | Explicit setting change | Local available | None added | No private data logged | Native and Flutter gates recorded in current evidence | Pending | [Guide](PROJECT_GUIDE.md), [evidence](evidence/2026-12-11-purple-companion/README.md) | IN_PROGRESS |
| F11–F14 Owner/action integrity | Auth/Confirmation | Existing/partial | Partial | Migration/atomicity needed | Bound approvals needed | Owner auth | Required | Protection gates pending | Paused | Atomicity pending | Negative/live gates pending | Pending | Feature checklist and roadmap | IN_PROGRESS |
| F15–F25 Voice/capture/recovery | Voice/Reminders/Tools | Existing/partial | Partial | Existing/partial | Audio processing incomplete | Mic/notification/alarm | Reviewed saves | Partial | Paused | Partial | Device/processing gates pending | Pending | Feature checklist and roadmap | IN_PROGRESS |
| F15 Experimental Nimmy/Hey Nimmy model | Settings/Voice | Model capability/error state | Cached Java ORT on Android | Owner opt-in preference | Native manifest/preflight | Mic + notification; foreground unlocked owner | Wake never grants approval | Wake inference local; STT provider may use network | — | Status only | Fresh v3 held-out gate and 47 native host checks passed; APK/device separate | Pending | [Model](WAKE_WORD_MODEL.md), [evidence](evidence/2026-12-10-wake-model/README.md) | IN_PROGRESS |
| F16 App-wide wake activation and audio handoff | All routes → Voice | Single coordinator + one activation token | Native generation fence and release ACK | Restored consent does not start a run | Fresh event ID/time/session validation | Foreground, unlocked, idle, explicit run | Existing action review retained | Device voice only for automatic wake; no LiveKit auto-start | — | Status/errors | Included in 281 passing Flutter tests; analyzer clean | Pending | `wake_activation_coordinator.dart`, `wake_word_service.dart`, [evidence](evidence/2026-12-10-wake-model/README.md) | IN_PROGRESS |
| F26–F28 Safe sync/migrations | Storage/Tasks | Missing/partial | Missing/partial | Revisions/outbox needed | CRUD needed | Owner auth | Conflict review | Local available | Paused | Needed | Recovery/conflict gates pending | Pending | Feature checklist and roadmap | IN_PROGRESS |
| F29–F33 Grounded intelligence | Chat/Library | Missing/partial | Missing/partial | Provenance needed | Search/files/streaming needed | Upload consent | Reviewed saves | Partial | Paused | Partial | Held-out evaluation pending | Pending | Feature checklist and roadmap | IN_PROGRESS |
| F31 Authenticated stateless cloud chat | Voice/text | Separate general-chat history; no private context; reject actions; cancel requests | Required owner/model configuration; sanitized bounded requests | No database mutations | Buffered `/api/v1/chat`; liveness and configuration endpoints | Supabase owner session required | Local action review retained | Local commands retained | Paused | No cloud record/action audit claimed | 97 gateway + 16 helper + 308 Flutter tests + 47 native checks passed; debug APK built | Pending | [Current evidence](evidence/2026-12-10-cloud-chat-readiness/README.md) | IN_PROGRESS |
| F34–F38 Automation/workflow | Tools/Timeline | Missing/partial | Discovery/manual scheduling | Existing/partial | Executor needed | Per-tool | Bound approval needed | Partial | Paused | Receipts needed | End-to-end gates pending | Pending | Feature checklist and roadmap | IN_PROGRESS |
| F39–F42 Data controls/quality/release | Settings/All | Missing/partial | Missing/partial | Export/deletion needed | Partial | Owner auth | Destructive review | Required | Paused | Needed | Release/device gates pending | Pending | Feature checklist and QA matrix | IN_PROGRESS |

## Historical component detail (reassessed, not release certification)

## Phase 0 — Foundation

| Feature | Screen | Frontend | Backend | Database | API | Permission | Confirmation | Offline | Sync | Audit | Tests | Real Device | Evidence | Status |
|---------|--------|----------|---------|----------|-----|------------|--------------|---------|------|-------|-------|-------------|----------|--------|
| Flutter project setup | — | ✅ | — | — | — | — | — | — | — | — | — | — | pubspec.yaml exists | IN_PROGRESS |
| Android config | — | ✅ | — | — | — | — | — | — | — | — | — | Pending | build.gradle.kts exists | IN_PROGRESS |
| Kotlin bridge | — | ✅ | — | — | — | — | — | — | — | — | — | Pending | nimmy_bridge.dart | IN_PROGRESS |
| Environment config | — | ✅ | — | — | — | — | — | — | — | — | — | — | app_config.dart | IN_PROGRESS |
| Local database | — | ✅ | — | ✅ | — | — | — | ✅ | — | — | ✅ | — | hive_nimmy_repository.dart | IN_PROGRESS |
| Error handling | — | ✅ | — | — | — | — | — | — | — | — | — | — | try/catch in controller | IN_PROGRESS |

## Phase 1 — Design System + App Shell

| Feature | Screen | Frontend | Backend | Database | API | Permission | Confirmation | Offline | Sync | Audit | Tests | Real Device | Evidence | Status |
|---------|--------|----------|---------|----------|-----|------------|--------------|---------|------|-------|-------|-------------|----------|--------|
| Dark theme | All | ✅ | N/A | N/A | N/A | — | — | ✅ | — | — | ✅ | Pending | app_theme.dart | IN_PROGRESS |
| Bottom navigation | Shell | ✅ | N/A | N/A | N/A | — | — | ✅ | — | — | ✅ (1) | Pending | app_shell.dart, app_shell_test.dart | IN_PROGRESS |
| Glass cards | Shared | ✅ | N/A | N/A | N/A | — | — | ✅ | — | — | ✅ | Pending | glass_card.dart | IN_PROGRESS |
| NimmyDialog | Shared | ✅ | N/A | N/A | N/A | — | ✅ | ✅ | — | — | ✅ (2) | Pending | nimmy_dialog.dart, design_system_test.dart | IN_PROGRESS |
| NimmySnackbar | Shared | ✅ | N/A | N/A | N/A | — | — | ✅ | — | — | ✅ (2) | Pending | nimmy_snackbar.dart, design_system_test.dart | IN_PROGRESS |
| LoadingShimmer | Shared | ✅ | N/A | N/A | N/A | — | — | ✅ | — | — | ✅ (2) | Pending | loading_shimmer.dart, design_system_test.dart | IN_PROGRESS |
| ErrorView | Shared | ✅ | N/A | N/A | N/A | — | — | ✅ | — | — | ✅ (2) | Pending | error_view.dart, design_system_test.dart | IN_PROGRESS |
| Structured Logging | Core | ✅ | N/A | N/A | N/A | — | — | ✅ | — | ✅ | ✅ (7) | Pending | nimmy_logger.dart, nimmy_logger_test.dart | IN_PROGRESS |
| Home screen | /home | ✅ | — | — | — | — | — | ✅ | — | — | ✅ (1) | Pending | dashboard_screen.dart, widget_test.dart | IN_PROGRESS |
| Tasks shell route | /tasks | ✅ | — | — | — | — | — | ✅ | — | — | ✅ (1) | Pending | tasks_screen.dart, app_shell_test.dart | IN_PROGRESS |
| Calendar shell route | /calendar | ✅ | — | — | — | — | — | ✅ | — | — | ✅ (1) | Pending | calendar_screen.dart, app_shell_test.dart | IN_PROGRESS |
| Memory screen | /memory | ✅ | — | ✅ | — | — | — | ✅ | — | ✅ | ✅ (1) | Pending | memory_screen.dart, app_shell_test.dart | IN_PROGRESS |
| Voice Center route | /voice | ✅ | — | — | — | Microphone | — | ✅ | — | — | ✅ (1) | Pending | voice_interaction_sheet.dart, app_shell_test.dart | IN_PROGRESS |
| More screen | /more | ✅ | — | — | — | — | — | ✅ | — | — | ✅ (1) | Pending | more_screen.dart, app_shell_test.dart | IN_PROGRESS |

## Phase 2 — Authentication

| Feature | Screen | Frontend | Backend | Database | API | Permission | Confirmation | Offline | Sync | Audit | Tests | Real Device | Evidence | Status |
|---------|--------|----------|---------|----------|-----|------------|--------------|---------|------|-------|-------|-------------|----------|--------|
| Sign up | /auth | ✅ | ✅ | ✅ | ✅ | — | — | ✅ | Paused (mobile) | — | ✅ (1) | Pending | auth_screen.dart, auth_service.dart, auth_screen_test.dart | IN_PROGRESS |
| Login | /auth | ✅ | ✅ | ✅ | ✅ | — | — | ✅ | Paused (mobile) | — | ✅ (1) | Pending | auth_screen.dart, auth_service.dart, auth_screen_test.dart | IN_PROGRESS |
| Logout | /settings | ✅ | ✅ | — | ✅ | — | ✅ | ✅ | Paused (mobile) | — | ✅ (1) | Pending | settings_screen.dart, auth_service_test.dart | IN_PROGRESS |
| Password reset | /auth | ✅ | ✅ | — | ✅ | — | ✅ | ✅ | — | — | ✅ (1) | Pending | auth_screen.dart, auth_service_test.dart | IN_PROGRESS |
| Session restore | Bootstrap | ✅ | ✅ | — | ✅ | — | — | ✅ | Paused (mobile) | — | ✅ (1) | Pending | app_bootstrap.dart, auth_service.dart | IN_PROGRESS |
| Account delete | /settings | ✅ | ✅ | ✅ | ✅ | — | ✅ | ✅ | Paused (mobile) | — | ✅ (1) | Pending | settings_screen.dart, auth_service_test.dart | IN_PROGRESS |
| RLS enforcement | — | — | — | ✅ | — | — | — | — | — | — | — | — | 015_mvp_action_foundation.sql | IN_PROGRESS |

## Phase 3 — Tasks + Projects + Goals + Habits

| Feature | Screen | Frontend | Backend | Database | API | Permission | Confirmation | Offline | Sync | Audit | Tests | Real Device | Evidence | Status |
|---------|--------|----------|---------|----------|-----|------------|--------------|---------|------|-------|-------|-------------|----------|--------|
| Productivity Models | All | ✅ | N/A | ✅ | N/A | — | — | ✅ | Paused (mobile) | — | ✅ (3) | Pending | task.dart, project.dart, goal.dart, habit.dart, task_model_test.dart | IN_PROGRESS |
| Hive + Cloud Repo | /tasks | ✅ | ✅ | ✅ | ✅ | — | — | ✅ | Paused (mobile) | — | ✅ (3) | Pending | nimmy_repository.dart, hive_nimmy_repository.dart, task_repository_test.dart | IN_PROGRESS |
| create_task tool | /tasks | ✅ | ✅ | ✅ | ✅ | — | ✅ | ✅ | Paused (mobile) | ✅ | ✅ (2) | Pending | tool_registry.dart, task_tool_registry_test.dart | IN_PROGRESS |
| edit_task tool | /tasks | ✅ | ✅ | ✅ | ✅ | — | ✅ | ✅ | Paused (mobile) | ✅ | ✅ (1) | Pending | tool_registry.dart, task_tool_registry_test.dart | IN_PROGRESS |
| complete_task tool | /tasks | ✅ | ✅ | ✅ | ✅ | — | ✅ | ✅ | Paused (mobile) | ✅ | ✅ (1) | Pending | tool_registry.dart, task_tool_registry_test.dart | IN_PROGRESS |
| delete_task tool | /tasks | ✅ | ✅ | ✅ | ✅ | — | ✅ (destructive) | ✅ | Paused (mobile) | ✅ | ✅ (1) | Pending | tool_registry.dart, task_tool_registry_test.dart | IN_PROGRESS |
| reschedule_task tool | /tasks | ✅ | ✅ | ✅ | ✅ | — | ✅ | ✅ | Paused (mobile) | ✅ | ✅ (1) | Pending | tool_registry.dart, task_tool_registry_test.dart | IN_PROGRESS |
| Task Intent Parser | Voice | ✅ | — | — | — | — | — | ✅ | — | — | ✅ (5) | Pending | intent_parser.dart, task_intent_parser_test.dart | IN_PROGRESS |
| Tasks Screen UI | /tasks | ✅ | — | ✅ | — | — | ✅ | ✅ | Paused (mobile) | — | ✅ (2) | Pending | tasks_screen.dart, tasks_screen_test.dart | IN_PROGRESS |

## Phase 4 — Calendar + Reminders + Scheduling

| Feature | Screen | Frontend | Backend | Database | API | Permission | Confirmation | Offline | Sync | Audit | Tests | Real Device | Evidence | Status |
|---------|--------|----------|---------|----------|-----|------------|--------------|---------|------|-------|-------|-------------|----------|--------|
| Calendar Event Model | All | ✅ | N/A | ✅ | N/A | — | — | ✅ | Paused (mobile) | — | ✅ (2) | Pending | calendar_event.dart, calendar_event_test.dart | IN_PROGRESS |
| Calendar Repository | /calendar | ✅ | ✅ | ✅ | ✅ | — | — | ✅ | Paused (mobile) | — | ✅ (3) | Pending | nimmy_repository.dart, in_memory_nimmy_repository.dart, hive_nimmy_repository.dart, supabase_nimmy_repository.dart, calendar_repository_test.dart | IN_PROGRESS |
| create_calendar_event tool | /calendar | ✅ | ✅ | ✅ | ✅ | — | ✅ | ✅ | Paused (mobile) | ✅ | ✅ (1) | Pending | tool_registry.dart, calendar_tool_registry_test.dart | IN_PROGRESS |
| edit_calendar_event tool | /calendar | ✅ | ✅ | ✅ | ✅ | — | ✅ | ✅ | Paused (mobile) | ✅ | ✅ (1) | Pending | tool_registry.dart, calendar_tool_registry_test.dart | IN_PROGRESS |
| reschedule_calendar_event tool | /calendar | ✅ | ✅ | ✅ | ✅ | — | ✅ | ✅ | Paused (mobile) | ✅ | ✅ (1) | Pending | tool_registry.dart, calendar_tool_registry_test.dart | IN_PROGRESS |
| delete_calendar_event tool | /calendar | ✅ | ✅ | ✅ | ✅ | — | ✅ (destructive) | ✅ | Paused (mobile) | ✅ | ✅ (1) | Pending | tool_registry.dart, calendar_tool_registry_test.dart | IN_PROGRESS |
| reschedule_reminder tool | /reminders | ✅ | ✅ | ✅ | ✅ | Notification | ✅ | ✅ | Paused (mobile) | ✅ | ✅ (1) | Pending | tool_registry.dart, reminders_screen.dart, calendar_tool_registry_test.dart | IN_PROGRESS |
| delete_reminder tool | /reminders | ✅ | ✅ | ✅ | ✅ | Notification | ✅ (destructive) | ✅ | Paused (mobile) | ✅ | ✅ (1) | Pending | tool_registry.dart, calendar_tool_registry_test.dart | IN_PROGRESS |
| Calendar Intent Parser | Voice | ✅ | — | — | — | — | — | ✅ | — | — | ✅ (6) | Pending | intent_parser.dart, calendar_intent_parser_test.dart | IN_PROGRESS |
| Calendar Screen UI | /calendar | ✅ | — | ✅ | — | — | ✅ | ✅ | Paused (mobile) | — | ✅ (3) | Pending | calendar_screen.dart, calendar_screen_test.dart | IN_PROGRESS |
| Reminders Reschedule Flow | /reminders | ✅ | ✅ | ✅ | ✅ | Notification | ✅ | ✅ | Paused (mobile) | ✅ | Manual UI | Pending | reminders_screen.dart | IN_PROGRESS |

## MVP Tools (Cross-Phase)

| Feature | Screen | Frontend | Backend | Database | API | Permission | Confirmation | Offline | Sync | Audit | Tests | Real Device | Evidence | Status |
|---------|--------|----------|---------|----------|-----|------------|--------------|---------|------|-------|-------|-------------|----------|--------|
| create_reminder | Voice/Reminders | ✅ | ✅ | ✅ | — | Notification | ✅ | ✅ | Paused (mobile) | ✅ | ✅ (3) | Pending | tool_registry.dart, intent_parser_test.dart | IN_PROGRESS |
| save_memory | Voice/Memory | ✅ | ✅ | ✅ | — | — | ✅ | ✅ | Paused (mobile) | ✅ | ✅ (1) | Pending | tool_registry.dart | IN_PROGRESS |
| Intent parser | Voice | ✅ | — | — | — | — | — | ✅ | — | — | ✅ (5) | — | intent_parser.dart | IN_PROGRESS |
| Confirmation gate | Voice | ✅ | ✅ | — | — | — | ✅ | — | — | ✅ | ✅ | — | confirmation_policy.dart | IN_PROGRESS |
| Audit trail | Audit | ✅ | ✅ | ✅ | — | — | — | ✅ | Paused (mobile) | ✅ | ✅ | — | audit_event.dart | IN_PROGRESS |
| **Voice Transport (LiveKit)** | Voice Center | ✅ | ✅ | — | ✅ | Microphone + token | ✅ | Partial | Paused (mobile) | ✅ logging | ✅ (16+5) | Pending | protocol_test.py, token_test.py | IN_PROGRESS |
| Voice Transport (device) | Voice Center | ✅ | — | — | — | Microphone | ✅ | ✅ | Paused (mobile) | — | ✅ (81) | Pending | voice_screen.dart, wake_word_service.dart | IN_PROGRESS |
| Hydro Liquid Bubble Orb + Floating Beam Particles | Web & Mobile | ✅ | — | — | — | — | — | ✅ | — | — | ✅ (Web node + `tsc`; Flutter test written) | Pending | `NimmyOrb3D.tsx`, `HydroSlimeMascot.tsx`, `nimmy_orb_widget.dart` | IN_PROGRESS |
| Floating Hydro Assistant Bubble + Drag-to-Bin Shatter + System Overlay | Global Shell + Android | ✅ | ✅ | ✅ | ✅ | Mic + SYSTEM_ALERT_WINDOW (optional) | ✅ | ✅ | Paused (mobile) | ✅ | ✅ (`hydroBubblePhysics.test.ts`, `hydro_bubble_overlay_test.dart`) | Pending | `HydroAssistantBubble.tsx`, `nimmy_hydro_bubble_overlay.dart`, `NimmyFloatingBubbleService.kt` | IN_PROGRESS |
| Bubble Studio + 10-Category Companion Settings | `/studio` (Web) + `/bubble-studio`, `/settings` (Mobile) | ✅ | — | Local Hive / localStorage | Native overlay bridge | SYSTEM_ALERT_WINDOW (optional) | — | ✅ | — | — | ✅ (`hydroStudioConfig.test.ts`, `companion_studio_settings_test.dart`) | Pending | `bubble_studio_screen.dart`, `settings_screen.dart`, `studio/page.tsx`, `companion_settings_controller.dart` | IN_PROGRESS |
| Intent parser | Voice | ✅ | — | — | — | — | — | ✅ | — | — | ✅ (5) | — | intent_parser.dart | IN_PROGRESS |

## Phase 6 — Hands-free Voice (historical component record)

The rows below preserve the earlier transport checks. The current F15/F16 rows
above supersede their old runner/model state. The device speech provider may use
the internet; an old offline checkmark does not certify offline STT. Wake v3 is
restricted to an explicitly started, foreground, owner-unlocked session.

| Feature | Screen | Frontend | Backend | Database | API | Permission | Confirmation | Offline | Sync | Audit | Tests | Real Device | Evidence | Status |
|---------|--------|----------|---------|----------|-----|------------|--------------|---------|------|-------|-------|-------------|----------|--------|
| Local wake-word event bridge | Voice | ✅ | — | — | ✅ | Microphone + notification | — | — | — | ✅ logging | ✅ analyzer + unit target | Pending | `lib/core/native/nimmy_wake_word_platform.dart`, `WakeWordRuntime.kt` | IN_PROGRESS |
| Hands-free wake → STT → controlled tool path | Voice | ✅ | ✅ existing MVP path | ✅ existing MVP path | ✅ bridge | Microphone | ✅ | Partial | Paused (mobile) | ✅ | Analyzer passes; full runner timed out | Pending | `voice_screen.dart`, `wake_word_service.dart`, `nimmy_controller.dart` | IN_PROGRESS |
| Visible microphone foreground service | Android | — | — | — | ✅ | Microphone + foreground service + notification | — | — | — | ✅ structured errors | Android build/device pending | Pending | `NimmyForegroundService.kt`, `AndroidManifest.xml` | IN_PROGRESS |
| Voice Transport: LiveKit room + agent | Voice Center | ✅ | ✅ new API routes ✅ | — | ✅ new routes | Microphone | ✅ | Partial | Paused (mobile) | ✅ | Analyzer passes; full runner timed out | Pending | voice protocols, token issuance tests | IN_PROGRESS |
| Voice Transport: on-device STT+TTS | Voice Center | ✅ | existing MVP path | ✅ existing MVP path | — | Microphone | ✅ | ✅ | Paused (mobile) | — | ✅ (81) | Pending | voice_screen.dart, native bridge | IN_PROGRESS |

## Phase 5 / 7 / 9 / 14 — Cognitive OS, Memory, Timeline & Web

| Feature | Screen | Frontend | Backend | Database | API | Permission | Confirmation | Offline | Sync | Audit | Tests | Real Device | Evidence | Status |
|---------|--------|----------|---------|----------|-----|------------|--------------|---------|------|-------|-------|-------------|----------|--------|
| Context-aware Chat & Gemini Function Calling | Voice / Web Chat | ✅ | ✅ | ✅ | ✅ | — | ✅ | ✅ | Paused (mobile) | ✅ | ✅ (26) | Pending | `llm_engine.py`, `nimmy_controller.dart`, `test_cognitive_os.py` | IN_PROGRESS |
| Controlled Server Tool Engine | Voice / Web | ✅ | ✅ | ✅ | ✅ | — | ✅ | ✅ | Paused (mobile) | ✅ | ✅ (26) | Pending | `tool_engine.py`, `routers/tools.py`, `confirmation_sheet.dart` | IN_PROGRESS |
| Persistent Semantic Memory Vault | Memory / Library | ✅ | ✅ | ✅ | ✅ | — | ✅ | ✅ | Paused (mobile) | ✅ | ✅ (26) | Pending | `memory_vault.py`, `storage_store.py`, `library/page.tsx` | IN_PROGRESS |
| Multi-turn Correction Engine | Voice / Web | ✅ | ✅ | ✅ | ✅ | — | ✅ | Partial | Paused (mobile) | ✅ | ✅ (26) | Pending | `correction_engine.py`, `voice_screen.dart`, `NimmyFeedbackModal.tsx` | IN_PROGRESS |
| "What Happened?" Timeline | Notes / Dashboard | ✅ | ✅ | ✅ | ✅ | — | — | ✅ | Paused (mobile) | — | ✅ (26) | Pending | `what_happened_engine.py`, `dashboard/page.tsx` | IN_PROGRESS |
| 7-Day Recording Retention Deletion | Tools Workbench | ✅ | ✅ | ✅ | ✅ | Microphone | ✅ | Partial | — | — | ✅ (26) | Pending | `recording_processor.py`, `storage_store.py` | IN_PROGRESS |
| Web Control Center & Magic Tools | /dashboard, /chat, /tools, /library | ✅ | ✅ | ✅ | ✅ | Mic (Web Speech) | ✅ | ✅ | Paused (mobile) | ✅ | ✅ (`tsc`, `next build` 10/10, 9 node) | N/A | `apps/web/src/app/dashboard/page.tsx`, `HudControlsBar.tsx`, `AudioVisualizerHUD.tsx`, `AutomationsHudPanel.tsx`, `hudTheme.ts` | IN_PROGRESS |
| Local-First LLM Engines (Ollama / OpenAI-compat) | Voice / Web Chat | — | ✅ | — | ✅ | — | ✅ | ✅ | — | ✅ | ✅ (`test_local_inference.py`, 3) | Pending | `services/ai-brain/app/services/inference/` | IN_PROGRESS |
| FTS5 + RRF Hybrid Memory & Chunking | Memory / Library | — | ✅ | ✅ | ✅ | — | ✅ | ✅ | Paused (mobile) | — | ✅ (`test_memory_fts_hybrid.py`, 3) | Pending | `storage_store.py`, `memory_vault.py`, `chunking.py` | IN_PROGRESS |
| Execution Traces FTS5 & Complexity Router | Telemetry / Intelligence | — | ✅ | ✅ | ✅ | — | — | ✅ | — | — | ✅ (`test_traces_and_routing.py`, 2) | Pending | `app/services/traces/`, `routers/intelligence.py` | IN_PROGRESS |
| Security Guardrails (Scanners, SSRF, Rate Limiter) | All `/api/v1/*` | — | ✅ | ✅ | ✅ | — | — | ✅ | — | ✅ | ✅ (`test_security_guardrails.py`, 6) | N/A | `app/services/security/`, `main.py` | IN_PROGRESS |
| Phase 10 Automation Scheduler, TOML Skills & MCP Bridge | Automations | — | ✅ | ✅ | ✅ | — | ✅ | ✅ | — | ✅ | ✅ (`test_automation_skills_mcp.py`, 3) | Pending | `app/services/automation/`, `routers/automations.py` | IN_PROGRESS |

> Current SDK, analyzer/test/build results and limitations are recorded in `docs/evidence/2026-12-10-mobile-baseline.md`. Physical Android verification remains pending.
