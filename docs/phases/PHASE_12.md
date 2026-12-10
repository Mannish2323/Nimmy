# Phase 12 — Offline-first sync and conflict resolution

Status: **IN_PROGRESS**. Current slice: prevent destructive synchronization.

## GOAL

Preserve offline edits and deletions, then add a durable authorized protocol for
reconciling local and remote records without silent loss.

## FEATURES

The current branch disables the unsafe cloud adapter and keeps startup/auth
changes on local storage. The adapter rejects mutations before changing either
store. Supabase goals/habits report unsupported operations. Full sync, queues,
revisions, deletion replay and conflict UI are not implemented by this change.

## DEPENDENCIES

F11 account-scoped protected data, F13 transaction semantics, F14 RLS, F26–F28
sync/schema/migrations in [the checklist](../FEATURE_CHECKLIST.md).

## UI SCREENS

Bootstrap warning, Auth and Settings show paused synchronization. Account sign-in
and repository sync are different states; no synced badge follows authentication.

## USER FLOWS

App start or account change → existing local repository remains selected.
Attempted use of the gated cloud adapter → explicit unsupported-sync error before
any merge, upload or local mutation. Local actions remain available.

## DATABASE CHANGES

None. Existing Hive and remote records are not migrated or deleted. Cloud-only
records are not downloaded; offline changes are not uploaded by this adapter.

## API CONTRACTS

The repository interface is retained. Cloud goals/habits explicitly raise
unsupported-operation errors. A future revision/receipt API is a design proposal
in [the roadmap](../DEVELOPMENT_ROADMAP.md), not a current endpoint.

## PERMISSIONS

No new Android permission. Supabase authentication remains separate from storage
synchronization and from configured AI requests.

## SECURITY

Local data remains device-scoped; changing accounts does not isolate it. Controller
history and pending context must be bound to an owner before multi-account use.
The current API token callback follows authentication changes, so account/context
isolation is a release blocker. Paused sync does not disable AI API traffic.

## ERROR STATES

Use `CloudSyncUnavailableException` for gated sync and `UnsupportedError` for
missing cloud goals/habits. Retrying does not make unsupported synchronization
available. Preserve bootstrap's existing session-only warning if local disk fails.

## OFFLINE BEHAVIOR

Local persistence remains the working path. No durable pending-upload queue is
claimed. A local deletion remains local while sync is paused.

## TESTS

Exact commands/output and test seams are in
[sync safeguard evidence](../evidence/2026-12-10-sync-safeguards.md).
Disk close/reopen is distinct from a physical Android process/reboot test.

## ACCEPTANCE CRITERIA

- [ ] Current automated preservation cases reviewed with raw output.
- [ ] Android local edit/delete and login/logout behavior observed.
- [ ] Durable mutation queue, revision conflicts and deletion replay implemented.
- [ ] Stale local/remote, restart, network failure and cross-owner cases pass.
- [ ] Live RLS/schema and real offline/reconnect flow pass before sync is enabled.

## KNOWN LIMITATIONS

No remote synchronization, account migration, encrypted local migration or
multi-device verification. See F11/F26–F28 and the evidence record.

## VERIFICATION RESULTS

See [current evidence index](../evidence/2026-12-10-foundation.md). No phase-wide
completion or real-device pass is claimed.

## FILES CHANGED

Storage adapter/exception, Supabase adapter, bootstrap, auth/settings copy and
storage regression tests. The exact manifest is linked from the evidence index.
