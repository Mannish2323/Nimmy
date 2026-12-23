# Nimmy Voice — staged backend workflow

Current verified condition (23 Dec 2026): existing Vercel project
`nimmy-voice-m2323` has no deployment, no repository link and empty root
directory. It has Supabase URL, publishable key and owner email configured,
but no LiveKit signing credentials. LiveKit project already has a single
Agent Builder Nimmy agent configured with Gemini Live, Aoede and greeting
interruption; its worker reports Sleeping with zero replicas. Do not create
a second agent with the same name.

## Function sequence

1. Android's explicit Live button checks owner session and microphone.
2. It sends the signed-in Supabase access token to
   `POST /api/v1/voice/token?mode=realtime` over HTTPS.
3. Dedicated FastAPI gateway validates the token against Supabase Auth,
   rejects anonymous, unconfirmed and non-owner identities, and uses a
   server-only LiveKit signing key. Each token has one unique room,
   microphone publish/subscribe only, no data-channel tool authority,
   a short expiry, and exactly one dispatch for existing agent `Nimmy`.
4. Android joins via LiveKit SDK, publishes mic, receives remote audio.
   Gemini Live handles speech turns and interruption. The app releases the
   microphone and room on cancel/background/owner change.
5. Readiness checks report configuration, not live calls. A sleeping worker
   requires a rollout or demand-wake verification. The first real call must
   establish delivery, Aoede greeting, Hinglish and interruption.
6. Only after these gates, build the Android `full_voice` APK with public
   endpoint/auth settings; retain direct Home, jelly animation and saved
   personal keys. Do not put LiveKit or model secrets in the APK.

## Local execution evidence

- Source staged with an empty Root Directory, 4 allowlisted files, and a
  byte-identical copy of the existing LiveKit JWT implementation.
- Python 3.12 gateway unit/contract tests: **12 passed**, real JWT signing
  with dummy key; authentication network mocked; no paid requests.
- Deployment probe tests: **3 passed**, token values not echoed. Public
  liveness is not real audio acceptance.
- No server credentials were generated, deployed or changed yet.

## Execution gates

- Local, free: stage allowlisted source, compile and run mocked auth/real
  signed-JWT shape tests. GitHub workflow performs these checks only;
  it never deploys, creates keys, or uses paid voice inference.
- Approval before external configuration: create or securely supply a
  dedicated LiveKit signing credential for existing project, set
  `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET` in the existing
  Vercel project (sensitive server variables), preserve Supabase settings.
  Use a verified stable owner subject allowlist in addition to the
  confirmed owner email when available. Never paste credentials into chat.
- Deploy reviewed source to Vercel. Verify `/health`, `/ready` and
  unauthenticated/invalid/wrong-owner token denial; test signed-in owner
  with a short-lived test session. No token output in logs.
- Token rate limiter is per process, not globally durable. Add a shared
  rate limiter or reviewed platform rate-limit policy before enabling
  sustained metered use; set usage caps on the provider and test failure.
- Verify existing Nimmy worker status; wake/redeploy current version only
  if approved. Do not duplicate it. Run exactly one consented real voice
  smoke test. No successful call claim without observed session.
- P01 and animated APK patch is separately reviewed. Merge/push/deploy
  only after explicit review/approval; no production deployment is implied
  by this plan.

Official references: https://vercel.com/docs/frameworks/backend/fastapi
and https://supabase.com/docs/reference/javascript/auth-getuser.
