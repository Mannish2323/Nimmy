# Nimmy — system architecture

Reviewed: **2026-12-10**. Status: **IN_PROGRESS**. This document describes the
primary implementation and its current limits. Use the
[feature checklist](FEATURE_CHECKLIST.md) and [evidence index](evidence/2026-12-10-foundation.md)
for acceptance and verification.

## 1. Primary runtime

`apps/mobile` is the Flutter application with Kotlin Android services. It uses
Provider, `NimmyController`, typed tool models, local Hive repositories and an
Android bridge. `services/ai-brain` is an existing optional FastAPI service with
model adapters, controlled server tools and persistent SQLite data. The app has
a deterministic local parser for its supported commands when the API is absent
or fails. That parser is not a foundation model or general offline knowledge.

The diagram shows the proposed-action flow; ordinary answers do not require a
mutation gate.

```mermaid
flowchart TD
    I["Voice or text"] --> C["Nimmy controller"]
    C --> P["Local parser"]
    C --> B["Authenticated AI API"]
    P --> Q["Typed proposal"]
    B --> Q
    Q --> G["Validation and confirmation"]
    G --> T["Dart tool registry"]
    T --> L["Local Hive records"]
    T --> A["Kotlin actions"]
    T --> R["Local audit"]
    T --> E["Best-effort server tool execution"]
    E --> S
    B --> S["User-scoped SQLite"]
```

The current source contains tools beyond the original reminder/memory MVP,
including productivity/calendar operations and notes. Their existence is not a
claim that every tool is complete, authorized for arbitrary automation or tested
on a physical device. Current approval provenance and action/audit atomicity are
still incomplete (F12–F13).

## 2. Current data boundaries

| Component | Current role | Limit |
| --- | --- | --- |
| `HiveNimmyRepository` | Primary local persistence | Device-scoped, existing boxes are not fully protected by an owner-specific encrypted migration |
| `OfflineFirstNimmyRepository` | Explicit safety gate for former cloud adapter | Synchronization and mutations reject before merge/upload; local recovery reads remain |
| `SupabaseNimmyRepository` | Retained remote adapter source | Not selected by bootstrap; goals/habits explicitly unsupported |
| `AuthService` | Account sign-in/token access | Account identity is not local database ownership; deletion unavailable |
| `NimmyApiClient` | Optional AI requests and best-effort backend tool execution | Can send context and cause server mutations even while repository sync is paused |
| Backend `NimmyStore` | Persistent SQLite records scoped by resolved identity | Local development namespaces are not authenticated owner credentials |
| Supabase migrations | Schema/RLS definitions | Live migration/RLS and full sync behavior remain unverified |

Startup and authentication changes keep the app on its local repository. A
sign-in does not start Supabase record reconciliation or mark data synchronized.
Cloud-only records are not automatically fetched; local changes are not uploaded
by the disabled adapter. There is no durable upload queue to claim will run later.

This gate does not disable `NimmyApiClient.syncToolExecution`. After a successful
local tool, the controller sends its arguments to `/api/v1/tools/execute`, which
executes the backend tool and may persist another server record. The client
catches transport errors and ignores unsuccessful response bodies. Local success
therefore does not prove acknowledged server reconciliation. F13/F26 must define
execution authority, shared entity identities and recoverable acknowledgments.

Existing local records, conversation history and pending proposals can persist
across account switches while the API token callback changes. Preventing prior
owner context from being transmitted under a new account is a release blocker.
The current build is intended for development of a single-owner product, not
verified multi-owner isolation.

## 3. Action and audit integrity

The model proposes actions; application tools own mutation and Android calls.
The current UI confirmation flow is useful but the server still needs immutable,
owner-bound, expiring, one-use proposal records. A boolean confirmation from a
client is not sufficient approval provenance.

Local/remote state writes and audit/receipt writes are not proven atomic across
all tools. The roadmap therefore requires transactional records for one store
and durable outbox/acknowledgment behavior across service boundaries. A saved
reminder, an OS scheduling acceptance and an observed notification are separate
outcomes; the UI must not collapse them into one unqualified success.

## 4. Android and voice responsibilities

The existing native bridge/services cover app launching, reminder scheduling,
TTS, overlay state, foreground audio recording and wake-word runtime scaffolding.
Device STT uses `speech_to_text`; optional LiveKit code supplies a separate voice
transport. Both implement the same `VoiceGateway` cancellation result contract.
A remote stop result indicates request delivery, not remote playback acknowledgment.

Permission status is a read-only operation; explicit user requests are the prompt
boundary. Reading a permission screen must not ask for new microphone access.

The custom `wakeword/nimmy.onnx` classifier is absent. The current onboarding
therefore points to tap-to-talk and reports wake activation unavailable. Foreground
recording code exists, but the background daemon, actual transcription and full
recording lifecycle are incomplete. Reminder reboot reconciliation and exact-alarm
policy also remain open. All applicable real-device behavior needs evidence.

The hydro bubble represents actual interaction states. Reduced-motion/battery
settings must stop unnecessary animation work, and blink timers must be canceled
on disposal. Physical battery, frame-time and accessibility results are not
inferred from widget tests.

## 5. Backend trust boundary

Protected routes require verified Bearer authentication by default.
`NIMMY_ALLOW_LOCAL_BRAIN=true` explicitly enables development namespaces; a copied
device ID is not a credential. Legacy `local-*` data is not automatically assigned
to a signed-in account. A personal deployment still needs an owner allowlist and
credential lifecycle policy.

The developer listener defaults to loopback. MCP private destinations require
server and request opt-in, while sensitive destination classes remain blocked.
The URL/DNS validation still precedes a separate HTTP connection lookup, so full
connection-time egress enforcement is pending. Provider failures log bounded
metadata and Gemini keys use a request header.

## 6. Configuration and retained modules

Mobile build configuration includes `SUPABASE_URL`, `SUPABASE_ANON_KEY`,
`NIMMY_AI_BASE_URL`, `NIMMY_TIMEZONE` and `NIMMY_VOICE_TRANSPORT`. Provider/service-role
secrets belong on the backend. Missing optional cloud configuration leaves local
app paths available; it does not provide general offline AI capability.

The existing Next.js control center and LiveKit voice agent are retained. Go,
Rust and C++ experiments are not needed for this Android development slice.
Live search, multimodal ingestion, a durable automation worker and MCP invocation
are tracked as missing/partial capabilities; routing, discovery and transcript
extraction alone do not implement those complete workflows.

## 7. Required next architecture work

Follow F10–F42: owner/data isolation; bound action approvals and atomic receipts;
durable sync with revisions and tombstones; supported Android voice/recording and
alarm lifecycle; grounded search/ingestion; evaluated model/memory behavior; actual
automation execution; and a signed release with physical-device observations.
No architecture diagram or source file substitutes for those gates.
