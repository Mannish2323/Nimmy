# Nimmy controlled tools

Current recovered implementation contract, reviewed 10 December 2026. This page
covers the primary Flutter application and FastAPI service. Code and automated
contract evidence are distinct from physical Android or live-provider acceptance.
The [product registry](../NIMMY_AI_API_TOOL_REGISTRY.md) contains broader product
requirements; it is not a list of currently executable integrations.

Use [API.md](API.md) for wire fields and authentication,
[action/runtime evidence](evidence/2026-12-10-action-runtime.md) for fresh backend
validation, [notification evidence](evidence/2026-12-10-notification-outcomes.md)
for the recovery status of device-adapter tests, and the
[integrated build report](evidence/2026-12-10-master-build.md) for release gates.

## Capability boundaries

There are **15 mobile actions** in the local registry and AI mapper. All require
confirmation in the AI action workflow. The model catalog exposes those 15
proposals and **four reads**, giving 19 declarations. A declaration does not
execute a mutation: the host reviews the proposal and chooses an executor.

The backend executes record mutations in its own SQLite store. It cannot launch
an Android application or schedule a device notification. Explicit backend
proposal preparation also accepts `edit_memory` and `delete_memory`; these are
not in the mobile/model catalog. A local-success receipt records what a client
reports, without executing the action again or copying its business record.

Source authorities:

- [Action schemas](../services/ai-brain/app/services/action_contracts.py): `MOBILE_ACTION_MODELS`, `BACKEND_ACTION_MODELS`, `canonical_arguments`.
- [Backend executor](../services/ai-brain/app/services/tool_engine.py): `ToolEngine`, record selection, version checks and dispatch.
- [Proposal ledger](../services/ai-brain/app/services/action_ledger.py): owner binding, approval, cancellation, cached outcomes and client receipts.
- [Mobile controller](../apps/mobile/lib/core/state/nimmy_controller.dart): `_mapAiProposal`, `confirmPending`, cancellation and session checks.
- [Local registry](../apps/mobile/lib/services/tools/tool_registry.dart) and [typed inputs](../apps/mobile/lib/models/tool_action.dart): local validation and execution.

## The 15-action catalog

These are HTTP/model argument keys, not the internal Dart proposal serialization.
Defaults below are **server canonical defaults**. The mobile mapper uses its
configured timezone when it receives an omitted timezone directly.

| Action | Required arguments | Optional arguments / defaults | Actual effect |
| --- | --- | --- | --- |
| `create_reminder` | `title`, `scheduled_at` | `timezone="UTC"`, `recurrence`, `notes` | Local reminder plus separate Android scheduling attempt; backend saves a backend reminder only. |
| `reschedule_reminder` | `id`, `scheduled_at` | `reason` | Existing reminder; local execution cancels the old alarm before attempting the new time. |
| `delete_reminder` | `id` | — | Existing reminder; native cancellation must be acknowledged before local deletion. |
| `save_memory` | `content` | `category="knowledge"`, `importance="normal"`, `source_reference` | Reviewed memory in the selected store; representation differences are below. |
| `create_task` | `title` | `priority="medium"`, `due_date`, `timezone="UTC"`, `project_id`, `description`, `recurrence`, `tags=[]` | Task record. Recurrence metadata does not run recurring work. |
| `edit_task` | Task selector; at least one changed field | `title`, `priority`, `due_date`, `description`, `project_id`, `tags` | Existing task. The shared action has no `status` field. |
| `complete_task` | Task selector | `completed_at` | Marks an existing task complete. |
| `delete_task` | Task selector | — | Deletes an existing task. |
| `reschedule_task` | Task selector, `new_due_date` | `reason` | Changes the existing task's due time. |
| `create_calendar_event` | `title`, `start_time` | `end_time`, `is_all_day=false`, `event_type="personal"`, `description`, `location`, `color_hex`, `task_id` | Nimmy calendar record; no implied Google Calendar or Android Calendar provider write. |
| `edit_calendar_event` | `id`; at least one changed field | `title`, `start_time`, `end_time`, `is_all_day`, `event_type`, `description`, `location`, `color_hex` | Existing Nimmy calendar record. |
| `delete_calendar_event` | `id` | — | Deletes an existing Nimmy calendar record. |
| `reschedule_calendar_event` | `id`, `start_time` | `end_time`, `reason` | Moves an existing Nimmy calendar record. |
| `create_note` | `content` | `title=""` | Mobile stores a note-category memory, prefixing a nonempty title to content; backend stores a separate note record. |
| `launch_app` | `app_name`, `package_name` | — | Native Android launch of the specified installed package. Backend approval/execution reject with `device_executor_required`. |

A **task selector** is `task_id` or a nonempty `title_query`. Unique exact title
matches take precedence over unique substring matches; ambiguity requires
selection. Completion title lookup excludes completed tasks. Backend preparation
also accepts legacy `id` and normalizes resolved selectors to `task_id`. Send the
returned canonical arguments when executing the server proposal. The mobile
mapper accepts `task_id`/`title_query`, not that legacy alias, and validates
existing edited targets against the current owner's local records.

Device and backend IDs are not interchangeable. A proposal can carry a local
target for device review; server approval requires its own existing, bound
target. Receipts do not translate identifiers, reconcile stores or establish
project/task linkage across them.

### Validation and memory representation

Server action arguments reject extra fields and invalid types. Canonicalization
adds defaults, excludes nulls, normalizes timestamps to UTC and hashes sorted
compact JSON with SHA-256. Timestamps must include an explicit UTC offset;
timezones are IANA names. Reminder execution must still be in the future. The
local/offline Dart validator is a separate path; server checks must not be
assumed to run for every offline action.

Server limits include 32 KiB of input argument JSON, titles up to 500 characters,
content up to 20,000, nonempty identifiers up to 128, and up to 50 task tags of
160 characters each. Priorities are `low`, `medium`, `high`, `urgent`. Calendar
types are `meeting`, `reminder`, `deadline`, `personal`. Package names must match
the dotted Android package pattern; colors are `#` plus six or eight hex digits.
Task/calendar edits require a non-null change. Null-clearing patch semantics are
not implemented by these actions.

`save_memory` accepts backend categories `profile`, `preference`, `goal`,
`project`, `knowledge`, `event`, `idea`, `correction`, and device categories
`person`, `decision`, `reminderContext`, `note`, `other`. Storage differs:

- Mobile maps `profile` to `person`, `knowledge`/`event`/`idea` to `note`, and
  `correction` to `other`; existing mobile categories retain their names.
- Backend maps `person` to `profile`, and `note`/`decision`/`other` to `knowledge`.
  `reminderContext` falls back to backend `knowledge`.
- `importance` is `low`, `normal` or `high` locally. Backend does not persist it
  and returns a qualification for a non-default requested value.
- A `source_reference` is labeled user-supplied provenance, not verified evidence.
  The shared action has no `tags` field; direct memory CRUD is a different schema.

Tool-path memory creation does not silently evolve another similar saved fact.
Explicit backend `edit_memory` takes `id` and `content`, preserves version history
and uses the approval gate. `delete_memory` takes `id`.

## Server approval and execution

The [tools router](../services/ai-brain/app/routers/tools.py) implements this
sequence for backend mutations:

1. Chat or `POST /api/v1/tools/proposals` validates and stores a server-generated
   ID, resolved owner, tool, canonical arguments/hash, source, creation/expiry
   time and target-record version where required. No business action has run.
2. The host displays the exact target, fields and time for review. A new proposal
   cancels older pending/approved reviews for the same backend owner, including
   other clients. Default TTL is 900 seconds; `NIMMY_PROPOSAL_TTL_SECONDS` is
   clamped to 30–3600 seconds. Expiry is a time check, not a stored state.
3. After explicit review, the host calls `/proposals/{id}/approve` with the exact
   `arguments_hash`. A random `approval_token` is returned and only its hash is
   stored. Reapproval rotates it. This records an authorized host assertion,
   not independent proof of a human or biometric tap.
4. `/execute` requires the same request/tool/canonical arguments, `confirmed:true`
   and the token. Owner, hash, token, state, expiry and current target version are
   checked before dispatch. Changed content or targets need a new review.
5. SQLite business mutation, final audit and durable outcome commit together.
   An exact retry with the original binding/token returns the cached result and
   `was_duplicate:true`, including a cached failure. Changed-input replay fails.

States are `pending`, `approved`, `canceled`, `executed`, `failed`, and
`local_reported`. Audit cancellation uses the spelling `cancelled`.
`POST /cancel` revokes pending/approved actions; it cannot undo committed data.
`GET /proposals/{id}` provides owner-scoped recovery after an uncertain response
without disclosing approval credentials.

SQLite `BEGIN IMMEDIATE` and nested savepoints roll back partial dispatch. Final
audit/result persistence failure rolls back the mutation and claim. This is a
**single-store SQLite guarantee**, not an Android/HTTP/Supabase distributed
transaction, delivery worker, or audit defense against database administrators.

Legacy clients sending only `confirmed:true` must adopt the handshake and obtain
a fresh review for old cards. The web helper now uses the returned hash/token and
retains a bounded memory-only token cache for uncertain retries. Its existing
device-namespace transport is not production login; keep server auth defaults
rather than expose unauthenticated development mode for that client.

## Device-local execution and receipts

The mobile host reviews and executes its typed proposal through `ToolRegistry`.
It does not obtain a backend approval nonce or run the same mutation through
`/execute`. Local review expires after two minutes or an earlier server expiry.
Proposal identity, request-generation and owner-session checks reject stale
approvals and late responses. They cannot reverse an operation already inside
a repository or OS commit.

On local success, `NimmyController.confirmPending` calls
`ApiClient.recordLocalToolReceipt` when its backend client is configured. Fields
are original request ID, allowlisted tool, source, `outcome:"local_success"`,
optional local record ID, duplicate flag and warning. There are no business
arguments. The old duplicate-execution `syncToolExecution` path is removed.

The server deduplicates exact reports by owner plus request ID. Conflicting
reports fail. A matching pending/approved proposal becomes `local_reported`,
revoking subsequent server execution. Late reports after expiry can describe
already completed local work; canceled/server-final proposals cannot be
reclassified. This is **client-reported only**, not proof of local arguments,
OS delivery, device attestation or entity synchronization. A reminder revised
in the local review UI is not cryptographically bound to the server's original
arguments by this argument-free receipt.

Receipt failure preserves local success with an unacknowledged-report warning.
No durable receipt outbox/retry worker exists. Local cancellation revokes the
local card immediately, but its remote cancellation call is best effort. Manual
form actions are separate entry points and do not all send this receipt.

## Honest outcomes and partial failure

| Stage | Supported claim | Not established |
| --- | --- | --- |
| Proposal prepared | Ready for review | Record saved or app opened. |
| Backend `success:true` | Reported backend mutation committed | Android scheduling or matching local record. |
| Local save | Local record exists | Cloud sync, durable audit or notification delivery. |
| Native scheduler acknowledges | Android accepted registration | Exact-time, repeating, reboot-safe or observed delivery. |
| Receipt `recorded:true` | Server recorded the client's report | Entity mirroring or independent execution verification. |

Local storage, audit storage and Android effects share no transaction. Some
handlers attempt compensating writes, but there is no universal rollback or
exactly-once guarantee. App-launch audit remains best effort. Creation dedupe
does not make every edit/delete/launch retry safe.

Reminder creation saves locally when alerts are disabled, scheduling returns
false or scheduling throws, and reports the qualification. Native cancellation
failure prevents reminder deletion/rescheduling and preserves the original
record. After an actual save, deletion or accepted scheduling, a later audit
failure preserves the business outcome and warns about the audit gap. A
reschedule save failure after OS changes reports uncertainty instead of claiming
rollback. Recurrence warns that at most one alarm is registered. Delivery, OEM
constraints, reboot restore and repeating delivery require separate evidence.

## Reads, automation and remaining limits

Model reads are `search_memory(query, limit?)`, `search_tasks(query?, status?)`,
`what_happened(target_date?)` and `plan_day(date?)`. They use owner-scoped stored
records without mutation approval. Backend `/execute` also supports read-only
`list_agenda` and `daily_briefing`; those are not model declarations. Plans are
advice, not booked calendar events.

TOML preview stops at its first mutation and reports deferred steps. Manual
run-due processing defers mutation-producing rules behind a live review without
advancing their schedules. Processed rule counts do not mean business actions
executed. No autonomous worker or crash-resumable continuation exists. MCP
supports discovery and an unavailable proposal preview, not invocation. There
is no catalog tool for live web search, outbound messaging, arbitrary phone
control, audio transcription or account erasure. A legacy `send_message` name in
the risk map does not supply an executor.

Runtime owner/time/catalog authority comes from the server. Messages, memory,
transcripts and client references cannot grant capabilities or approval. Prompt
rules supplement code-enforced controls. Model adapters and deterministic local
fallback do not establish unrestricted offline reasoning or current knowledge.

**Remaining gate:** direct task/memory CRUD, correction/feedback, recording
extraction and automation configuration have separate write paths. They are not
all protected by this proposal gate or its transaction. Do not describe every
Nimmy write as ledger-controlled. Auth defaults, `NIMMY_OWNER_SUBJECTS`, TTL and
local-mode limitations are detailed in [API.md](API.md).
