# NIMMY — PHASE 5: AI Brain + Controlled Tool System

## Current cloud chat slice — 10 December 2026

**IN_PROGRESS.** The [current evidence record](../evidence/2026-12-10-cloud-chat-readiness/README.md)
covers the narrower stateless authenticated chat gateway and mobile boundary.
It includes 97 passing HTTP-mocked gateway checks, 16 helper checks, 308 Flutter
tests, 47 native checks, clean analysis and a hosted debug APK build. Exact
commands, file locations and unresolved live-service/physical-device gates are
recorded separately. The gateway
does not execute tools or replace the persistent full AI Brain described below.
Historical completion checkboxes in this document are not a current phase pass.

> Status: `IN_PROGRESS` (Backend cognitive core, Gemini function calling, tool confirmation gate, mobile/web wiring verified in software; Flutter analyzer/test rerun and physical device check pending due to absent Flutter SDK on Termux)

## 1. GOAL
Upgrade Nimmy's Python FastAPI AI Brain into a full, user-isolated cognitive engine with real context assembly, native Gemini function calling, multilingual (English / Hindi / Hinglish) NLU & time parsing, application-owned `ToolProposal` staging & confirmation enforcement, persistent SQLite storage, and real client wiring across mobile and web.

## 2. FEATURES
- **Context Assembly**: Injects relevant user memories, pending tasks, upcoming reminders, calendar events, confirmed correction rules, local timezone, and recent session turns into reasoning.
- **Gemini Native Function Calling**: Uses `functionDeclarations` for read-only grounded loops (`search_memory`, `search_tasks`, `what_happened`, `plan_day`) and controlled `ToolProposal` emission for state-changing tools (`create_reminder`, `create_task`, `complete_task`, `reschedule_task`, `create_calendar_event`, `save_memory`, `create_note`, `launch_app`).
- **Multilingual Offline Cognitive Engine**: Supports English, Hindi, and Hinglish scheduling/tasks/memories/notes, AM/PM ambiguity clarification, `"What should I do now?"` prioritization, `"Plan my day"`, `"What happened?"`, and self-correction turns.
- **Controlled Execution Endpoint**: `POST /api/v1/tools/execute` and `POST /api/v1/tools/cancel` enforce `requires_confirmation`, `request_id` idempotency, input validation, and append-only audit trails.

## 3. DEPENDENCIES
- `fastapi`, `uvicorn`, `pydantic`, `httpx`, `python-dotenv`, `python-jose[cryptography]`, `livekit-api`, `pytest` (installed in `services/ai-brain/.venv`).
- Flutter: `dio`, `provider`, `flutter_secure_storage`, `uuid`.
- Web: Next.js 16.3.5, React 19, TypeScript 5.

## 4. UI SCREENS
- Mobile: `VoiceScreen` (`apps/mobile/lib/features/voice/voice_screen.dart`), `ConfirmationSheet` (`apps/mobile/lib/widgets/confirmation_sheet.dart`).
- Web: `/chat` (`apps/web/src/app/chat/page.tsx`), `/dashboard` (`apps/web/src/app/dashboard/page.tsx`), `/tools` (`apps/web/src/app/tools/page.tsx`), `/library` (`apps/web/src/app/library/page.tsx`), `HydroAssistantBubble` (`apps/web/src/components/HydroAssistantBubble.tsx`).

## 5. USER FLOWS
1. User submits voice or text command -> `POST /api/v1/chat`.
2. Knowledge router + context assembler retrieve user-scoped memories/tasks/reminders/rules.
3. AI Brain returns conversational reply OR typed `ToolProposal` (audited as `proposed`).
4. Client presents `ConfirmationSheet` (mobile) or confirmation card (web).
5. User confirms -> `ToolRegistry` (mobile) / `POST /api/v1/tools/execute` (server) validates, executes idempotently, persists, and logs `confirmed` -> `executed` audit rows.

## 6. DATABASE CHANGES
- Persistent user-scoped SQLite store (`services/ai-brain/app/services/storage_store.py`) covering `memories`, `tasks`, `reminders`, `calendar_events`, `notes`, `recordings`, `conversation_turns`, `feedback_events`, `corrections`, and `audit_logs`.
- Compatible with Supabase PostgreSQL migrations `001`–`015`.

## 7. API CONTRACTS
- `POST /api/v1/chat` -> `ChatResponse` (`reply`, `intent`, `tool_proposals`, `tool_calls`, `requires_confirmation`, `clarification`, `knowledge_route`, `retrieved_memories`).
- `POST /api/v1/tools/execute` -> `ToolExecuteResponse`.
- `POST /api/v1/tools/cancel` -> cancellation audit entry.
- `GET /api/v1/tools/audit`, `GET /api/v1/tools/agenda`.
- `GET/POST/PATCH/DELETE /api/v1/tasks`, `GET/POST/PATCH/DELETE /api/v1/memory`.

## 8. PERMISSIONS & 9. SECURITY
- Auth guard (`services/ai-brain/app/services/auth_guard.py`): verifies Supabase Bearer tokens or HS256 JWT; fails closed `401` on invalid tokens or when `NIMMY_ALLOW_LOCAL_BRAIN=false`; scopes local mode strictly by `X-Nimmy-Device-Id`; ignores client-supplied `user_id` in JSON payloads.
- Configurable CORS origins (`NIMMY_CORS_ORIGINS`).
- Secret exposure grep clean across mobile and web client source.

## 10. ERROR STATES & 11. OFFLINE BEHAVIOR
- Mobile `NimmyController` falls back cleanly to enhanced local `NimmyIntentParser` and local Hive advisory if `NimmyApiClient` is unreachable.
- Web `api.ts` returns explicit `offline: true` / `transport_mode: "local_offline"` without fabricating fake records.

## 12. TESTS
- `services/ai-brain`: 26/26 pytest tests passing (including `test_ai_brain.py`, `test_voice_tokens.py`, and `test_cognitive_os.py`).
- `services/voice-agent`: 16/16 pytest tests passing (`test_protocol.py`).
- `apps/web`: 4/4 `hydroBubblePhysics.test.ts` passing; `./node_modules/.bin/tsc --noEmit`, `npm run lint` (0 errors, 32 pre-existing warnings), & `npm run build` (9/9 static pages) verified.
- `apps/mobile`: `ai_controller_integration_test.dart` added; Flutter test suite NOT yet re-run on Termux (Flutter SDK absent).

## 13. GATES
- [x] BACKEND COMPLETE (`services/ai-brain` + `services/voice-agent` tested)
- [x] WEB FRONTEND COMPLETE (`tsc` + `next build` verified)
- [x] SECURITY COMPLETE (user isolation, invalid token rejection, secret grep verified)
- [x] ERROR HANDLING COMPLETE (offline fallback + confirmation gating)
- [ ] MOBILE FLUTTER ANALYZE/TEST RERUN (blocked on Termux: Flutter SDK not installed here)
- [ ] REAL DEVICE VERIFICATION (pending physical Android test run)

## 14. KNOWN LIMITATIONS
- `.env` currently has `GEMINI_API_KEY`, `SUPABASE_URL`, and `SUPABASE_ANON_KEY` empty; live cloud Gemini calls and Supabase RLS are verified via mocked HTTP/unit tests rather than live keys.
- `flutter` SDK is not present on this Termux host, so Dart changes (`voice_screen.dart`, `nimmy_controller.dart`, `api_client.dart`, `confirmation_sheet.dart`, etc.) await `flutter analyze` and `flutter test` on a Flutter-enabled host.
