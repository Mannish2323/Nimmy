# Nimmy Cloud Gateway — authenticated chat

A stateless FastAPI service for Vercel. It provides real Gemini conversation
through Supabase Auth; it **does not execute device actions**.

## Deploy to Vercel

Import the `Mannish2323/Nimmy` Git repository with the **Root Directory**
set to `services/nimmy-cloud-gateway`. This directory contains `app.py`,
`requirements.txt`, and `.python-version`.

Set these server-side environment variables on Vercel:

| Variable | Meaning |
| --- | --- |
| `SUPABASE_URL` | URL of the *owner-selected* Supabase project |
| `SUPABASE_ANON_KEY` | Supabase public publishable/legacy anon key |
| `NIMMY_OWNER_SUBJECTS` | Owner's verified Supabase Auth user ID |
| `GEMINI_API_KEY` | Secret Gemini key; **server only** |
| `GEMINI_MODEL` | A currently supported model ID (verify in Google AI Studio) |

Use Supabase Auth email/password for the owner. A successful `GET /health` is
only service health, *not* proof that Gemini or Supabase Auth are working.
Verify unauthenticated requests return 401, a wrong owner returns 403, and
a real owner can request `POST /api/v1/chat`.

Then rebuild the existing Flutter app with **public** client settings:

```bash
cd apps/mobile
flutter pub get --enforce-lockfile
flutter build apk --debug --no-pub \
  --dart-define=SUPABASE_URL=https://YOURPROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLIC_KEY \
  --dart-define=NIMMY_AI_BASE_URL=https://YOUR-DEPLOYMENT.vercel.app \
  --dart-define=NIMMY_AI_GATEWAY_MODE=chat_only
```

The published Nimmy 1.2.0 APK has **no cloud URL configured**. Rebuilding is
mandatory. Sign in to Supabase in the app after owner unlock. If sign-in isn't
complete, local actions still work; cloud chat is unavailable.

## Contract and boundaries

`POST /api/v1/chat` accepts existing Flutter messages, session, timezone,
source and context fields. It verifies the Bearer session at Supabase Auth's
`/auth/v1/user` endpoint, checks an optional owner allowlist, and sends only
messages and a safe system instruction to Gemini. **Unverified client context
is ignored**, not sent to the model. Responses include an empty tool proposal
list and `actions_executed: false`.

Flutter's `chat_only` routing tries typed, local commands **first**. A
reviewed reminder, task or memory never becomes a simulated model action.
The existing full Python AI Brain API is separate and not replaced by this
service.

No cloud memory sync, durable scheduling, background wake service, provider
tool calling, database writes or cross-device conflict resolution exists here.
Do not deploy the full SQLite-backed AI Brain as an ephemeral Vercel function
and claim persistent data. Add a secure Postgres-backed store with RLS and
a real offline sync protocol before calling these features ready.

## Tests

```bash
python -m pip install -r requirements.txt pytest
python -m pytest tests -q
```

Unit tests mock upstream HTTP. Real account, provider billing, deployed endpoint,
Android install and microphone checks are separate acceptance requirements.
