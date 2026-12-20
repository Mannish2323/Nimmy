# Nimmy voice and Hydro Bubble

Status: `IN_PROGRESS` (Phase 6). This describes the primary Flutter app. The
separate `apps/android-native` experiment does not supply capabilities to this
runtime. Current checks and remaining gates belong in the [integration evidence](evidence/2026-12-10-master-build.md)
and [orb/quick-sheet evidence](evidence/2026-12-10-microdroplet-orb.md).
Implementation and host tests do not certify physical microphone behavior,
provider quality, wake accuracy, latency or battery use.

## Default setup and transport selection

A normal build uses the device recognizer and has **no AI backend URL by default**. Opted-in Gemini connections can generate natural speech directly in the app; no Android TTS fallback is used for the main voice screen or quick sheet.
`AppConfig.fromEnvironment()` defaults `NIMMY_VOICE_TRANSPORT` to `device` and
`NIMMY_AI_BASE_URL` to the empty string. Bootstrap creates no AI API client when
the URL is empty; supported local commands use the parser and controlled tools.
A general cloud answer requires an explicitly configured service.

| Selection | Recognition | Speech output | Requirements |
| --- | --- | --- | --- |
| `device` (default) | `speech_to_text`, using the installed Android recognizer | Gemini Aoede for the latest opted-in personal AI reply; otherwise text | Mic permission and installed recognition support; configured Gemini key and supported speech model for cloud audio |
| `livekit`, or an explicitly opened cloud voice route | LiveKit room and configured STT provider | LiveKit agent/provider TTS | AI brain URL, authorized token issuance, LiveKit credentials and running worker |

“Device” identifies the gateway, not a guarantee of offline recognition.
`VoiceService.startCommandCapture` defaults `onDevice` to false; engine behavior
and offline language availability require checks on the intended phone. Device
English selects `en_IN`; Hindi/Hinglish select `hi_IN`. Device voice volume and
response-speech enablement are applied before speech. LiveKit language and voice are server-managed, not changed by the device locale controls. The Aurora Bloom Home/Voice mascot uses real assistant state, recognition level, and for supported local Gemini WAV playback, samples at Android's reported playback position. It does not fabricate audio for unknown levels.

Sources: [AppConfig](../apps/mobile/lib/core/config/app_config.dart),
[bootstrap](../apps/mobile/lib/core/bootstrap/app_bootstrap.dart),
[gateway factory](../apps/mobile/lib/services/voice/voice_gateway_factory.dart),
[device gateway](../apps/mobile/lib/services/voice/voice_service.dart).

## Capture, review and cancellation

1. Unlock Nimmy and explicitly start the microphone in Voice or the floating
   bubble's quick sheet. Typing uses the same controller/tool path.
2. The surface requests mic permission and reserves the shared audio lease.
   If wake detection may own audio, its native pause must acknowledge
   `audioReleased=true` before capture begins. Another surface cannot acquire
   that lease at the same time.
3. Partial recognition updates editable text. A final transcript enters the
   controller, which selects a response or a single pending `ToolProposal`.
4. Review the exact action/arguments. Confirm, edit or cancel. Proposal identity
   and session/interaction generations reject stale approvals and old async
   results. Edited reminder data must be reviewed again.
5. The controlled tool records the actual outcome. Spoken replies are optional.
   Failed/stopped playback does not undo a saved action or justify rerunning an
   already committed mutation.

Local parser examples include `Remember that I prefer jasmine tea`, `Remind me
in 10 minutes to stretch`, and `Schedule a meeting tomorrow at 5 PM`. These are
reviewable examples, not unrestricted natural-language coverage. Check title,
interpreted date/time, timezone, recipient or app. Missing/ambiguous details,
unsupported recurrence and unavailable integrations must remain visible rather
than being guessed as success.

The visible review has an **explicit voice-approval microphone**. It listens
only after that control is tapped. Its one-use session binds to the current
proposal and owner. It accepts exact short decisions including `yes`, `confirm`,
`haan`, `हाँ`, `no`, `nahi`, `नहीं` and `cancel`. `Yes but change the time` is not
unconditional approval. Buttons remain available; editing/leaving review
revokes the old voice approval. This is not an always-on yes/no channel or a
universal voice-only dialog manager.

`stopListening()` finalizes recognition; `cancelListening()` discards capture.
Explicit Cancel invalidates late transcripts. Capture startup is tracked so
cancellation can wait for startup completion and then clean up before releasing
the lease. Quick-sheet text remains usable while that cleanup waits. A cleanup
failure retains the lease and reports a warning rather than opening a second
microphone session. Stopping a committed action's spoken reply preserves its
written result. With a remote transport, a successful stop call can mean the
request was sent, not that remote playback acknowledged silence.

Sources: [controller](../apps/mobile/lib/core/state/nimmy_controller.dart),
[Voice screen](../apps/mobile/lib/features/voice/voice_screen.dart),
[quick sheet](../apps/mobile/lib/features/nimmy_orb/nimmy_hydro_bubble_overlay.dart),
[approval control](../apps/mobile/lib/features/voice/voice_approval_control.dart),
[approval policy](../apps/mobile/lib/services/voice/voice_approval_session.dart),
[phrase parser](../apps/mobile/lib/services/voice/wake_phrase_parser.dart), and
[shared coordinator](../apps/mobile/lib/services/voice/wake_word_service.dart).

## Hydro Bubble and state feedback

`NimmyOrbWidget` defaults to `NimmyOrbStyle.droplets`: a sphere of separate,
translucent aqua droplets with transparent gaps and depth ordering. There is no
filled membrane, compulsory face, hat or ornamental ring. Touch produces a
bounded spring deformation and return. This is a visual particle renderer,
not a scientific fluid solver.

| Existing state | Visible meaning |
| --- | --- |
| `idle` | Ready |
| `wakeDetected` | Wake detected |
| `listening` | Listening |
| `transcribing` | Finishing transcript |
| `understanding`, `thinking` | Thinking |
| `confirming` | Review action |
| `executing` | Completing action |
| `success` | Action completed |
| `speaking` | Speaking |
| `error` | Needs attention |
| `cancelled` | Cancelled |
| `recording` | Recording |
| `offline` | Offline |

These are caller-supplied rendering inputs, not evidence that every workflow
implements a complete formal state machine. Studio uses local preview state;
previewing listening or success does not alter the controller or start a mic.

`audioLevel` is nullable. Voice and the quick sheet forward available recognizer
callbacks through `SpeechLevelNormalizer`, which maps the observed range for
that capture. These are relative samples, not calibrated decibels. No sample
means activity animation; playback amplitude is not fabricated. The outer
floating bubble has no shared meter and passes null. Continuous orb work pauses
for reduced motion, battery-saver animation, disabled `TickerMode`, app
backgrounding and disposal. No frame-rate, battery-saving or physical-phone
smoothness claim follows from this implementation.

The overlay owns gestures: tap opens the quick sheet, double tap opens Voice,
long press opens Studio, and drag to the bin dismisses with a restore control.
The renderer receives drag deformation without competing for the gesture.
Size, tint, speed, breathing, touch following, haptics and optional edge snapping
remain configurable. `companion` is a separate opt-in style preserving saved
eyes, hats and expressions; character-only controls are hidden for droplets.

Sources: [shared facade](../apps/mobile/lib/features/nimmy_orb/nimmy_orb_widget.dart),
[renderer](../apps/mobile/lib/features/nimmy_orb/hydro_droplet_orb.dart),
[motion](../apps/mobile/lib/features/nimmy_orb/hydro_droplet_motion.dart),
[appearance configuration](../apps/mobile/lib/models/companion_config.dart),
[Studio](../apps/mobile/lib/features/bubble_studio/bubble_studio_screen.dart), and
[level normalizer](../apps/mobile/lib/services/voice/speech_level_normalizer.dart).

## Wake detection: trained experimental model

The app bundles `nimmy-experimental-20261210-v3`, a real trained classifier for
**Hey Nimmy** and **Nimmy**. Its compact manifest records provenance, licenses,
asset hashes, tensor contract and fresh held-out results. The default native
host gate passes 47 checks using actual ONNX Runtime inference. See the
[model report](WAKE_WORD_MODEL.md) and [raw evidence](evidence/2026-12-10-wake-model/README.md).
Positive evaluation is synthetic: 388/400 Hey Nimmy and 350/400 Nimmy detections.
Separate fresh speech/environmental trials yielded one false event in 6.452658
hours. Owner, phone, music/TV and continuous household acceptance remain open.

`VoicePreferenceStore` persists consent per owner. Restoring it does not start a
microphone. Explicit Settings enablement starts a requested run only with the
owner unlocked, the activity resumed and required permissions available.
Detection suspends on lock/background. Notification Stop revokes the run and
pending activation; it cannot silently restart after a later unlock.

App-owned Java/Kotlin caches the mel, embedding and classifier ONNX sessions.
It uses raw PCM16 amplitudes and deterministic warmup. Required assets, hashes,
tensors, golden cases and a passed experimental quality gate are checked before
live capture; failures leave manual mic/text available.

A single `WakeActivationCoordinator` validates fresh unique native detections,
session/generation and foreground authority. It opens Voice with a one-use
activation token. Voice waits for native `audioReleased=true`, then rechecks the
session before device command capture; it does not automatically open LiveKit.
Stale, duplicate and replayed events cannot start a second command session.

Say **Hey Nimmy**, wait for **Listening**, then speak the command. There is no
command pre-roll transfer, so an uninterrupted wake-plus-command can lose its
beginning. Wake inference is local; phone command speech may use internet.
A phrase is not owner authentication. Boot, lock-screen, screen-off and sustained
background wake operation are not supported claims.

Sources: [model contract](../apps/mobile/android/app/src/main/assets/wakeword/README.md),
[wake service](../apps/mobile/lib/services/voice/wake_word_service.dart),
[activation coordinator](../apps/mobile/lib/services/voice/wake_activation_coordinator.dart),
[consent store](../apps/mobile/lib/services/voice/voice_preference_store.dart), and
[native pipeline](../apps/mobile/android/app/src/main/java/ai/nimmy/nimmy/wake/WakeOnnxPipeline.java).

## Owner access, local vault and sync boundary

Private UI starts locked and locks after backgrounding. Android 11+ uses
biometric or device-credential verification; older supported versions use device
credentials. A PIN, pattern or password is required. A cancelled or failed unlock
keeps private content hidden. Owner changes invalidate outstanding work and close
the old session. This is a UI/native-operation gate; the data key is not claimed
to be cryptographically bound to a biometric prompt.

Production bootstrap opens an encrypted, owner-scoped Hive repository, with key
material in secure storage. Local and signed-in profiles use different
namespaces. Legacy device-wide data belongs to the local profile; signing in
does not upload or assign it to whichever cloud account appears. Key loss or
migration conflicts surface rather than silently replacing the vault with an
empty database.

Repository cloud sync remains deliberately blocked until durable pending writes,
conflict/version checks and deletion replay are implemented. Authentication does
not enable that sync. This is not an all-network-off switch: explicitly
configured AI calls, execution receipts, authentication and cloud voice have
separate network paths.

Sources: [owner lock](../apps/mobile/lib/services/auth/owner_lock_service.dart),
[native verification](../apps/mobile/android/app/src/main/kotlin/ai/nimmy/nimmy/OwnerAccess.kt),
[encrypted repository](../apps/mobile/lib/services/storage/hive_nimmy_repository.dart),
[sync gate](../apps/mobile/lib/services/storage/cloud_sync_unavailable_exception.dart).

## Optional LiveKit deployment

Keep LiveKit keys server-side. The app requests a short-lived room-scoped token
from `POST /api/v1/voice/token`, connects the room, and exchanges JSON on
`nimmy.voice`. The worker in `services/voice-agent` performs STT/TTS only; it has
no LLM, application database or tool authority. Transcripts enter the existing
controlled action/review path.

Tokens verify Supabase users when configured. Explicit local development mode
requires `NIMMY_VOICE_ALLOW_LOCAL=true` and a device identifier; it is not a
production authentication substitute. Default token TTL is 600 seconds (range
60–3600), and the default in-process rate limit is 30 tokens/hour per identity.
Multi-instance deployments need a shared edge limit.

Server configuration:

```text
LIVEKIT_URL
LIVEKIT_API_KEY
LIVEKIT_API_SECRET
NIMMY_VOICE_AGENT_NAME=nimmy-voice
NIMMY_VOICE_STT_MODEL=assemblyai/assemblyai-stt-3-7-realtime-agent
NIMMY_VOICE_STT_LANGUAGE=multi
NIMMY_VOICE_TTS_MODEL=fishaudio/s2.1-pro
NIMMY_VOICE_TTS_VOICE=<provider voice id>
NIMMY_VOICE_ALLOW_LOCAL=false
NIMMY_VOICE_TOKEN_TTL_SECONDS=600
NIMMY_VOICE_TOKEN_RATE_LIMIT=30
SUPABASE_URL
SUPABASE_ANON_KEY
```

Mobile opt-in example:

```sh
flutter run \
  --dart-define=NIMMY_AI_BASE_URL=https://your-ai-brain.example \
  --dart-define=NIMMY_VOICE_TRANSPORT=livekit
```

These are setup examples, not evidence of a live provider session. Validate model
availability, language quality and voice settings against the deployment's
account. See the [voice-agent setup](../services/voice-agent/README.md).

### Protocol reference

Authoritative implementations: [Dart protocol](../apps/mobile/lib/services/voice/voice_protocol.dart)
and [worker protocol](../services/voice-agent/app/protocol.py).

| Direction | Type | Main fields / meaning |
| --- | --- | --- |
| Client → agent | `capture.start` | `request_id`; start forwarding transcripts |
| Client → agent | `capture.stop`, `capture.cancel` | `request_id`; finish or discard capture |
| Client → agent | `speak` | `request_id`, exact app-authored text (≤1200 characters) |
| Client → agent | `speak.stop`, `ping` | Stop speech / liveness check |
| Agent → client | `transcript` | `request_id`, `text`, `final`, optional language |
| Agent → client | `speech.started`, `speech.done` | Start, then completed/interrupted/error |
| Agent → client | `state`, `error` | State or code/message/request identifier |

Version is 1; request IDs use 1–64 characters from `[A-Za-z0-9_-]`. Malformed and
oversized packets and unknown message types are rejected. The protocol carries
no SQL, tool names or client-supplied authorization claims. Cancellation
generations guard delayed connection results; real provider interruption and
reconnection remain deployment/device acceptance gates.

## Verification boundaries

The workspace reset required source reconstruction; pre-reset test results are
historical and cannot certify reconstructed files. Use the current integration
and scoped evidence linked above for newly recorded commands/results. A host
renderer PNG is not a physical-phone screenshot, and protocol/token unit tests
are not live service tests.

Physical/live acceptance remains necessary for owner prompts, real account
login/logout, microphone release, English/Hindi/Hinglish STT/TTS, wake accuracy,
notification delivery, screen-off/killed-app behavior, LiveKit audio, and
latency/CPU/GPU/battery. No such new hardware or account tests are claimed here.
