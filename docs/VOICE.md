# Nimmy Voice

Status: `IN_PROGRESS` (Phase 6). Two transports exist; neither is certified on a
physical device.

## 1. Transport selection

| Build flag | Transport | STT | TTS |
|-----------|-----------|-----|-----|
| `NIMMY_VOICE_TRANSPORT=device` (default) | On-device | `speech_to_text` (OS/on-device) | Android `TextToSpeech` via `NimmyNativeBridge` |
| `NIMMY_VOICE_TRANSPORT=livekit` | LiveKit Cloud room | LiveKit Inference STT | LiveKit Inference TTS |

Both transports implement the same `VoiceGateway` interface, so `VoiceScreen`,
the intent parser, confirmation sheet, and `ToolRegistry` are unchanged.

## 2. LiveKit architecture

```text
Flutter VoiceScreen
  ├─ PermissionService (microphone)
  ├─ LiveKitVoiceService (VoiceGateway)
  │    ├─ POST /api/v1/voice/token  (AI brain → short-lived, room-scoped token)
  │    ├─ Room.connect(wss URL, token)
  │    ├─ LocalParticipant.setMicrophoneEnabled(true)
  │    └─ JSON on data topic `nimmy.voice`
  │
  └─ unchanged app pipeline:
       transcript → NimmyIntentParser → ToolProposal → confirmation
       → ToolRegistry → repository + audit → response text → TTS request

LiveKit Cloud room
  └─ voice-agent worker (`services/voice-agent`, dispatched as `nimmy-voice`)
       ├─ Inference STT  → `transcript` packets
       ├─ Inference TTS  ← `speak` packets (exact app-authored text)
       └─ no LLM, no database, no tools, no audit writes
```

### Why the agent has no LLM

Nimmy already has one brain. A second conversational LLM inside the agent would
create a parallel path that could answer or act without the confirmation gate.
The agent is therefore a speech transport only. LiveKit Inference is used for
the models named in `services/voice-agent/app/config.py`, but the agent never
decides what to do.

This also means the agent cannot mutate state: it has no Supabase key, no
repository, and no `ToolRegistry`. `AGENTS.md` §9 is preserved.

## 3. Token issuance

`POST /api/v1/voice/token` in `services/ai-brain/app/routers/voice.py`.

- LiveKit API secret stays server-side; the app receives only a signed token.
- Each token grants exactly one room, one identity, and a TTL of 600 s by
  default (`NIMMY_VOICE_TOKEN_TTL_SECONDS`, 60–3600).
- The token embeds an explicit dispatch for the `nimmy-voice` agent.
- Identities are opaque: `user-<supabase uuid>` or `local-<device id>`.
- Authenticated requests are verified against Supabase Auth
  (`${SUPABASE_URL}/auth/v1/user`); a client-supplied user id is never trusted.
- Local-only installs require `NIMMY_VOICE_ALLOW_LOCAL=true` and a valid
  `X-Nimmy-Device-Id` (8–40 chars, stored in Android Keystore-backed storage).
  This flag must stay `false` in production.
- Token minting is rate-limited in-process per identity
  (`NIMMY_VOICE_TOKEN_RATE_LIMIT`, default 30/hour). Multi-instance deployments
  must also enforce a shared edge limit.

## 4. Data protocol (`nimmy.voice`)

Authoritative implementations:

- `services/voice-agent/app/protocol.py`
- `apps/mobile/lib/services/voice/voice_protocol.dart`

Client → agent:

| Type | Fields | Meaning |
|------|--------|---------|
| `capture.start` | `request_id` | Begin forwarding final/partial transcripts |
| `capture.stop` | `request_id` | Stop forwarding |
| `capture.cancel` | `request_id` | Drop the capture and any partial text |
| `speak` | `request_id`, `text` (≤1200 chars) | Speak exactly this text |
| `speak.stop` | `request_id` | Interrupt current speech |
| `ping` | — | Liveness/round-trip check |

Agent → client:

| Type | Fields | Meaning |
|------|--------|---------|
| `transcript` | `request_id`, `text`, `final`, `language?` | STT output |
| `speech.started` | `request_id` | TTS began |
| `speech.done` | `request_id`, `status` | `completed`, `interrupted`, or `error` |
| `state` | `value` | `listening`, `idle` |
| `error` | `code`, `message`, `request_id?` | Protocol/provider/transport error |

Guarantees enforced by the protocol layer and tests:

- version must be `1`;
- request ids are 1–64 chars of `[A-Za-z0-9_-]`;
- packets over 16 KiB, malformed UTF-8/JSON, empty text, and text over 1200
  chars are rejected;
- transcripts are truncated to 8000 chars;
- unknown message types are rejected rather than guessed.

The protocol carries no tool names, SQL, user identity assertions, or
authorization claims.

## 5. Configuration

Server (`services/voice-agent`, AI brain):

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

Mobile (`--dart-define`):

```text
NIMMY_AI_BASE_URL=https://<ai-brain-host>
NIMMY_VOICE_TRANSPORT=livekit
```

No LiveKit secret is compiled into the app.

## 6. Local wake word (unchanged)

- The local Android wake-word service uses a visible microphone
  foreground-service notification.
- Wake events cross an EventChannel as metadata only.
- A wake event pauses the detector, starts command capture, routes the
  transcript through the existing intent → confirmation → controlled-tool path,
  then resumes detection.
- Text and manual microphone capture remain fallbacks.
- The bridge reports `WAKE_ENGINE_UNAVAILABLE` when the app-specific classifier
  is absent.

`apps/mobile/android/app/src/main/assets/wakeword/nimmy.onnx` is still absent.
It must be an openWakeWord-compatible classifier trained and evaluated for both
`Hey Nimmy` and `Nimmy`.

## 7. Verification evidence

### Verified in this environment

```text
$ python -m compileall -q services/voice-agent/app services/ai-brain/app
COMPILEALL_OK

$ cd services/voice-agent && python -m pytest tests/ -v
16 passed in 0.14s

$ cd services/ai-brain && python -m pytest tests/test_voice_tokens.py -v
5 passed (with livekit-api 2.0.1 installed)
```

The token test decodes the JWT and asserts room scope, `roomJoin`, subject
identity, and presence of the `nimmy-voice` dispatch marker.

Static API verification against the published `livekit-agents 1.8.13` wheel:

- `AgentServer`, `AgentSession`, `Agent`, `inference.STT/TTS/TurnDetector`,
  `TurnHandlingOptions`, `UserInputTranscribedEvent`, `ErrorEvent` all exported.
- `AgentSession.start(agent, *, room=..., room_options=...)` signature matches.
- `AgentSession.say(text, *, allow_interruptions=...)` and
  `SpeechHandle.wait_for_playout()/interrupted` match.
- `AgentSession` explicitly skips response generation when no LLM is set
  (`agent_activity.py`: `elif self.llm is None: return`).
- `LocalParticipant.publish_data(payload, *, reliable=..., topic=...)` and
  `DataPacket.data/topic` match (`livekit 1.3.0`).
- `JobContext.add_shutdown_callback` accepts a zero-arg coroutine.

### Not verified

- The agent worker has **not** been run. Installing `livekit-agents` in this
  environment fails because PyAV requires system ffmpeg development libraries
  that are not installed, and no LiveKit credentials are available.
- The Flutter app was **not** analyzed, built, or run here: no Flutter/Dart SDK
  in this environment.
- No LiveKit Cloud room, token, session, transcript, or TTS playback has been
  observed.
- No physical Android device test.
- Hindi/Hinglish quality with the default Inference STT/TTS models is
  unmeasured. This matters because Nimmy must support English, Hindi, and
  Hinglish; model choice may need to change after measurement.
- Latency, battery, background/screen-off behavior, interruption handling, and
  reconnect behavior are unmeasured.
- No end-to-end test of `voice → intent → tool → confirmation → database →
  audit → TTS` over LiveKit exists yet.

## 8. Privacy and security boundary

- Audio is published to the LiveKit room only while the user is capturing.
- `SECURITY`/`ANDROID` permissions still gate microphone access in the app.
- Transcripts are private user data. The agent logs only packet types, request
  ids, and error classes — never transcript text.
- The agent has no database, tool, repository, or audit authority.
- A short TTL and per-identity rate limit bound token abuse. Token issuance
  requires a verified Supabase user unless local mode is explicitly enabled.
- LiveKit records participant identity and room name in its logs; Nimmy uses
  opaque ids only and never emails or display names.

## 9. Files

- `apps/mobile/lib/services/voice/voice_protocol.dart`
- `apps/mobile/lib/services/voice/voice_token_client.dart`
- `apps/mobile/lib/services/voice/livekit_voice_service.dart`
- `apps/mobile/lib/services/voice/voice_gateway_factory.dart`
- `apps/mobile/lib/services/voice/voice_service.dart`
- `apps/mobile/lib/core/config/app_config.dart`
- `apps/mobile/lib/core/bootstrap/app_bootstrap.dart`
- `apps/mobile/lib/features/voice/voice_screen.dart`
- `apps/mobile/lib/main.dart`
- `services/voice-agent/app/{agent,config,protocol}.py`
- `services/voice-agent/tests/test_protocol.py`
- `services/ai-brain/app/routers/voice.py`
- `services/ai-brain/app/services/livekit_tokens.py`
- `services/ai-brain/tests/test_voice_tokens.py`
- `docker-compose.yml`, `.env.example`, `.github/workflows/ci.yml`
