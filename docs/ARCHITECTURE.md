# Nimmy — system architecture

Reviewed: **2026-12-10**. Status: **IN_PROGRESS**. This document describes the
primary implementation and its current limits. Use the
[feature checklist](FEATURE_CHECKLIST.md) and
[current master-build evidence](evidence/2026-12-10-master-build.md) for acceptance
and verification of the reconstructed source. The
[foundation report](evidence/2026-12-10-foundation.md) is dated historical evidence.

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
    T --> E["Report local success"]
    E --> S["Server receipt and audit only"]
```

The current source contains tools beyond the original reminder/memory MVP,
including productivity/calendar operations and notes. Their existence is not a
claim that every tool is complete, authorized for arbitrary automation or tested
on a physical device. The diagram is the mobile-local execution path. A separate
web/backend path uses the server proposal ledger and transactional executor; a
local success report does not trigger that executor. See [AI_TOOLS.md](AI_TOOLS.md)
and [API.md](API.md) for exact catalogs and contracts. F12–F13 still include
remaining direct-write coverage and cross-store guarantees.

## 2. Current data boundaries

| Component | Current role | Limit |
| --- | --- | --- |
| `HiveNimmyRepository` | Bootstrap selects encrypted, owner-scoped business-data boxes and secure-storage keys | Missing keys/corrupt or conflicting migration block opening; general backup/restore and device recovery remain gates |
| `OwnerLockService` / `OwnerAccess` | Device-credential/available strong-biometric gate and lifecycle relocking | Device-owner verification is not a cloud identity or hardware acceptance result |
| `OfflineFirstNimmyRepository` | Explicit safety gate for former cloud adapter | Synchronization and mutations reject before merge/upload; local recovery reads remain |
| `SupabaseNimmyRepository` | Retained remote adapter source | Not selected by bootstrap; goals/habits explicitly unsupported |
| `AuthService` / owner bootstrap | Account sign-in/token access plus per-owner controller/repository selection | Cloud erasure is unsupported; live account switching and RLS still need evidence |
| `NimmyApiClient` | Optional AI context requests and nonexecuting local-success reports | Context may leave the device; a receipt does not replicate business records or attest Android effects |
| Backend `NimmyStore` / action ledger | Owner-scoped SQLite data, immutable proposals, transactional executor outcomes | Local development namespaces are not owner credentials; direct write routes are not all proposal-gated |
| Supabase migrations | Schema/RLS definitions | Live migration/RLS and full sync behavior remain unverified |

Startup and authentication changes keep the app on a local repository for the
selected owner. Sign-in does not fetch cloud-only records, upload local changes or
mark data synchronized. The disabled adapter has no durable upload queue.

After a successful local tool, `recordLocalToolReceipt` may report a bounded
outcome to `/api/v1/tools/receipts`. The endpoint accepts no business arguments and
never invokes the backend executor. It deduplicates a client assertion and records
receipt/audit state. Receipt delivery failure is reported separately from the
actual local result; there is no durable retry outbox. Backend web/API execution
can still create independent server records, so F26 must define reconciliation
before cloud record sync is enabled.

Owner changes invalidate the old controller/session, close its vault and voice
resources, and build a new owner context. The token provider is bound to that
bootstrap owner rather than following another account with old history. Legacy
unscoped records migrate only to the local profile, not an arbitrary signed-in
account. Migration copies and verifies values before removing plaintext boxes,
rechecks journal markers, and fails closed on conflicts or missing keys. This
source boundary replaces the former device-wide business-data/context path; it
does not prove physical key protection, complete backup/restore or live multi-owner
isolation. Some cosmetic companion settings remain device-scoped.

## 3. Action and audit integrity

The model proposes actions; application tools own mutation and Android calls.
Server runtime policy derives owner, time and the actual capability catalog from
trusted code. Bounded client records remain unverified reference data; client
context cannot redefine authority or inject approval credentials.

The backend ledger stores a server proposal ID, owner, immutable canonical
arguments/hash, expiry and target version. Reviewing the hash issues an approval
token. Execution validates the token and stored binding, then rechecks the target;
`confirmed=true` alone is rejected. New proposals supersede prior unexecuted
reviews for the same owner. Cancellation revokes pending review, not committed
business changes. Exact committed retries return the durable result.

Within the backend SQLite executor, mutation, final audit and outcome commit
atomically; dispatch failure rolls back partial business writes. This is not a
global transaction across Android, Hive, remote providers or every direct CRUD
route. Those other write paths remain explicit F12–F13 work. The web helper now
follows hash/approve/token/execute; its existing device-namespace transport still
needs production authenticated login.

All 15 device-local tools retain review. Mobile review expiry, exact-proposal
checks and owner-session fencing bound spoken/button confirmation. Android
scheduling acceptance, persisted local records and local audit remain separate
outcomes: audit failure preserves actual business success with a warning, and
failed native cancellation must not silently delete the local record. A saved
reminder, accepted scheduling request and observed notification are distinct.
Durable cross-service outbox/acknowledgment and physical effects remain gates.

## 4. Android and voice responsibilities

The existing native bridge/services cover app launching, reminder scheduling,
TTS, overlay state, foreground audio recording and a local wake-word runtime.
Device STT uses `speech_to_text`; optional LiveKit code supplies a separate voice
transport. Both implement the same `VoiceGateway` cancellation result contract.
A remote stop result indicates request delivery, not remote playback acknowledgment.

Permission status is a read-only operation; explicit user requests are the prompt
boundary. Reading a permission screen must not ask for new microphone access.

The experimental `nimmy-experimental-20261210-v3` classifier recognizes Nimmy
and Hey Nimmy. `WakeOnnxPipeline` caches the mel, embedding and classifier ONNX
Runtime sessions. Its fixed frontend consumes 16 kHz mono PCM16 amplitudes in
1,280-sample frames without dividing by 32,768, applies the frozen mel transform,
then scores `[1,16,96]` embedding history to `[1,1]`. Manifest hashes, tensor
contracts, golden fixtures and experimental activation approval are checked before
capture becomes active; the manifest owns the threshold. Startup also waits for
real streaming warmup. Invalid assets fail closed with manual voice/text fallback.
See the [model contract](WAKE_WORD_MODEL.md) and
[native/evaluation evidence](evidence/2026-12-10-wake-model/README.md).

`WakeActivationCoordinator` has one app-wide detection subscriber. It checks an
explicitly started run, consent, foreground state, unlocked owner/session, idle
controller and free audio ownership. Native detections carry a generation,
timestamp and unique event ID; old or duplicate detections cannot activate Voice.
One token navigates to Voice or is consumed by an already-open Voice screen after
its gateway is ready. Command capture waits for native pause plus acknowledged
`audioReleased` before taking the shared microphone lease. Lock/background changes
clear tokens and revoke native generations. Notification Turn off revokes run
intent; restoring consent does not start capture. A previously explicit run may
resume only after foreground/unlocked checks. Automatic wake uses the device
transport and does not connect LiveKit; the phone's speech service may still use
the internet. Wake is neither owner authentication nor always-on background audio.

Foreground recording code exists, but actual transcription and the supported
recording lifecycle remain incomplete or unverified. Reminder reboot
reconciliation and exact-alarm policy also remain open. All applicable
real-device behavior needs evidence.

The hydro bubble represents actual interaction states. Reduced-motion/battery
settings must stop unnecessary animation work, and blink timers must be canceled
on disposal. Physical battery, frame-time and accessibility results are not
inferred from widget tests.

## 5. Backend trust boundary

Protected routes require verified Bearer authentication by default.
`NIMMY_ALLOW_LOCAL_BRAIN=true` explicitly enables development namespaces; a copied
device ID is not a credential. Legacy `local-*` data is not automatically assigned
to a signed-in account. `NIMMY_OWNER_SUBJECTS` supplies an optional exact verified-
subject allowlist; unverified local namespaces cannot satisfy it. Deployment must
configure the intended subjects and credential lifecycle. This addition does not
redesign token issuer/audience checks or revocation.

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

Follow F10–F42 to verify owner/vault lifecycle on devices, extend protected write
coverage, and finish recovery/outbox behavior beyond the SQLite executor. Durable
sync needs revisions and tombstones; Android voice/recording and alarm lifecycle
need physical evidence. Grounded search/ingestion, evaluated model/memory behavior,
a durable automation worker and a signed release remain open. No architecture
diagram or source file substitutes for those gates.
