# Phase 6 — Voice, STT, TTS, and Nimmy Orb

> Current review (2026-12-10): **IN_PROGRESS**. The historical checkmarks and raw
> results below apply to their original revisions, not this development branch.
> Current changes, tests and limitations are in
> [the wake-model evidence](../evidence/2026-12-10-wake-model/README.md),
> [the model contract](../WAKE_WORD_MODEL.md) and
> [the feature checklist](../FEATURE_CHECKLIST.md).
> Cloud repository synchronization is paused. API auth is required by default;
> device IDs are not owner authentication. Applicable real-device gates remain open.

## Current implementation and verification — 10 December 2026

The bundled `nimmy-experimental-20261210-v3` classifier recognizes Nimmy and Hey
Nimmy. The app-owned Java `WakeOnnxPipeline` caches its ONNX Runtime sessions and
implements the frozen raw PCM16 → mel → embedding → classifier contract. Input is
16 kHz mono PCM16; classifier tensors are `[1,16,96]` → `[1,1]`. Manifest hashes,
shapes, golden fixtures and experimental activation approval are required before
the microphone becomes active; streaming warmup precedes ready status. Invalid
assets keep manual voice/text fallback available. The calibrated manifest owns
the threshold, currently a strict score greater than 0.5.

One `WakeActivationCoordinator` subscribes near the application root. It requires
opt-in and an explicitly started run, a foreground unlocked owner, an active owner
session, an idle controller and no competing audio owner. Event IDs, generations,
timestamps and session checks reject duplicates and stale detections. It queues
one token for Home-to-Voice or an already-open Voice screen; gateway readiness
precedes token consumption. Native pause and acknowledged audio release precede
device STT capture. Lock/background clear tokens and revoke generations;
notification Turn off revokes run intent. Restored consent does not start capture.
Wake does not authenticate the owner or approve an action. Automatic wake never
connects LiveKit, and the phone's device speech provider may use the internet.

### Fresh model evaluation

| Held-out set | Result |
| --- | --- |
| Nimmy, fresh synthetic speakers | 350/400 detections (87.5%) |
| Hey Nimmy, fresh synthetic speakers | 388/400 detections (97.0%) |
| Synthetic near-miss phrases | 22/1,600 false clips (1.375%) |
| LibriSpeech test-other | 1 false event / 5.341547 real-audio hours |
| ESC-50 folds 4 and 5 | 0 false events / 1.111111 real-audio hours |
| Combined fresh real negatives | 1 event / 6.452658 hours = 0.1550/hour |

Real negatives were independently primed per-recording streams. Source exposure
excludes inserted silence and tails; no tail events occurred. This is not one
continuous household recording. The failed v2 benchmark (115 events/10.6966h)
was reused for v3 development and is not its independent final test. No private
owner recordings, physical phone, or fresh independent music/TV benchmark were
used. The experimental integration gate passed; the original owner gate of
90/100 intended activations and at most one false activation in eight
representative hours remains open.

### Current software results and remaining gates

The [evidence bundle](../evidence/2026-12-10-wake-model/README.md) retains exact
commands, raw outputs, asset hashes, source files and test scope. Current output:

```text
No issues found! (ran in 3.3s)
00:13 +281: All tests passed!
PASS 47 native host checks including real ONNX streaming parity.
```

The native result uses the actual approved bundled assets and ordinary activation
gate, without an inspection override. It is a JVM/CPU host check, not an Android
Gradle build or device trial. Flutter host regressions use fake platform/gateway
boundaries. Physical recognition, microphone/TTS, interruption, permission denial,
latency, battery and APK acceptance remain separate gates. Background, screen-off
and locked-app wake are unsupported. Current source includes
`WakeOnnxPipeline.java`, `WakeModelManifest.java`, `WakeCaptureGate.java`,
`NimmyWakeWordEngine.kt`, `WakeWordRuntime.kt`, `wake_word_service.dart`,
`wake_activation_coordinator.dart`, `wake_activation_scope.dart`, the Voice and
Settings integrations, and their host/Dart regressions. Phase 6 stays `IN_PROGRESS`.

## Historical transport implementation record

The following implementation notes and raw outputs predate the wake-v3 slice.
Their absent-classifier, unavailable-Flutter and old runner statements describe
that earlier environment; the current results above supersede them. The earlier
device/on-device terminology does not guarantee offline speech recognition.

## GOAL

Provide a truthful voice-first path with local wake detection boundaries, command STT, controlled tools, confirmation, TTS, interruption, and text fallback.

Two interchangeable voice transports are supported:

1. **device** (default): on-device `speech_to_text` + native Android TTS.
2. **livekit**: LiveKit Cloud room + the `services/voice-agent` worker using
   LiveKit Inference STT/TTS.

## FEATURES

- Voice state model, wake-word bridge, visible Android microphone service,
  command capture, TTS bridge, wake-to-command wiring, orb state updates, and
  recovery messages.
- `VoiceGateway` abstraction so both transports share one app pipeline.
- LiveKit token issuance with room scoping, TTL, Supabase user verification,
  local-device mode, and per-identity rate limiting.
- Versioned `nimmy.voice` data protocol for transcripts, exact-text speech, and
  transport errors.
- Agent speaks only app-authored text; it has no LLM and no tool authority.
- **Hydro Liquid Bubble Orb + Floating Beam Particles** (`NimmyOrb3D.tsx` WebGL Fresnel/caustics shader + `NimmyOrbWidget` Flutter fluid membrane) with state-reactive colors/motion (`idle`, `listening`, `thinking`, `speaking`, etc.) and ascending beam particles.
- **Floating Draggable Hydro AI Assistant Bubble + Drag-to-Bin Particle Shatter** (`HydroAssistantBubble.tsx` on Web, `NimmyHydroBubbleOverlay` in Mobile `AppShell`), with edge snapping, bottom dismiss bin with radial droplet/beam shatter burst + restore pill, and tap-to-open command/chat sheet wired to controlled confirmation & backend/local pipelines.

## DEPENDENCIES

Flutter speech-to-text, `livekit_client` 2.14 (optional transport), Android
microphone and notification permissions, Android foreground-service microphone
support, trained `wakeword/nimmy.onnx`, existing intent parser, ToolRegistry,
repository, and audit path.

Server: FastAPI AI brain, `livekit-api` 2.0.1, LiveKit Cloud project, and
`livekit-agents` 1.8.x for the voice worker.

## UI SCREENS / USER FLOWS

Voice screen supports text and manual microphone fallback. When the local
service is enabled and a valid model is installed: IDLE → wake event →
LISTENING → STT → existing confirmation/tool flow → TTS → IDLE.

LiveKit transport flow:

```text
microphone permission
→ POST /api/v1/voice/token
→ room.connect + setMicrophoneEnabled
→ capture.start
→ transcript packets (partial/final)
→ existing intent/confirmation/ToolRegistry path
→ speak(response text)
→ speech.done
```

## DATABASE CHANGES / API CONTRACTS

No new database schema. Wake detection emits status, phrase, score, timestamp,
and error metadata only. State-changing actions continue through existing typed
tools and audit events.

New API:

- `GET /api/v1/voice/status` — reports whether LiveKit is configured; no secrets.
- `POST /api/v1/voice/token` — returns `url`, `token`, `room`, `identity`,
  `agent_name`, `expires_at`.

Token rules: 600 s default TTL, one room per token, explicit `nimmy-voice`
dispatch, opaque identity, Supabase-verified user or explicit local mode,
30 tokens/hour/identity.

New data topic `nimmy.voice`; full contract in `docs/VOICE.md` §4.

## PERMISSIONS / SECURITY

`RECORD_AUDIO`, `POST_NOTIFICATIONS`, foreground service microphone
declaration, visible notification, and runtime checks. Wake service has no
database or network authority.

LiveKit: API secret is server-only; tokens are short-lived and room-scoped;
the agent has no database, tool, repository, or audit authority; transcripts
are never logged. Local-only voice requires an explicit server flag and a
device id stored in Keystore-backed storage; it must be disabled in production.

## ERROR STATES / OFFLINE BEHAVIOR

Permission denial, missing classifier, unavailable microphone, background
restriction, STT failure, no speech, TTS failure, token/auth failure, token
rate limit, room connect timeout, dropped room, and offline conditions retain a
readable error and text/manual fallback. Cloud-independent wake and parsing
boundaries are local; the existing cloud sync state remains separate.

The LiveKit transport requires network access. When the token endpoint or room
is unreachable, the app reports the failure and the user can type instead;
`NIMMY_VOICE_TRANSPORT=device` remains the offline-capable fallback.

## TESTS with actual output

```text
$ python -m compileall -q services/voice-agent/app services/ai-brain/app
COMPILEALL_OK

$ cd services/voice-agent && python -m pytest tests/ -v
============================== 16 passed in 0.14s ==============================

$ cd services/ai-brain && python -m pytest tests/test_voice_tokens.py -v
============================== 5 passed in 1.05s ===============================

$ cd apps/web && node --test tests/hydroBubblePhysics.test.ts
ℹ tests 4 | pass 4 | fail 0

$ cd apps/web && npx tsc --noEmit && npm run build
✓ Compiled successfully in 23.1s
✓ Generating static pages using 1 worker (9/9) in 1445ms
```

- Protocol tests cover version/type/request-id validation, malformed UTF-8 and
  JSON, oversized packets, text bounds, event shaping, device-id validation,
  and config defaults/overrides.
- Token tests cover opaque identity resolution, local-device failure,
  fail-closed missing settings, sliding-window rate limiting, and JWT claims
  (room scope, `roomJoin`, subject, agent dispatch marker).

Not run:

- `flutter analyze` / `flutter test` — Flutter/Dart SDK unavailable here.
- Agent runtime — `livekit-agents` install fails because PyAV needs system
  ffmpeg libraries; no LiveKit credentials.
- Physical device tests.

Prior phase evidence (2026-10-24): `flutter analyze --no-pub` → 0 issues;
`flutter test` → 81/81 passed. Those runs predate the LiveKit changes and must
be repeated before Phase 6 can move forward.

## ACCEPTANCE CRITERIA

The implementation is not complete until a real device demonstrates:

1. no-touch wake;
2. command transcript without the wake phrase;
3. controlled confirmation;
4. real database/audit mutation;
5. TTS response;
6. interruption;
7. return to idle;
8. the same flow over `NIMMY_VOICE_TRANSPORT=livekit`, including token fetch,
   connect, transcript, exact-text speech, and reconnect/drop recovery;
9. measured English/Hindi/Hinglish transcription quality;
10. measured latency and battery cost.

## KNOWN LIMITATIONS

- The trained wake classifier asset is absent.
- The LiveKit path is scaffolded and unit-tested at the protocol/token layer but
  has never connected to a real room.
- The agent worker has not been executed in this environment.
- Mobile compilation and analyzer status for the LiveKit client wiring are
  unverified.
- Model/voice IDs are defaults from LiveKit documentation and may need
  adjustment for Hindi/Hinglish quality and cost.
- Screen-off/background/locked behavior, battery cost, latency, false
  activations, and Android device compatibility have not been measured.

## VERIFICATION RESULTS

Status: `IN_PROGRESS`.

- Linux/Python protocol + token tests: passing (evidence above).
- Python compile: clean.
- Mobile analyzer/tests: not run for these changes.
- LiveKit runtime: not run.
- Real device: not run.

No completion claim is made.

## FILES CHANGED

New:

- `services/voice-agent/app/__init__.py`
- `services/voice-agent/app/agent.py`
- `services/voice-agent/app/config.py`
- `services/voice-agent/app/protocol.py`
- `services/voice-agent/tests/test_protocol.py`
- `services/voice-agent/requirements.txt`
- `services/voice-agent/Dockerfile`
- `services/voice-agent/README.md`
- `services/ai-brain/app/services/livekit_tokens.py`
- `services/ai-brain/app/routers/voice.py`
- `services/ai-brain/tests/test_voice_tokens.py`
- `apps/mobile/lib/services/voice/voice_protocol.dart`
- `apps/mobile/lib/services/voice/voice_token_client.dart`
- `apps/mobile/lib/services/voice/livekit_voice_service.dart`
- `apps/mobile/lib/services/voice/voice_gateway_factory.dart`
- `apps/mobile/test/services/voice_protocol_test.dart`
- `apps/mobile/test/services/voice_token_client_test.dart`
- `apps/mobile/lib/features/nimmy_orb/hydro_bubble_physics.dart`
- `apps/mobile/lib/features/nimmy_orb/nimmy_hydro_bubble_overlay.dart`
- `apps/mobile/test/features/hydro_bubble_overlay_test.dart`
- `apps/mobile/lib/models/companion_config.dart`
- `apps/mobile/lib/core/state/companion_settings_controller.dart`
- `apps/mobile/lib/features/bubble_studio/bubble_studio_screen.dart`
- `apps/mobile/test/features/companion_studio_settings_test.dart`
- `apps/mobile/android/app/src/main/kotlin/ai/nimmy/nimmy/NimmyFloatingBubbleService.kt`
- `apps/web/src/lib/hydroBubblePhysics.ts`
- `apps/web/src/lib/hydroStudioConfig.ts`
- `apps/web/src/components/HydroAssistantBubble.tsx`
- `apps/web/src/components/HydroSlimeMascot.tsx`
- `apps/web/src/app/studio/page.tsx`
- `apps/web/tests/hydroBubblePhysics.test.ts`
- `apps/web/tests/hydroStudioConfig.test.ts`

Modified:

- `apps/mobile/lib/features/nimmy_orb/nimmy_orb_widget.dart`
- `apps/mobile/lib/features/shell/app_shell.dart`
- `apps/mobile/lib/features/settings/settings_screen.dart`
- `apps/mobile/lib/features/more/more_screen.dart`
- `apps/mobile/lib/features/dashboard/dashboard_screen.dart`
- `apps/mobile/lib/core/router/app_router.dart`
- `apps/mobile/lib/core/native/nimmy_bridge.dart`
- `apps/mobile/android/app/src/main/AndroidManifest.xml`
- `apps/mobile/android/app/src/main/kotlin/ai/nimmy/nimmy/NimmyBridgeChannel.kt`
- `apps/web/src/components/NimmyOrb3D.tsx`
- `apps/web/src/components/Navbar.tsx`
- `apps/web/src/components/FeatureGrid.tsx`
- `apps/web/src/components/JadugarComponents.tsx`
- `apps/web/src/components/NimmyFeedbackModal.tsx`
- `apps/web/src/components/TechStackShowcase.tsx`
- `apps/web/src/app/globals.css`
- `apps/web/src/app/layout.tsx`
- `apps/web/src/app/page.tsx`
- `apps/web/src/app/paper/page.tsx`
- `apps/web/src/app/dashboard/page.tsx`

- `services/ai-brain/app/main.py`
- `services/ai-brain/app/config.py`
- `services/ai-brain/app/schemas.py`
- `services/ai-brain/requirements.txt`
- `apps/mobile/pubspec.yaml`
- `apps/mobile/lib/core/config/app_config.dart`
- `apps/mobile/lib/core/bootstrap/app_bootstrap.dart`
- `apps/mobile/lib/features/voice/voice_screen.dart`
- `apps/mobile/lib/main.dart`
- `apps/mobile/lib/services/voice/voice_service.dart`
- `apps/mobile/lib/services/auth/auth_service.dart`
- `docker-compose.yml`
- `.env.example`
- `.github/workflows/ci.yml`
- `docs/VOICE.md`
- `docs/ARCHITECTURE.md`
- `docs/FEATURE_MATRIX.md`
- `docs/IMPLEMENTATION_STATUS.md`
- `docs/TODO.md`
- `docs/QA_CHECKLIST.md`
