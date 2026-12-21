# Nimmy Voice Agent (LiveKit)

## Choose one worker per dispatch name

| Android entry | Server dispatch | Process | Function |
| --- | --- | --- | --- |
| Live · Aoede | `Nimmy` | `python -m app.realtime start` | Gemini Live conversation in Hindi, English or Hinglish |
| Cloud command audio | `nimmy-voice` | `python -m app.agent start` | Speech transport for commands with app-side confirmation |

Talk to Nimmy can also use phone recognition and direct Gemini speech. A saved
phone key stays on the phone. It does not configure either server.

### Realtime voice setup

1. On the worker host install `requirements.txt` in a dedicated environment.
   Provide the three LiveKit server variables below and a restricted
   `GOOGLE_API_KEY` through the host secret store. The default model is
   `gemini-3.8-live`. Set `NIMMY_GEMINI_LIVE_MODEL` only for a supported
   Google Live model with Aoede access. Provider and room usage may incur costs.
2. Verify the project has no other active deployment registered as `Nimmy`.
   The existing Agent Builder and a Python implementation with this name
   would compete for dispatch. Run only the chosen implementation.
3. Start `bash deploy/nimmy-livekit realtime` from the repo root. The default
   Docker entry point runs the command worker. Override its command with
   `python -m app.realtime start` when deploying a separate realtime service.
4. Use the authenticated AI Brain route
   `POST /api/v1/voice/token?mode=realtime`. It checks the owner and returns
   a short-lived microphone-only publisher grant for one room. Use the
   full-voice Android configuration or pair the local app with that temporary
   token. Never enter a provider key in the room-token field.
5. Check a two-turn call, interruption, a network disconnect and immediate
   microphone release on hang-up and background. Check that room access
   expires for a new join and a different participant cannot send commands.
   Record only outcomes, never tokens or private audio.

This worker accepts the AI Brain mobile dispatch metadata and a matching
signed-in participant identity. It has no tools, text channel, database or
video input. It never forwards audio to another provider on failure.
The setup is unverified on live infrastructure.

## Command audio

The command worker provides STT and TTS without moving action authority out of the app.

```text
Nimmy Flutter app
  ├─ acquires a scoped LiveKit token from the AI brain
  ├─ joins a per-session room and publishes the microphone
  └─ sends/receives JSON on the `nimmy.voice` data topic
        ↕
LiveKit Cloud room
        ↕
This agent (Python)
  ├─ LiveKit Inference STT  → transcript packets
  ├─ LiveKit Inference TTS  ← exact text sent by the app
  └─ no LLM, no database, no tools, no audit writes
```

## Why the command worker has no LLM

Nimmy already has one brain: the app's intent parser, confirmation gate, and
`ToolRegistry`. Adding a second conversational LLM would bypass that pipeline
and let the model mutate state directly. The agent therefore only transcribes
and speaks. The app still runs:

```text
transcript → intent → confirmation → ToolRegistry → repository/audit → response text
```

## Configuration

| Variable | Required | Default |
|----------|----------|---------|
| `LIVEKIT_URL` | yes | — |
| `LIVEKIT_API_KEY` | yes | — |
| `LIVEKIT_API_SECRET` | yes | — |
| `NIMMY_VOICE_AGENT_NAME` | no | `nimmy-voice` |
| `NIMMY_VOICE_STT_MODEL` | no | `assemblyai/assemblyai-stt-3-7-realtime-agent` |
| `NIMMY_VOICE_STT_LANGUAGE` | no | `multi` |
| `NIMMY_VOICE_TTS_MODEL` | no | `fishaudio/s2.1-pro` |
| `NIMMY_VOICE_TTS_VOICE` | no | LiveKit Inference default voice |
| `NIMMY_VOICE_LOG_LEVEL` | no | `INFO` |

`LIVEKIT_API_SECRET` must never be shipped to Flutter or the web bundle. The
mobile app only receives short-lived, per-session tokens from the AI brain.

## Run

```bash
cd services/voice-agent
python -m venv .venv
. .venv/bin/activate
pip install -r requirements.txt
python -m app.agent dev
```

Then start a voice session from the app, or run with LiveKit Cloud:

```bash
lk agent create   # first deployment
lk agent deploy   # later deployments
```

The worker registers as `nimmy-voice` and is only dispatched explicitly by the
token issued from `POST /api/v1/voice/token` on the AI brain.

## Protocol

See `app/protocol.py` for the authoritative message contract and
`docs/VOICE.md` for the full architecture and verification status.

Client → agent:

- `capture.start` `{request_id}`
- `capture.stop` / `capture.cancel` `{request_id}`
- `speak` `{request_id, text}` (text ≤ 1200 chars)
- `speak.stop` `{request_id}`
- `ping`

Agent → client:

- `transcript` `{request_id, text, final, language?}`
- `speech.started` `{request_id}`
- `speech.done` `{request_id, status}`
- `state` `{value}`
- `error` `{code, message, request_id?}`

## Tests

```bash
cd services/voice-agent
python -m pytest tests/ -v
```

The unit tests cover the dependency-free protocol/config layer. A live agent
session requires LiveKit Cloud credentials and has not been verified in this
repository yet.

## Natural speech

For LiveKit rooms, configure NIMMY_ELEVEN_VOICE_ID with an authorized ElevenLabs voice ID and ELEVEN_API_KEY in worker secrets. Restart the worker. With an explicit ID and no key the session fails closed. Without an ID the existing LiveKit Inference engine remains selected. Check the room, worker dispatch and speech completion with a real device. Test interruption, cancellation, and a stale stop after a new request. Never put worker secrets in Flutter.

For a phone without a voice backend, select Gemini in AI connections, enable Nimmy natural voice and choose Test & activate. The test checks text access. Ask a short question through Talk to Nimmy to verify speech access separately. The app submits only the active Gemini reply for expressive audio. This additional request can incur charges. Playback uses in-memory WAV on Android, with no Android system synthesis fallback on the Voice screen. Local tool results stay text-only in this mode. Voice input uses the phone recognizer and may require network access. This is turn-based conversation.

## Nimmy project launcher

From the repository root, link the Nimmy project with `lk cloud auth` on a
networked development host. The launcher selects the Nimmy subdomain explicitly.
Alternatively supply LIVEKIT_URL, LIVEKIT_API_KEY and LIVEKIT_API_SECRET together
through the server environment. Keep credentials out of the repository and APK.

1. Run `deploy/nimmy-livekit check` to validate the project URL and presence of settings only.
2. In the voice worker Python environment with requirements installed, run
   `deploy/nimmy-livekit worker`.
3. In a separate AI brain environment with its dependencies and Supabase settings
   (SUPABASE_URL and SUPABASE_ANON_KEY), run `deploy/nimmy-livekit brain`.
   This binds to loopback port 8000. A physical phone needs a reachable HTTPS
   AI brain endpoint. The Vercel chat gateway does not host this worker.

Both commands select nimmy-voice and disable local voice identity. The separate
Agent Builder draft does not implement the app's packet protocol. Configuration
checks do not prove a live Android connection.
