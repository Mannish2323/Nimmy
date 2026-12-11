# Nimmy API contracts

Current recovered primary FastAPI/Flutter contract, reviewed 10 December 2026.
This documents the implemented surface, not completed product phases or live
integration acceptance. [AI_TOOLS.md](AI_TOOLS.md) defines the action catalog and
backend/device boundaries. The running server publishes `/openapi.json`, `/docs`
and `/redoc`.

Source authorities: [schemas](../services/ai-brain/app/schemas.py),
[router mounting](../services/ai-brain/app/main.py),
[tools routes](../services/ai-brain/app/routers/tools.py),
[action validation](../services/ai-brain/app/services/action_contracts.py), and
[mobile transport](../apps/mobile/lib/core/network/api_client.dart). Older direct
routes do not all share the strict action schema or uniform error envelope.

## Setup and authentication

### Stateless Vercel chat alternative

`services/nimmy-cloud-gateway` is a separate `chat_only` deployment. Its
`NIMMY_OWNER_SUBJECTS` and `GEMINI_MODEL` are **required**; it does not expose the
full AI Brain's tools, memory, corrections, planning or streaming routes. It
validates the owner's Supabase bearer session and returns conversation text with
empty tool lists. No workspace context or local-action history is sent by the
chat-only client. Requests allow 12 messages of up to 4,000 Unicode code points
and return at most 4,000 code points. The current mobile conversation uses up to
11 alternating turns, ending with the user.

`GET /health` is liveness. `GET /ready` checks configuration syntax only and
explicitly returns `live_dependencies_verified: false`. Only an authenticated
real provider request verifies live integration. See the
[deployment and build contract](../services/nimmy-cloud-gateway/README.md).
The full AI Brain settings and route catalog below remain separate.

### Full AI Brain

From `services/ai-brain`:

```bash
python -m venv .venv
.venv/bin/python -m pip install -r requirements.txt pytest
.venv/bin/python -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

This binds to loopback. A phone needs a deliberately configured reachable,
authenticated endpoint; its `localhost` is not the development computer.
Flutter's `NIMMY_AI_BASE_URL` is the actual origin and port without `/api/v1`.
An empty value disables that optional backend client. Uvicorn CLI arguments
control its actual binding. See [README](../README.md) and
[environment template](../.env.example). Keep provider/model secrets server-side,
not in Flutter build defines or browser public environment variables.

Environment values take precedence over repository-root `.env` values.

| Setting | Current meaning |
| --- | --- |
| `NIMMY_ALLOW_LOCAL_BRAIN=false` | Verified auth required by default. `true` enables an explicitly unverified development namespace. |
| `SUPABASE_URL`, `SUPABASE_ANON_KEY` | When both exist, shared auth validates the Bearer token with Supabase Auth. |
| `JWT_SECRET` | Shared auth's HS256 verification fallback when the Supabase pair is absent. No login/token-issuing endpoint is provided here. |
| `NIMMY_OWNER_SUBJECTS` | Optional comma-separated exact verified subject IDs. Empty retains normal authenticated subjects; nonempty rejects other subjects and unverified local identities. |
| `NIMMY_PROPOSAL_TTL_SECONDS=900` | Server review lifetime, clamped to 30–3600 seconds. |
| `NIMMY_DB_PATH` | SQLite location, including proposals, outcomes, receipts and business records. |
| `NIMMY_API_RATE_LIMIT_PER_MIN=120`, `NIMMY_API_RATE_LIMIT_BURST=40` | Default request throttling. 429 responses include `Retry-After`; this is not an unspoofable per-owner quota. |
| `NIMMY_CORS_ORIGINS` | Explicit browser origins, defaulting to local development. CORS does not replace authorization. |
| `NIMMY_LLM_PROVIDER` | `auto`, `ollama`, `openai_compat`, `gemini`, `local_nlu`. |
| `NIMMY_MCP_ALLOW_PRIVATE_NETWORKS=false` | Server policy for private-LAN discovery; callers cannot override it. |

Protected routes accept `Authorization: Bearer <access-token>`. Shared auth
verifies any supplied authorization header even in development mode; invalid
credentials do not downgrade to a local identity. Compatibility JSON `user_id`
fields do not choose the owner.

Only with `NIMMY_ALLOW_LOCAL_BRAIN=true` and no authorization header does
`X-Nimmy-Device-Id` choose a local namespace. It must contain 4–64 letters, digits,
`_` or `-`; the namespace is `local-<device-id>`. Without it, the namespace is
`local-default`. This copyable header is not authentication. A nonempty owner
allowlist rejects it. Do not expose development local mode as production auth.

`/`, `/health`, API documentation and `/api/v1/voice/status` are public metadata.
`/telemetry` and business routes require auth. Voice token issuance has a separate
Supabase/local policy; it does not use the shared JWT-secret fallback.

## Conversation: `POST /api/v1/chat`

| Request field | Type / default | Meaning |
| --- | --- | --- |
| `messages` | Required array | Entries have `role:string`, `content:string`, optional `timestamp:string`. Empty array returns 400. |
| `session_id` | Optional string, `"default-session"` | Correlation, not identity. |
| `timezone` | Optional string, `"Asia/Kolkata"` | Validated display preference; invalid values normalize to UTC in runtime context. |
| `source` | Optional string, `"text"` | Provenance label. |
| `context` | Optional object | Bounded reference data, not authority. |
| `stream` | Boolean, `false` | Retained in schema; current route returns one JSON response, not SSE. |
| `user_id` | Optional string | Ignored for owner resolution. |

Response fields are `reply`, `role`, `intent`, `tool_calls`, `tool_proposals`,
`knowledge_route`, `retrieved_memories`, `requires_confirmation`, `clarification`,
`metadata`, `session_id`, `timestamp`. Lists and metadata default empty; optional
fields can be null. `tool_calls` entries contain `name` and `arguments`, and are
planning/read-call compatibility data, not mutation receipts.

A `ToolProposal` has:

```text
request_id: string
tool_name: string
intent: string
arguments: object
risk_level: read_only | persistent | external | destructive | financial
requires_confirmation: boolean
summary: string
clarification_needed: string | null
arguments_hash: string | null
expires_at: string | null
execution_supported: boolean
```

Stored mutations include the canonical hash and expiry. An unavailable MCP
preview supplies no executable ledger entry. The `execution_supported` flag
alone does not select a capable executor: `launch_app` remains device-only even
when its proposal uses the default flag.

The server derives owner, time, catalog and recent ledger outcomes. Client
context passes selected scalar fields from `memories`/`retrieved_memories`,
`tasks`, `reminders`, `events`, with at most 25 entries per collection and 2,000
characters per string. They are labeled `unverified_client_reference`. Claimed
owner, tools, permissions or approval cannot replace runtime authority. Context
filtering is not a promise that private context never reaches a configured
model; see [privacy](PRIVACY.md).

## Backend mutation protocol

Requests use `tool_name` and `arguments`, not internal Dart `{tool,input}` keys.
Proposal, approval, execute, cancel and receipt request models reject extra
fields. [AI_TOOLS.md](AI_TOOLS.md) lists strict per-action argument schemas.

| Route | Request | Response / effect |
| --- | --- | --- |
| `POST /api/v1/tools/proposals` | `tool_name:string` (1–80), `arguments:object={}`, `source:string="manual"` (1–32) | Stored `ToolProposal`; generated `prop-` ID, canonical arguments/hash and expiry. No business mutation. |
| `POST /api/v1/tools/proposals/{id}/approve` | `arguments_hash:string`, 64 lowercase hex characters | `{request_id, approval_token, expires_at}`. Records host review; stores only the token hash. |
| `POST /api/v1/tools/execute` | Execute schema below | Bound server mutation or direct read-only dispatch. |
| `GET /api/v1/tools/proposals/{id}` | Owner-scoped path ID | `request_id`, tool, arguments/hash, summary, state, creation/expiry/consumption times and result. No approval secret. |
| `POST /api/v1/tools/cancel` | `request_id` (1–128), `tool_name` (1–80), `source="text"` (max 32), optional `reason` (max 500) | `{status:"cancelled",audit_id,request_id}`. Revokes pending/approved work only. |

Execute request fields:

- Required `request_id:string` (1–128), `tool_name:string` (1–80).
- `arguments:object={}`, `confirmed:boolean=false`, `source:string="text"`.
- Optional `original_text:string`, `approval_token:string` (max 256).

For mutation, send the returned ID, tool and canonical arguments with
`confirmed:true` and the token returned after explicit review. The stored source
controls execution audit. Original text, a pasted result or a transcript saying
“yes” supplies no authorization. Old clients sending just the boolean must
obtain a fresh proposal and complete the handshake.

`ToolExecuteResponse` requires `success`, `message`, `tool_name`, `request_id`;
it includes `was_duplicate=false` and optional/null `record_id`, `audit_id`,
`warning`, `data`. Check `success` and warnings, not only HTTP 200. Unconfirmed
mutations retain legacy 200/`success:false` behavior.

Read-only `/execute` supports `search_memory`, `search_tasks`, `list_agenda`,
`what_happened`, `plan_day`, `daily_briefing` without a stored proposal/token.
Its result is in `data`. Only four of these are declared to models; internal
agenda/briefing capability does not expand the model catalog automatically.

### Binding, recovery and errors

Only one pending/approved server review is active per owner, including across
clients. A replacement cancels previous reviews and nonces. Canonical arguments
are hashed; the stored row separately binds owner, tool, expiry and target version.
Use returned arguments instead of recreating defaults or resolving titles again.

Approved execution is consumed once. Exact retries with the original token return
the durable result and `was_duplicate:true` without repeating mutation/audit.
Failed dispatch is also final. After uncertain transport, inspect status before
preparing another action. The web helper's memory-only nonce cache survives an
uncertain retry but not necessarily a reload; status still exposes committed
outcomes.

States are `pending`, `approved`, `canceled`, `executed`, `failed`, `local_reported`.
`result` is null while pending, a cached execute response for server completion,
`{audit_id}` for cancellation, or
`{receipt_id,verification:"client_reported_only"}` for local reports. Expiry is
checked from `expires_at`. Cancellation does not undo committed work.

| HTTP status | Typical condition |
| --- | --- |
| 400 | Unsupported action or invalid non-schema input. |
| 401 / 403 | Missing/invalid auth, disallowed owner, missing/wrong approval nonce. |
| 404 | No proposal for this owner, or missing/unbound backend target. |
| 409 | Changed arguments/hash/target, ambiguous target, consumed state, conflicting receipt, device executor required. |
| 410 | Expiry when the request reaches that check. |
| 422 | Request/body/action schema error. |
| 429 | Throttling; honor `Retry-After`. |

Check codes rather than assuming one status for every replay: a revoked nonce
can produce 403 before state checking. Action conflicts use `detail:{code,message}`;
argument-schema errors use `detail:{code:"invalid_arguments",errors:[...]}`.
FastAPI body validation and older routes can return other detail shapes. A 5xx
or connection failure does not establish that nothing committed.

## Nonexecuting local receipts

`POST /api/v1/tools/receipts` records a client assertion; it never calls the
business executor or synchronizes entities. Example with illustrative IDs:

```json
{
  "request_id": "the-original-local-or-server-proposal-id",
  "tool_name": "create_task",
  "source": "text",
  "outcome": "local_success",
  "local_record_id": "the-device-record-id",
  "was_duplicate": false
}
```

Required: `request_id` (1–128), `tool_name` (1–80), and `outcome`, whose only value
is `local_success`. Optional: `source="text"` (1–32), `local_record_id` (max 128),
`was_duplicate=false`, `warning` (max 2,000). Business arguments and caller-owner
fields are rejected. Only the 15 mobile tool names are accepted.

Response is `{recorded:boolean,receipt_id:string,was_duplicate:boolean}`. Owner
plus request ID is the dedupe key; identical normalized reports return the prior
receipt, while changed reports return 409. A `prop-` ID must reference this
owner's actual server proposal. Matching pending/approved proposals become
`local_reported` and revoke their approval token. Late reporting after expiry
is allowed because it describes an earlier local outcome. Canceled/server-final
proposals cannot be reclassified. Other local request IDs need no server proposal.

A receipt is not independent proof of execution, reviewed local arguments or OS
delivery. It does not map IDs or make the local entity appear in the other store.
The mobile caller preserves local success and adds a warning if acknowledgment
fails; it does not repeat or roll back the action. There is no durable receipt
outbox. Failed local actions are not reported by this success-only schema.
Receipt audit uses `client_reported`, not `executed`.

Other tool reads:

- `GET /api/v1/tools/audit?limit=50`: owner audit records; limit 1–200. Includes
  request/action/tool/source/status, metadata, error and creation/execution times.
- `GET /api/v1/tools/agenda`: `{reminders,calendar_events,notes}`, up to 100 backend
  records per collection.

## Other route families

These use shared authentication unless stated otherwise. They have separate
schemas/write paths and **are not all protected by the proposal/nonce gate or
its transaction**.

| Surface | Current routes and semantics |
| --- | --- |
| Memory | `GET /api/v1/memory`: optional query/category, limit 20 (1–100). `POST`: `MemoryCreate` content, category default preference, source/provenance fields, optional confidence, confirmation, tags and request ID. `PATCH /{id}`: content/category/tags/confirmation/status. `DELETE /{id}`: owner's record. These are direct writes. |
| Tasks | `GET /api/v1/tasks`: optional status, limit 100 (1–200). `POST`: title, description, priority, due date, project ID, tags, recurrence, request ID. `PATCH /{id}`: title/description/priority/status/due date/tags. `DELETE /{id}`. `POST /parse` with `{text}` returns suggestions without saving a task. |
| Summarize | `POST /api/v1/summarize` with text, max_length=250, style="bullet_points" returns summary/key_points/word_count/processed_at. Text processing is not audio transcription. |
| Feedback/corrections | Under `/api/v1/intelligence`: `POST /feedback`, `POST /correct`, `GET /corrections/patterns`, `POST /corrections/confirm/{id}`. Feedback takes session/message IDs, is_positive and optional correction/error text. Correction takes original_data/corrected_data, optional context/session. Logging does not itself edit a saved task/reminder or retrain a model. |
| Timeline/traces/routing | `POST /api/v1/intelligence/what-happened` takes target_date and returns date/summary/events/total_events. `POST /route?query=...` classifies intent without retrieving the web. `GET /traces` takes q/limit (clamped 1–200); `GET /traces/stats` returns owner telemetry. |
| Recording candidates | `POST /api/v1/intelligence/recording/extract-candidates` takes transcript, optional session/title, retention_status="temporary"; persists transcript-derived recording data and returns ID/expiry/summary/candidates/time. No audio upload or automatic task execution. `POST /recordings/cleanup` purges expired backend rows, not autonomous file/account erasure. |
| Advisory skills | `POST /api/v1/skills/plan-day`: date/tasks/reminders/events. `/daily-briefing`: pending_tasks/upcoming_reminders/memories_count. `/smart-suggest`: context/recent_commands. `/mood-check`: text/session. Results are advice/heuristic labels, not approved actions or clinical conclusions. |
| Tutor | `POST /api/v1/skills/language-tutor`: target_language/topic_or_phrase, user_proficiency="beginner". Returns lesson fields and server-owned provider/is_fallback/warning. Fixed examples are qualified; unsupported custom translation is unavailable. |

Full schemas are in OpenAPI/source. Do not copy richer direct fields into narrower
shared actions: direct task PATCH accepts `status`, but `edit_task` does not;
the shared memory action has no `tags` field.

### Automation and MCP

`GET`/`POST /api/v1/automations` list/create owner rules. Creation takes name,
optional description, trigger_type (`interval`, `once`, `daily_time`),
trigger_config, action_type (`daily_briefing`, `propose_tool`, `skill`),
action_config. `POST /{id}/pause`, `POST /{id}/resume`, `DELETE /{id}` and
`GET /{id}/runs` manage them through direct configuration writes.

`POST /run-due` optionally accepts `now_iso`. It returns executed_count,
processed_count, `business_actions_executed:0`, runs. The legacy executed_count
means processed rules, not business mutations. A pending review defers later
mutation-producing rules without advancing them. There is no background worker.

`POST /skills/preview` takes `{toml,variables:{}}`; it executes read steps and
prepares at most one mutation, with deferred_steps and continuation metadata.
No crash-resumable automatic continuation follows approval.

`POST /mcp/discover` takes url, optional token, allow_private=false and makes an
outbound discovery request returning tools/count. Private access requires both
caller opt-in and server policy. Loopback, link-local and metadata addresses
remain blocked. Validation/connection DNS rebinding remains a documented residual.
`POST /mcp/propose` takes server_name/tool_name/arguments and returns an unavailable
preview with `execution_supported:false`. No MCP invocation endpoint exists.

### Voice

Public `GET /api/v1/voice/status` returns configured, agent_name,
local_identity_allowed, token_ttl_seconds. This checks configuration, not live
connection, microphone permission or agent presence.

`POST /api/v1/voice/token` returns url/token/room/identity/agent_name/expires_at for
a short-lived room-scoped LiveKit credential. It needs LIVEKIT_URL,
LIVEKIT_API_KEY, LIVEKIT_API_SECRET and normally a verified Supabase Bearer token.
Its separate `NIMMY_VOICE_ALLOW_LOCAL=false` development option cannot bypass an
owner allowlist; the shared JWT-secret fallback does not apply. Default TTL is
600 seconds and the separate rate limit is 30 per identity per hour.

Keep these tokens and secrets out of logs. Actual audio transport runs through
LiveKit/native integrations outside these JSON routes. Issuance proves no wake,
spoken approval, playback stop or background recording outcome. See
[voice documentation](VOICE.md) and the [integrated report](evidence/2026-12-10-master-build.md).

## Model and verification limits

Adapters support configured Ollama, OpenAI-compatible and Gemini endpoints with
a limited deterministic fallback. Settings include OLLAMA_HOST/OLLAMA_MODEL,
OPENAI_COMPAT_HOST/OPENAI_COMPAT_MODEL/OPENAI_COMPAT_API_KEY, and
GEMINI_API_KEY/GEMINI_MODEL. Select a supported model explicitly; the legacy
default is removed. Full AI Brain supports authenticated
`POST /api/v1/chat/stream` (NDJSON general-answer deltas or a controlled final
response). Use explicit mobile `full_stream` mode only with the separate
persistent Full AI Brain service. The Vercel `chat_only` builder stays buffered.
Local actions are reviewed locally first; streaming omits local records and
local-action history. See [cloud gateway review](CLOUD_GATEWAY_REVIEW.md).
Tutor remains a separate tool-free generation/fixed-template path. Live
provider and tool contracts require staging acceptance.

No model web-search, general file/image analysis, autonomous messaging, or full
audio-transcription worker contract is provided. Paused repository sync does not
stop a configured AI request from transmitting context. Backend, device and
Supabase records need separate reconciliation/RLS evidence.

Fresh recovery checks: **157 backend tests passed** with outbound HTTP blocked
and provider/auth responses mocked; **13 web Node tests passed**. Earlier
pre-reset counts do not validate this reconstruction. The rebuilt notification
tests have their own status in the evidence page; no physical-device acceptance
is implied. Commands, raw outputs and limitations:

- [Action/runtime recovery evidence](evidence/2026-12-10-action-runtime.md).
- [Backend hardening evidence](evidence/2026-12-10-backend-hardening.md).
- [Notification outcome recovery status](evidence/2026-12-10-notification-outcomes.md).
- [Integrated build and remaining gates](evidence/2026-12-10-master-build.md).
