# Nimmy

**A personal Android assistant for voice, memory, tasks, and controlled actions.**

The primary application is `apps/mobile` (Flutter with Kotlin Android services).
`services/ai-brain` supplies an optional FastAPI reasoning and tool layer. This
repository also contains a web control center. Development prioritizes Android,
its data, and real device behavior.

## Start here

- [Feature checklist](docs/FEATURE_CHECKLIST.md): fixes, unfinished capabilities,
  new modules, and explicit acceptance criteria.
- [Development roadmap](docs/DEVELOPMENT_ROADMAP.md): implementation order,
  dependencies, and runnable milestones.
- [Research decisions](docs/RESEARCH_NOTES.md): primary sources and design decisions.
- [Current status](docs/IMPLEMENTATION_STATUS.md) and
  [verification evidence](docs/evidence/2026-12-10-foundation.md).
- [Product contract](PRODUCT_SPEC.md) and [agent rules](AGENTS.md).

## Current boundaries

Source exists for local tasks/projects/goals/habits, reminders, memory, controlled
tool proposals, audit history, device speech/TTS, foreground recording, an app
launcher, and the interactive hydro bubble. The backend includes persistent
SQLite memory, model adapters, retrieval, and automation/MCP discovery. Source
presence does not prove that every workflow has passed Android device testing.

Important limits on this development branch:

- Cloud repository synchronization is deliberately paused. The previous merge
  could overwrite offline edits. Startup and sign-in keep using local storage;
  signing in does not migrate or upload the local repository.
- Local data is currently device-scoped. Account-scoped encrypted storage and
  safe migration remain required work. Sign-out does not erase local data.
- Account switching also needs context isolation: existing conversation/local
  context can be sent using the next account's API token. This is a release
  blocker; the current build is not suitable for multiple owners sharing a device.
- Configured AI/voice services still receive their requests. Pausing repository
  sync does not disable network inference or best-effort backend tool execution.
  A locally successful tool can still create server records; the mobile client
  currently ignores mirroring failures rather than confirming reconciliation.
- The custom `wakeword/nimmy.onnx` classifier is missing. Tap-to-talk remains the
  fallback; always-available wake activation has not been verified.
- Opening another app is an Android launch action. Actions inside other apps
  require separately supported integrations.
- Live models, Supabase RLS, release signing, and physical Android behavior
  require their own evidence. No whole product phase is marked complete.
- The default Gemini model needs migration. Review the
  [model-lifecycle finding](docs/RESEARCH_NOTES.md#9-model-lifecycle) and validate
  the provider adapter before enabling live Gemini.

## Repository

| Path | Purpose |
| --- | --- |
| `apps/mobile/` | Primary Flutter app and Kotlin bridge/services |
| `services/ai-brain/` | FastAPI, model adapters, controlled tools, SQLite |
| `services/voice-agent/` | Optional LiveKit voice-agent protocol |
| `apps/web/` | Existing Next.js control center |
| `database/migrations/` | Supabase schema/RLS; live verification pending |
| `docs/` | Feature status, research, development plan, and test evidence |

Existing Go/Rust/C++ experiments are not required for this Android slice.
No second native Android application is imported on this branch.

## Mobile development

Use the Flutter and Android versions pinned in
[the primary Android workflow](.github/workflows/android-primary.yml).
From `apps/mobile`:

```bash
flutter pub get --enforce-lockfile
flutter analyze
flutter test
flutter build apk --debug
```

Build configuration uses `SUPABASE_URL`, `SUPABASE_ANON_KEY`,
`NIMMY_AI_BASE_URL`, `NIMMY_TIMEZONE`, and `NIMMY_VOICE_TRANSPORT`.
Service-role keys and model-provider keys belong only on a secured backend.
The Supabase anon key is a public client identifier, not a service-role secret.
For an Indian device, configure `NIMMY_TIMEZONE=Asia/Kolkata` explicitly when
checking date/time parsing.

Flutter reads these values through `--dart-define`, not the backend `.env` or
ordinary exported shell variables. For local development with the optional AI
client disabled:

```bash
flutter run --dart-define=NIMMY_TIMEZONE=Asia/Kolkata --dart-define=NIMMY_AI_BASE_URL=
```

`NIMMY_AI_BASE_URL` defaults to empty. The standard debug APK therefore uses the
supported local command path and has no general cloud-answer service configured.
There is no in-app backend URL editor: changing a server `.env` does not configure
an installed APK. Enabling the backend requires rebuilding with the public client
configuration, for example from `apps/mobile`:

```bash
flutter build apk --debug \
  --dart-define=NIMMY_AI_BASE_URL=https://nimmy.example.com \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_KEY
```

Use your reachable HTTPS backend origin without `/api/v1`. For the implemented
mobile authentication flow, configure the backend for the same Supabase project,
then open Settings → account card → Sign In in the rebuilt app. Its access token
supplies Bearer authentication; a backend URL or device ID alone does not satisfy
the default server policy. If `NIMMY_OWNER_SUBJECTS` is set, the signed-in subject
must be allowed. Signing in does not enable cloud record sync. See the
[API setup and authentication contract](docs/API.md#setup-and-authentication) and
[mobile setup](apps/mobile/README.md#voice-and-network-configuration); live model,
login and device behavior still require the documented verification gates.

## Backend development

From `services/ai-brain`, use a Python virtual environment:

```bash
python -m venv .venv
.venv/bin/python -m pip install -r requirements.txt pytest
.venv/bin/python -m pytest -q
.venv/bin/python -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

Bearer authentication is required by default. `NIMMY_ALLOW_LOCAL_BRAIN=true`
explicitly enables unauthenticated development mode; a device ID in that mode
is a namespace, not an identity credential. Use a trusted local connection and
configure real authentication before exposing the API. See
[.env.example](.env.example) and
[backend migration notes](docs/evidence/2026-12-10-backend-hardening.md).

## Verification

Current raw test/build output belongs in `docs/evidence/`. Historical pass counts
are not proof for a new revision. CI configuration is not a completed CI run, an
APK build is not a device test, and sign-in is not proof of synchronization.
Use the [QA checklist](docs/QA_CHECKLIST.md) before changing a feature status.
