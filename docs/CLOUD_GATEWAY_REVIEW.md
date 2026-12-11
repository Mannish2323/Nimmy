# Cloud gateway migration — review candidate (IN_PROGRESS)

Base: `d986569a544cab6410c9b8a2bdf63d05acd01fae`. No remote writes, live provider calls, service activation or deployment performed. The existing local-only APK is unchanged. Review the exact patch and run repository-wide checks on a clean checkout before merging.

## Architecture and behavior

Android owner unlock and Supabase sign-in are separate. The APK sends a current owner-bound Supabase access token to the HTTPS FastAPI gateway; provider credentials stay on the server. The gateway uses the existing auth guard (`/auth/v1/user` when Supabase is configured). The stream route requires a nonempty server owner-subject allowlist and rejects unverified device namespaces on `/api/v1/chat/stream`. Server rate limiting applies per verified subject to this route, plus a four-stream process-wide concurrency cap. Keep a single worker for SQLite and in-memory quotas. Put ingress request size/rate limits and provider budget limits in place before any public exposure.

`POST /api/v1/chat/stream` accepts the existing `ChatRequest`. The general-answer path recognizes explicit `Ask AI: ...` / `AI se pucho: ...` or conservative conceptual questions (e.g. `Explain gravity`, `What is photosynthesis?`, `Python kya hai?`). It streams **only the redacted current question** to the configured provider, without tools, workspace context, identity or previous messages. It has no live search or backend conversation history. Other requests use existing `/chat` orchestration and return a single `final` event with the typed response, including action proposals and clarification. Existing approvals remain mandatory; cancellation cannot undo an already committed action. Unrecognized question forms still use the existing buffered chat path. The stream transport is available only with the explicit mobile `full_stream`
mode and a separate persistent Full AI Brain origin. The standard cloud APK
builder remains `chat_only` and never calls the stream route. The streaming
mobile path sends general-chat history, not local records/action transcripts.

NDJSON UTF-8 events: `{"type":"delta","text":"..."}`, `{"type":"done","provider":"gemini","model":"..."}`, `{"type":"error","code":"...","partial":false}`, or `{"type":"final","response":{...}}` for controlled chat. No fake answer on failure. On pre-first-delta retryable errors only, opt-in `auto` tries next configured provider (Ollama -> OpenAI-compatible -> Gemini). No fallback after partial output, auth/configuration failure, or provider safety stop; cancel closes the upstream stream. Provider server-side billing may still accrue for already-generated output; cancellation does not guarantee provider-side refund or termination. Device TTS uses completed text only, not token-by-token audio. The existing buffered controlled tool engine retains its own fallback behavior; this review does not claim its entire tool lifecycle is migrated or verified.

## Server configuration (operator environment, never client)

Use exactly one provider initially. Required common values:

```dotenv
HOST=127.0.0.1
PORT=8000
DEBUG=false
NIMMY_ALLOW_LOCAL_BRAIN=false
NIMMY_OWNER_SUBJECTS=<verified-supabase-user-uuid>
SUPABASE_URL=https://<project-ref>.supabase.co
SUPABASE_ANON_KEY=<public-publishable-or-anon-key>
NIMMY_DB_PATH=/var/lib/nimmy/nimmy_brain.db
NIMMY_STREAM_FALLBACK=false
```

Gemini: `NIMMY_LLM_PROVIDER=gemini`, `GEMINI_MODEL=gemini-3.5-flash-lite`, `GEMINI_API_KEY` from server secret store. `gemini-2.5-flash` is retired; no silent model default. Confirm the explicitly chosen model is available to your project and review pricing before enabling billing or calling it. The Gemini legacy buffered chat uses native tool calls; retaining exact model parts preserves thought signatures on read-only tool continuation; function-call ID is echoed when supplied. Live Gemini tool-call acceptance is still a release gate.

Ollama: `NIMMY_LLM_PROVIDER=ollama`, `OLLAMA_HOST=http://127.0.0.1:11434`, `OLLAMA_MODEL=qwen3:8b`. The operator must verify installed model/tag and available CPU/GPU/RAM; pin model digest for deployment. The server must reach the Ollama host (phone localhost is not the server). No Ollama service exposed publicly.

OpenAI-compatible: `NIMMY_LLM_PROVIDER=openai_compat`, `OPENAI_COMPAT_HOST=https://<approved-host>[/v1]`, `OPENAI_COMPAT_MODEL=<verified-model-id>`, optional `OPENAI_COMPAT_API_KEY` server secret. Streaming uses `/v1/chat/completions`, `stream=true`, `max_tokens` by default; set `OPENAI_COMPAT_TOKEN_FIELD=max_completion_tokens` if that endpoint requires it. The same token-field setting is used by the buffered tool adapter; `max_completion_tokens` also omits the optional temperature field there. Select a model verified to support chat plus function calling for the controlled path; not all endpoints are compatible. API key over cleartext non-loopback is denied by the streaming adapter. Do not set untrusted endpoints or expose server keys to clients.

Official sources: https://ai.google.dev/gemini-api/docs/deprecations ; https://ai.google.dev/api/generate-content ; https://docs.ollama.com/api/chat ; https://docs.ollama.com/api/streaming ; https://developers.openai.com/api/reference/ ; https://supabase.com/docs/guides/auth/jwts . Documentation supports protocol design, not live-account availability.

## Repeatable deployment procedure (not executed)

Use a persistent Linux VM or container host with Python 3.12 and HTTPS reverse proxy. Serverless ephemeral disk/short request lifetimes are unsuitable for the current SQLite-based app without redesign. Deploy only after approval. Pin the checkout and Python patch release; record resolved transitive dependencies and OS/container image digest in staging before production promotion (direct dependencies already pinned in `requirements.txt`; full transitive lock not produced here).

```bash
# Clean checkout, reviewed patch applied locally; no push.
git rev-parse HEAD
git apply --check /path/to/nimmy-cloud-gateway.patch
git apply /path/to/nimmy-cloud-gateway.patch
cd services/ai-brain
python3.12 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt pytest
.venv/bin/python -m pytest -q
.venv/bin/python -m pip freeze > resolved-dependencies.txt
# After approval only: run as dedicated non-root user, with operator secrets
# injected via a permission-restricted service environment and writable DB dir.
.venv/bin/python -m uvicorn app.main:app --host 127.0.0.1 --port 8000 --workers 1
```

An example systemd unit is provided at `deploy/nimmy-ai-brain.service`. Create the dedicated account, use `/opt/nimmy` as the checked-out source path, and install a mode-0600 `/etc/nimmy/ai-brain.env` (no credentials in source control). The existing development Compose stack is not used by this deployment. It does not have an AI Brain Dockerfile at the pinned base.

Example Nginx location inside an existing TLS server block (certificates and DNS provisioned separately after approval):

```nginx
client_max_body_size 256k;
location / {
    proxy_pass http://127.0.0.1:8000;
    proxy_http_version 1.1;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-Proto https;
    proxy_buffering off;
    proxy_request_buffering off;
    proxy_read_timeout 100s;
    add_header Cache-Control no-store always;
}
```

Disable access logging of authorization headers or payloads, set ingress abuse limits, and restrict authenticated subjects. Persistent volume/backup and owner policy are required. `/health` only proves service process health, not live provider or auth success. Staging smoke tests: `/health`, unauthenticated stream -> 401, invalid/expired JWT -> 401, wrong owner -> 403, valid owner -> delta/done with selected provider, retryable first-chunk failure -> approved fallback, interrupted stream -> no `done`, controlled reminder -> confirmation before any local mutation. Run live provider tests only after budget/service approval; never paste tokens into command history or logs.

## APK build and signing

Use the exact SDK/JDK/Android components pinned in `.github/workflows/android-primary.yml`. Supply **only public** `NIMMY_AI_BASE_URL` (HTTPS origin), `SUPABASE_URL`, and `SUPABASE_ANON_KEY` to the build environment. The helper `python3 scripts/build_cloud_apk.py` fixes Vercel `chat_only` mode, performs lockfile resolution, analyzer, wake runtime verification, Flutter tests, and debug APK build; prints SHA-256. A separate Full AI Brain staging build requires an explicitly reviewed public configuration with `NIMMY_AI_GATEWAY_MODE=full_stream`; do not use the Vercel origin for that mode. The helper rejects non-HTTPS URLs and server-only Supabase keys. The standard unconfigured workflow remains unchanged; no release signing key is created or exported. Preserve owner-controlled stable signing before distributing an upgrade: debug certificate changes can require uninstall and lose data. Build is a review candidate and not bit-reproducible yet (SDK/downloads, signing, timestamps, dependency lock and toolchain environment must be verified). Inspect APK and do physical-phone acceptance before publication.

## Acceptance and limitations

- Isolated Python provider tests executed with mocked HTTP transports only. See accompanying raw output. Full backend and Flutter route/controller tests need full repository + dependencies; neither Android SDK/Flutter nor repository clone network was available here.
- Validate real Supabase login, token refresh/expiry, lock/logout cancellation, provider model/tool lifecycle, device TTS, actual streaming and fallback, and local action/approval regressions. No change to Supabase DB/RLS or repository sync. No service secret in patch.
- The original `/chat` endpoint remains for old clients and controlled operations; buffered model adapters and other AI surfaces require full regression/live acceptance. This does not implement web search or an always-listening background assistant.
