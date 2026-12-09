# NIMMY — Master TODO

> Categories: BLOCKING, HIGH, MEDIUM, LOW, FUTURE
> Rule: Never hide unfinished work. `[ ]` → `[x]` only after verification with evidence.

---

## BLOCKING
- [ ] **Cloud keys empty in `.env`** — `GEMINI_API_KEY`, `SUPABASE_URL`, and `SUPABASE_ANON_KEY` are currently empty (local cognitive mode & SQLite store work without them).
- [ ] **Flutter SDK absent on Termux host** — Mobile Dart changes (`voice_screen.dart`, `nimmy_controller.dart`, `api_client.dart`, `confirmation_sheet.dart`, `jadugar_theme.dart`, `app_shell.dart`, `ai_controller_integration_test.dart`) require `flutter analyze` and `flutter test` on a Flutter-equipped host.
- [x] **State management consolidation** — pubspec lists only `provider`.

## HIGH

- [x] Create `docs/phases/PHASE_5.md` and update `docs/IMPLEMENTATION_STATUS.md`
- [ ] Create `docs/phases/PHASE_7.md` .. `PHASE_18.md` as each phase completes verification
- [x] Upgrade `services/ai-brain` cognitive core (`llm_engine.py`, `tool_engine.py`, `storage_store.py`, `auth_guard.py`, `memory_vault.py`, `nlp_datetime.py`) with Gemini function calling, Hinglish NLU, self-correction, real timeline, and 7-day retention deletion
- [x] Verify `services/ai-brain` (26/26 pytest passing including negative security & Gemini mock tests) and `services/voice-agent` (16/16 pytest passing)
- [x] Wire FastAPI AI brain with mobile `NimmyController` & `NimmyApiClient` (awaiting Flutter test rerun)
- [x] Upgrade `apps/web` (`/chat`, `/dashboard`, `/library`, `/tools`, `api.ts`) to real persistent backend + confirmation gates (`tsc`, `node --test`, `next build` verified)
- [ ] Implement Supabase `goals` and `habits` migrations + real CRUD in `SupabaseNimmyRepository` (currently no-op stubs at lines 348–366)
- [ ] Implement native `AudioRecordingDaemon.kt` for Phase 8 foreground audio capture
- [ ] Android physical device verification for notifications, voice, recording, and offline-reconnect sync
- [ ] Provide and evaluate `apps/mobile/android/app/src/main/assets/wakeword/nimmy.onnx`

## MEDIUM

- [ ] Remove Go gateway from `docker-compose.yml` or wire production auth parity (currently optional/unused by mobile & web)
- [ ] Create Dockerfile for `services/ai-brain` service
- [ ] Add CI/CD pipeline (`.github/workflows/`)
- [x] Add structured logging throughout mobile app (`nimmy_logger.dart`)
- [x] Implement `flutter_secure_storage` for auth tokens (`auth_service.dart`)

## LOW

- [ ] Add custom adaptive app icon and production splash assets
- [ ] Configure ProGuard/R8 rules for Android release build
- [ ] Add code coverage reporting

## FUTURE

- [ ] Rust/C++/Go modules (only if benchmarks justify — `AGENTS.md` §8)
- [ ] Multi-device sync conflict resolution UI
- [ ] Supabase `pgvector` server-side embedding search parity
- [ ] Desktop and wearable platforms
