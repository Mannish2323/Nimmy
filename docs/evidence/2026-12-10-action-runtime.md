# Bound actions, runtime policy and receipt recovery evidence

Date: 10 December 2026. Reconstructed from restored baseline
`93388452ceaa732f7ea7c925dc0b203982d68a14` after the workspace/runtime reset.
The previously tested uncommitted source was lost; this is a newly reconstructed
implementation, not a byte-for-byte recovered tree. Prior 140-test results are
historical and are not used to certify this source. This report covers the primary
FastAPI service and narrow web tool helper, not a separate Android application.

## Fresh results

| Check | Actual recovery result | Evidence |
| --- | --- | --- |
| First baseline regression run after restoring the gate | 94 passed, 1 failed: the old positive test omitted the new approval nonce | [Initial output](raw/2026-12-10-recovery-backend-initial.txt) |
| Migrated baseline plus bound-action cases | 137 passed, 3 existing warnings | [Action checkpoint](raw/2026-12-10-recovery-backend-actions.txt) |
| Final full backend suite | **157 passed, 3 existing warnings**, exit 0, 2.59 seconds | [Final backend output](raw/2026-12-10-recovery-backend-final.txt) |
| Web native Node TypeScript test suite | **13 passed**, exit 0 | [Web output](raw/2026-12-10-recovery-web-tests.txt) |

The three Python warnings are the existing AnyIO alias and two test uses of
`datetime.utcnow()`. Node emits the existing module-type package warning; it was
not suppressed. The restored SDK/runtime was Python 3.12.16. An isolated virtual
environment installed the existing pinned FastAPI 0.115.0, Uvicorn 0.34.0,
Pydantic 2.10.0, dotenv 1.1.0, httpx 0.28.1, python-jose 3.4.0 and livekit-api
2.0.1 dependencies, plus pytest. Heavy optional model packages were not needed
for these offline/mocked tests. The normal requirements file was not weakened.

Commands, from the indicated module:

```bash
# services/ai-brain, isolated Python environment
python -m pytest tests -q
python -m compileall -q app

# apps/web, provided Node runtime; no dependency install
node --test tests/*.test.ts
```

No live provider, account, credentials, outbound message, deployment, or Android
side effect was used. The backend fixture rejects unmocked outbound HTTP. The
async test fixture explicitly selects asyncio, matching the production loop and
avoiding an undeclared Trio requirement. Per-test limiter buckets reset for
isolation while the existing within-test rate-limit regression remains active.
Production-default auth cases opt out of permissive local-mode fixtures.

Semantic TypeScript and Next dependencies are absent locally. Native Node tests
parse/execute the API helper, but **no local tsc, Next lint/build, browser E2E,
physical-device or live model compatibility pass is claimed**. The integrating
agent owns those additional gates in the
[master build report](2026-12-10-master-build.md).

## Restored boundary

Strict action schemas live in
[`action_contracts.py`](../../services/ai-brain/app/services/action_contracts.py).
They reject unknown authority fields, invalid types/enums, empty selectors,
invalid package names and timestamps without offsets; timezone names are
validated. Canonical JSON adds defaults, normalizes UTC, excludes nulls and is
hashed with SHA-256. The 15 mobile actions and four model reads are declared from
the actual schema catalog. Backend explicit preparation additionally accepts
memory edit/delete. Shared note/memory actions do not advertise unsupported tags.

[`action_ledger.py`](../../services/ai-brain/app/services/action_ledger.py)
stores owner, server-generated ID, tool, immutable arguments/hash, source, times,
state, target version, approval-token hash and durable outcome. A new proposal
cancels prior pending/approved reviews for that owner across clients. Review
expiry defaults to 900 seconds and is clamped to 30–3600. Approval asserts that an
authorized host reviewed the exact hash; it is not biometric or independent
human-presence proof. Reapproval rotates a random nonce. The nonce is not sent
to a model or returned by status lookup.

[`ToolEngine`](../../services/ai-brain/app/services/tool_engine.py) checks the
owner, exact canonical arguments, token, state and expiry before mutation, then
rechecks the bound target version. Unique exact task title matches precede unique
substring matches; ambiguity never silently chooses the first row. Device IDs
are not translated to backend IDs. Android app launch is rejected by the backend
rather than represented as success.

[`NimmyStore.transaction`](../../services/ai-brain/app/services/storage_store.py)
uses `BEGIN IMMEDIATE`, a thread-local reused connection, a reentrant lock and
nested savepoints. Partial dispatch is rolled back. Business mutation, final
audit and cached result commit together; audit/result persistence failure rolls
back the business effect and claim. Exact same-binding retries return the durable
outcome without another mutation/audit, including a cached failure. Different
inputs or another attempted action need a new proposal.

This guarantee is limited to SQLite work inside this tool boundary. It does not
include Android effects, remote services, other databases, durable delivery or
administrator-proof auditing. Direct CRUD/correction/feedback/recording and rule
configuration routes retain their own write paths and are not all gated by this
ledger. Tool-path memory creation no longer silently evolves another similar
fact; explicit editing preserves version history. Backend reminder results
identify record persistence and keep device scheduling separate.

## HTTP and mobile contract

[`routers/tools.py`](../../services/ai-brain/app/routers/tools.py) exposes:

- `POST /api/v1/tools/proposals`: tool, arguments, optional source; returns the
  stored proposal, canonical hash and expiry.
- `POST /api/v1/tools/proposals/{id}/approve`: reviewed arguments_hash; returns
  request_id, approval_token and expiry.
- `POST /api/v1/tools/execute`: existing ID/tool/arguments, confirmed=true and
  token; a boolean by itself does not authorize a backend mutation.
- `GET /api/v1/tools/proposals/{id}`: owner-scoped state and outcome recovery.
- `POST /api/v1/tools/cancel`: revoke pending/approved review, not committed data.
- `POST /api/v1/tools/receipts`: record a device-reported outcome without executing
  or mirroring the business action.

Receipt fields remain compatible with the recovering mobile integration:

```json
{
  "request_id": "original-local-or-server-proposal-id",
  "tool_name": "create_task",
  "source": "text",
  "outcome": "local_success",
  "local_record_id": "optional-device-record-id",
  "was_duplicate": false,
  "warning": "optional local-result qualification"
}
```

The endpoint rejects business arguments and caller owner fields. The response is
`{recorded,receipt_id,was_duplicate}`. Identical reports dedupe by owner/request;
conflicts fail. An owned matching server proposal becomes `local_reported` and
cannot later execute remotely. A late report after expiry is allowed because it
reports an already-asserted local outcome. Canceled/server-final proposals cannot
be reclassified. A receipt is **client-reported only**, not attestation, binding
of revised local arguments, notification verification or cross-store sync.
There is no durable receipt outbox or report retry worker.

The web API helper and three callers pass the reviewed hash, obtain a token and
execute with it. A bounded memory-only token cache permits an uncertain retry
without silently minting new approval. Missing-hash legacy cards fail with a
review explanation. Existing web device-namespace transport is still not a
production login implementation; authenticated backend defaults remain intact.

## Host authority, owner policy and provider behavior

[`runtime_policy.py`](../../services/ai-brain/app/services/runtime_policy.py)
constructs owner scope/auth mode, current server time, validated display timezone,
actual catalog and recent ledger facts. Only allowlisted bounded client record
fields enter as unverified references. Client tool definitions, owner claims,
permissions and approval fields cannot override the protected runtime object.
Prompts supplement code controls; they do not establish infallibility or
hallucination-free general answers.

The model can prepare at most one mutation per response. Server-written review
wording replaces model-written completion text for proposals. Missing event
times, ambiguous task times and ambiguous completion targets require clarification.
Pending reminder/event correction replaces the review with its correction record
atomically. Committed/expired proposals cannot become duplicate creation through
a correction turn.

`NIMMY_OWNER_SUBJECTS` is an optional exact verified-subject allowlist applied to
shared HTTP auth and LiveKit token issuance. Unverified local namespaces cannot
bypass it. This does not redesign issuer/audience checks, session revocation,
attestation or rate-limit identity. Default auth still fails closed.

The language tutor now puts the Gemini key in `x-goog-api-key`, never the URL, and
logs only provider/error type/status. Provider/fallback provenance is set by
server code. Finite Japanese/French/Hindi examples are labeled as fixed offline
examples; unsupported custom translation returns unavailable. It remains a
separate tool-free generation route.

Provider routing/defaults are preserved, including the existing deprecated-model
release concern; this recovery did not make a live adapter call or select an
untested successor model. Prior research references remain useful context, not a
fresh live-provider validation result:

- [SQLite transaction semantics](https://www.sqlite.org/lang_transaction.html).
- [Python sqlite3 transaction behavior](https://docs.python.org/3.12/library/sqlite3.html).
- [Gemini API key handling](https://aistudio.google.com/docs/api-key).
- [Gemini deprecations](https://aistudio.google.com/docs/deprecations).

## Manual automation and remaining gaps

TOML preview stops at the first mutation and reports deferred steps. Manual
run-due processing serializes its SQLite work, waits behind an existing live
review and leaves deferred rules due. `executed_count` is retained as a legacy
processed-run count alongside `processed_count` and `business_actions_executed:0`.
No autonomous scheduler, durable worker, delivery retry, crash-resumable skill
continuation, MCP invocation, live web-search or transcription worker was added.
SSRF DNS-rebinding residual, cloud sync/RLS, global erasure and device acceptance
remain separately documented gates.

## Coverage and changed paths

The 95 baseline cases were retained; the positive legacy execute test was migrated
to hash/nonce approval while keeping denial, persistence, audit and retry checks.
Reconstructed action/runtime tests add 62 cases covering auth/owner spoofing,
unknown fields, hash/token/owner mismatch, supersession, cancellation, expiry,
version changes, all mutation branches, audit/result faults, partial-dispatch
rollback, two SQLite connections racing, durable reopen, receipt conflicts and
nonexecution, protected context, exact catalog, one model proposal, parser and
correction behavior, tutor provenance/redaction and manual rule/skill bounds.

Backend changes are `app/config.py`, `app/schemas.py`, routers chat/tools/voice/
skills/automations, services action_contracts/action_ledger/runtime_policy/
auth_guard/tool_engine/storage_store/llm_engine, automation skills_loader/scheduler,
tests conftest/test_cognitive_os and new test_bound_actions/test_runtime_policy_and_tutor.
Web changes are `src/lib/api.ts`, `src/app/chat/page.tsx`,
`src/components/JarvisHudWorkspace.tsx`, `src/components/HydroAssistantBubble.tsx`,
and new `tests/apiToolApproval.test.ts`. API/AI_TOOLS documentation is restored.
The separate reconstructed notification test/evidence has its own execution
status; this backend run does not validate it.
