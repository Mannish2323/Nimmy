# Nimmy — Android development roadmap

Date: **2026-12-10**. Development branch: `codex/nimmy-foundation-roadmap`.
Baseline: `b9f408229a46911f74b3b00ac0b9828dc0a28fa8` in `Mannish2323/Nimmy`.

## Outcome and scope

Build one personal Android assistant that can listen, understand a request,
retrieve relevant memory, propose a controlled action, obtain the required
approval, execute it, and show an honest result. Retain the existing hydro bubble
as the interaction surface. Make reliability visible before adding visual detail.

This roadmap uses the existing Flutter/Kotlin app and Python backend. It does not
replace them with a separate generated Android application. Existing web and
experimental services remain outside this Android development slice unless a
shared API change requires compatibility work.

## What the audit changes

| Existing source | Practical implication |
| --- | --- |
| Device voice/TTS, LiveKit transport, native wake service | Experimental v3 classifier, cached Java ORT pipeline and app-wide release-ACK coordinator now exist. Complete physical owner/lifecycle acceptance; wake is foreground and owner-unlocked only. |
| Local Hive repositories and Supabase adapter | Keep local data usable. The old remote-then-local merge is unsafe; pause sync until a real protocol exists. |
| Tool proposals, confirmation UI and audits | Keep the flow, but bind approvals to immutable server records and make actions/audits recoverable. |
| SQLite memory, FTS5/RRF retrieval, correction engine | Evaluate relevance and conflicts before promising that Nimmy “remembers everything.” |
| Knowledge classification, recording extraction, MCP discovery | Each is a useful component; none alone supplies live search, audio transcription or external tool execution. |
| Many settings and a polished bubble | Wire every setting to behavior; measure Android performance/accessibility instead of inferring quality from screenshots. |

Code findings are traceable through [FEATURE_MATRIX.md](FEATURE_MATRIX.md), the
[checklist](FEATURE_CHECKLIST.md), and the [evidence index](evidence/2026-12-10-foundation.md).
External constraints and research decisions are in [RESEARCH_NOTES.md](RESEARCH_NOTES.md).

## Milestones and exit gates

These are ordered milestones, not delivery-date promises. Work can run in
parallel only when it does not bypass a dependency or mix database migrations.

| Milestone | Checklist items | Deliverable | Exit gate |
| --- | --- | --- | --- |
| A. Protect the foundation | F01–F09 | Build/test workflow, voice/permission fixes, default auth, safe logs/network policy, local-data safeguard | Current-revision software checks and honest list of blocked build/device checks |
| B. Establish the owner and trusted actions | F10–F14, F28, F39 | Owner lock, protected storage, bound proposals, atomic receipts, live RLS tests and data controls | Unauthorized/replayed actions fail; migration/export/restore/deletion demonstrated |
| C. Make daily Android voice useful | F15–F21, F40–F41 | Wake model, microphone state machine, languages, reliable reminders, app launching | Device matrix with actual notification/audio outcomes and measured latency/battery |
| D. Add durable capture and synchronization | F22–F27 | Recorder/transcription/review, retention, versioned outbox sync, cloud productivity tables | Recovery and conflict tests plus real offline-edit/reconnect demonstration |
| E. Add grounded intelligence and automation | F29–F38 | Search citations, document ingestion, evaluated models/memory, durable worker, authorized integrations | Held-out evaluation and end-to-end actions with receipts and failure recovery |
| F. Personal release | F42 and all applicable gates | Signed APK and seven-day use report | No open data-loss/auth/build blockers; exact limitations disclosed |

F31's supported-model migration is required before any live Gemini rollout;
its later streaming work does not postpone that release gate. See the
[model-lifecycle finding](RESEARCH_NOTES.md#9-model-lifecycle).

### Milestone A — current implementation

1. Pin a Flutter toolchain compatible with the checked-in lockfile. Add a primary
   mobile workflow that runs analyzer, tests and a debug APK build. Keep failures
   visible; do not suppress analyzer errors to obtain a green check.
2. Make both voice implementations honor the same boolean cancellation contract.
   Permission-status reads must not trigger the operating-system permission UI.
3. Require backend authentication by default, use a loopback development binding,
   and retain local mode only as an explicit opt-in. Device IDs are development
   namespaces, not credentials or owner verification.
4. Enforce MCP private-network policy on the server. Preserve metadata and
   loopback denial even for an explicitly trusted private LAN integration.
5. Keep provider keys out of request URLs and do not print raw provider errors.
6. Remove the destructive cloud merge path. Keep the app on its local repository
   across authentication changes and show that sync is paused. Unsupported cloud
   goals/habits must fail clearly.

This is a deliberate containment change, not completed cloud synchronization.
Existing cloud records are not deleted or automatically migrated. Configured
model requests and best-effort backend tool execution remain separate network
operations. The latter can persist server records after local success; the
current client ignores transport and unsuccessful-response outcomes. F13/F26
must replace that assumption with explicit execution authority and reconciliation.

### Milestone B — owner and action integrity

An owner unlock and an API credential solve different problems. The application
gate protects private UI/actions on a device; the server must independently
validate its caller and enforce a configured owner allowlist for a personal
deployment. A wake detector can recognize a phrase without proving
identity. Voice matching, if later added, is a convenience signal and must not
be the sole authorization for consequential actions.

Proposed approval record:

```text
proposal_id, owner_id, tool_name, canonical_arguments, arguments_hash,
created_at, expires_at, approval_state, consumed_at, execution_receipt_id
```

The server owns this record. Confirmation references its ID; execution reloads
the stored arguments and atomically consumes the approval. Reject a client that
changes the action, substitutes another owner's ID, reuses the approval, or
tries it after expiry. Resolve cancellation and concurrent execution in tests.

For actions inside one database, update state and audit in a single transaction.
For an Android action plus remote receipt, persist a local pending receipt and
retry it without repeating the physical action. Clearly distinguish “scheduled,”
“delivered,” “opened external app,” and “external service confirmed.”

Storage migration must preserve existing local records and have a tested recovery
path. Encrypting a new empty database is not proof that old personal data was
protected. Do not claim full account deletion until every relevant file, record,
token and retained backup is covered by the stated policy.

### Milestone C — voice state, wake model, and reminders

Use one explicit voice-session state machine shared by UI and native lifecycle.
Events include wake detection, mic acquisition, partial/final transcript, tool
proposal, approval, result, TTS, interruption, timeout and cancellation. Each
transition should identify its audio owner and release path. Unsupported wake
startup must leave a usable tap-to-talk entry point.

Package the trained Nimmy classifier only with documented provenance, license,
input/output shapes, sample-rate contract, hash and held-out evaluation. Report
false activations per hour separately from recall. Training samples cannot double
as the only evaluation set. A replayed voice should not bypass owner controls.

The [v3 experimental model](WAKE_WORD_MODEL.md) now supplies those artifacts and
passed fresh software evaluation: 87.5% Nimmy recall, 97.0% Hey Nimmy recall,
1.375% near-miss false clips and one false event in 6.452658 hours of fresh speech
and environmental recordings. Those negative trials were individually primed;
they do not represent a continuous household recording. The previous v2 negative
benchmark failed and became v3 development data; it cannot serve as v3's final
test. Keep the original 90/100 owner-positive and at-most-one-false-event/eight-
hours personal gate open, together with fresh music/TV and physical-phone tests.
The [evidence bundle](evidence/2026-12-10-wake-model/README.md) records exact
model/software results and their limits.

The implemented coordinator admits fresh, deduplicated activations across app
routes only after an explicit start, while foreground, owner-unlocked and idle.
It waits for native microphone release before device STT. Lock/background revoke
pending work; restored consent alone cannot start capture. Automatic wake never
connects the LiveKit transport. Keep these controls in the physical test matrix.

Run voice tests on a supported physical device with Hindi, English and mixed
utterances, including “kal,” AM/PM ambiguity, names, cancel and corrections.
Expose cloud/offline availability accurately; Android's speech API does not imply
that every recognizer or language is available offline.

Reminders need a persistent intent and reconciler. A reboot receiver must restore
eligible schedules from storage, while cancellation removes both the stored
intent and OS request. Check time-zone/clock changes, denied notification or
exact-alarm access, battery constraints and app updates. An inexact alarm should
not be described as guaranteed exact-minute delivery.

### Milestone D — data and capture

Proposed sync contract, to be implemented before enabling the cloud adapter:

| Element | Required behavior |
| --- | --- |
| Local transaction | Save entity change and pending mutation together |
| Mutation identity | Stable idempotency ID, owner, entity ID, operation, base revision and payload |
| Server application | Authorize owner, validate revision, write change/tombstone plus receipt atomically |
| Acknowledgment | Clear pending state only after matching acknowledged mutation |
| Conflicts | Preserve both versions; deterministic safe resolution or explicit user review |
| Deletions | Tombstone/acknowledgment prevents deleted records reappearing |
| Retry | Bounded backoff, durable state, cancellation and observable failure |
| Account switch | Prevent one owner's pending data from being uploaded to another account |

These are design requirements, not capabilities of the current adapter. Acceptance
must cover local-newer/remote-newer conflicts, create/update/delete offline,
restart before acknowledgment, duplicate delivery, server validation failure,
expired auth and account switch. Only then change the capability declaration and
reintroduce cloud startup wiring.

Recording needs an end-to-end job, not only a summary endpoint: actual audio,
transcription, source-aligned output, user review, save and retention cleanup.
Store processing state durably so a canceled job cannot later create tasks.
Measure retained file bytes and DB rows before/after expiry to prove deletion.

### Milestone E — smarter features with evidence

Search should return sources and retrieval timestamps in a normalized response
contract. Bind displayed citations to the claims supported by that response;
do not fabricate a source when the provider returns none. Select the concrete
provider API/version from its supported documentation at implementation time.
The repository's existing text-generation call does not automatically gain
grounding by adding a provider key.

Evaluate model choices using the same versioned Nimmy corpus. Include supported
commands, unsupported requests, ambiguous dates, memory conflicts, current facts,
malicious retrieved instructions and tool-result failures. Record intent/action
success, factual support, latency, cost and user correction rate. Do not assign a
“master AI” rating from a provider name or a prompt alone.

Automation requires an actual worker process with restart-safe jobs and receipts.
MCP needs execution as well as discovery, with registered schemas and host-enforced
permissions. External content is data: it cannot grant permissions, rewrite owner
instructions or authorize sending private data. Network egress enforcement must
cover the connection, not merely a DNS lookup before a second connection lookup.

## Verification and release discipline

Every change records the command, raw output, files, scope, mocks and untested
boundaries. Device results name model, Android version, build revision, setup,
steps, expected and observed behavior. Never reuse a historical pass count as
proof for the current APK.

Suggested personal-use evaluation includes repeated command runs, canceled
actions, rebooted reminders, an offline editing session, an interrupted recording,
an expired token and a failed model request. The release report must include the
failures and recovery paths, not only successful demos. No store publication,
unlimited always-on behavior, or full product completion is implied by this plan.
