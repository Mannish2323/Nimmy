# Primary Flutter storage safeguards — 2026-12-10

## Status and scope

**Safety gate verified by 31 focused tests; cloud synchronization remains IN_PROGRESS.** The targeted Flutter tests completed with exit code `0`, including real Hive file close/reopen checks. This change does **not** implement cloud synchronization, a durable outbox, cloud goal/habit CRUD, or a database migration. No Android-device or live-Supabase verification is claimed.

Scope is the primary Flutter app at `apps/mobile`. No `apps/android-native` code, live Supabase database, user records, or device was modified. The base revision is `b9f4082` on `codex/nimmy-foundation-roadmap`; no commit or remote write is part of this verification.

## Defect and bounded decision

The previous `OfflineFirstNimmyRepository.synchronize()` copied remote records into local storage unconditionally and then uploaded local records. A stale remote record could therefore replace an offline edit before that edit was uploaded. Uploading the local records first would instead risk overwriting a newer cloud record. The prior best-effort write helper swallowed failures, had no persisted mutation queue, and did not retain deletion tombstones.

The repository API only provides unconditional save/delete operations. `updatedAt` values on models do not provide atomic server conflict checks or a durable reconciliation history. This change deliberately pauses repository synchronization to Supabase and keeps local storage usable. It does not select a silent winner for conflicts or promise eventual replay of offline changes through this repository.

This gate is **not a network-off switch**. Configured AI requests, conversation context, and the separate backend tool-execution mirroring path can still transmit data. They are outside this storage change; selecting a local repository must not be presented as an all-app no-upload guarantee.

Android's official [offline-first data-layer guidance](https://developer.android.com/topic/architecture/data-layer/offline-first), consulted on 2026-12-10, discusses durable write queues, retries, and version-aware conflict resolution for local edits. The choice to pause this repository's cloud sync is a project-specific inference from the missing contracts; it is not a claim that the guide mandates this particular implementation.

## Guarded behavior and scope

| Entry point | Intended behavior |
| --- | --- |
| `OfflineFirstNimmyRepository.synchronize()` | Throw `CloudSyncUnavailableException` before reading or modifying either store. |
| Wrapper `initialize()` | Initialize local storage, then surface the explicit sync-unavailable exception; never initialize remote. A local initialization error remains visible. |
| Wrapper reads | Read only local data, preserving query/filter arguments. |
| Wrapper saves, deletes, audit append | Reject before modifying either local or remote data. A failed operation cannot partially succeed locally. |
| Primary bootstrap | Keep the local repository; authentication does not switch storage or initialize the remote repository. Bootstrap integration is outside this storage-focused test suite and has separate foundation evidence. |
| Direct Supabase goal/habit list/save/delete | Throw `UnsupportedError` before accessing the client. An unimplemented list must not pretend that the cloud collection is empty. |

`OfflineFirstNimmyRepository.isSynchronizationSupported` is a constant capability declaration set to `false`; it is not a flag for bypassing the guard. The typed exception states: “Cloud sync is paused to protect your saved data. Nimmy will keep using local storage.” Existing cached local records are retained. This guarded repository does not modify existing remote records or migrate, merge, delete, or re-own records on sign-in/sign-out.

## Regression cases

`test/services/sync_safeguards_test.dart` contains 25 cases:

- Preserve both stores when cloud records are older than the local edits, and when local records are older than cloud records. Snapshots cover calendar, reminders, memories, tasks, projects, goals, habits, and audit records.
- Do not upload local-only records through this repository; repeated sync attempts never invoke either store.
- Never initialize remote storage; preserve local initialization errors instead of misreporting success.
- Allow editing and deleting through the app's local fallback after the explicit sync failure.
- Preserve local recovery read filters and avoid remote access.
- Reject all 15 mutation entry points before partial local changes or remote calls.
- Close and reopen real Hive files, retaining edited task/memory records despite stale cloud copies.
- Close and reopen real Hive files, retaining task/memory/goal/habit deletions despite stale cloud copies.

`test/services/supabase_repository_contract_test.dart` contains six cases for goal/habit list/save/delete. These expect explicit unsupported-operation errors and zero Supabase-client calls.

The cloud repositories in these tests are in-memory fixtures or rejecting spies. The Hive tests use real temporary files and real Hive serialization; only the platform directory lookup is stubbed. They verify close/reopen persistence, **not** Android force-stop, crash consistency, live Supabase, account switching, database RLS, background retries, or a real device restart.

## Commands and raw evidence

Working directory for commands below is the repository root unless otherwise shown.

Formatting command executed with Dart 3.13.2 from the shared verification SDK:

```sh
/workspace/scratch/b6f25eda1b28/.verification-primary/flutter/bin/cache/dart-sdk/bin/dart format \
  apps/mobile/lib/services/storage/cloud_sync_unavailable_exception.dart \
  apps/mobile/lib/services/storage/offline_first_nimmy_repository.dart \
  apps/mobile/lib/services/storage/supabase_nimmy_repository.dart \
  apps/mobile/test/services/sync_safeguards_test.dart \
  apps/mobile/test/services/supabase_repository_contract_test.dart
```

Exit code: `0`. Raw output: [2026-12-10-sync-format.txt](raw/2026-12-10-sync-format.txt). The formatter reported a `flutter_lints` resolution warning before project dependencies were available; successful formatting is not a runtime test or analyzer result.

### Focused runtime tests

Working directory: `apps/mobile`.

```sh
timeout 240s /workspace/scratch/b6f25eda1b28/.verification-primary/flutter/bin/flutter \
  --suppress-analytics test --no-pub \
  test/services/sync_safeguards_test.dart \
  test/services/supabase_repository_contract_test.dart \
  --reporter expanded
```

**Exit code: `0`; 31 passed, 0 failed.** Raw output: [2026-12-10-sync-tests.txt](raw/2026-12-10-sync-tests.txt). Final raw line:

```text
00:00 +31: All tests passed!
```

The run used Flutter `3.47.2` / Dart `3.13.2` after the shared primary-project dependency resolution succeeded. No extra storage dependencies were added. Earlier project resolution blockers and the corrected primary dependency constraints have separate foundation/toolchain evidence.

### Formatting and source checks

A check after dependency resolution requested a layout-only change in `sync_safeguards_test.dart`; its initial exit `1` is retained in [2026-12-10-sync-format-check.txt](raw/2026-12-10-sync-format-check.txt). The formatter was then applied to that file, with output in [2026-12-10-sync-format-resolved.txt](raw/2026-12-10-sync-format-resolved.txt). No test logic changed.

Final command:

```sh
/workspace/scratch/b6f25eda1b28/.verification-primary/flutter/bin/cache/dart-sdk/bin/dart format \
  --output=none --set-exit-if-changed \
  apps/mobile/lib/services/storage/cloud_sync_unavailable_exception.dart \
  apps/mobile/lib/services/storage/offline_first_nimmy_repository.dart \
  apps/mobile/lib/services/storage/supabase_nimmy_repository.dart \
  apps/mobile/test/services/sync_safeguards_test.dart \
  apps/mobile/test/services/supabase_repository_contract_test.dart
```

**Exit code: `0`; five files, zero changed.** Raw output: [2026-12-10-sync-format-check-final.txt](raw/2026-12-10-sync-format-check-final.txt).

`git diff --check -- apps/mobile/lib/services/storage apps/mobile/lib/features/notes/notes_screen.dart apps/mobile/lib/features/nimmy_orb/nimmy_hydro_bubble_overlay.dart` also exited `0` with no diagnostics. The captured command and exit status are in [2026-12-10-sync-diff-check.txt](raw/2026-12-10-sync-diff-check.txt).

The first project-wide analyzer run reported 55 project findings, with **none in the five storage files/tests listed above**. That is not a project-wide analyzer pass. Final whole-project analysis and regression results are recorded separately in [the primary mobile evidence](2026-12-10-mobile-baseline.md).

## Source references

Line numbers refer to this working-tree implementation, not the unmodified base revision:

| Source | Relevant lines | Behavior |
| --- | --- | --- |
| `apps/mobile/lib/services/storage/cloud_sync_unavailable_exception.dart` | 1–15 | Typed error and user-facing scope. |
| `apps/mobile/lib/services/storage/offline_first_nimmy_repository.dart` | 12–39 | Safety rationale, capability declaration, local initialization, and rejected synchronization. |
| Same adapter | 41–144 | Local reads and guarded mutation methods. |
| `apps/mobile/lib/services/storage/supabase_nimmy_repository.dart` | 341–368 | Explicit unsupported goal/habit list/save/delete. |
| `apps/mobile/test/services/sync_safeguards_test.dart` | 27–264 | Conflict, no-remote-access, initialization, read, fallback, and mutation regression cases. |
| Same test file | 266–389 | Isolated real Hive file close/reopen regressions. |
| `apps/mobile/test/services/supabase_repository_contract_test.dart` | 7–66 | Six unsupported-operation cases and rejecting Supabase-client spy. |

## Files changed in this scope

- `apps/mobile/lib/services/storage/cloud_sync_unavailable_exception.dart` — added typed, non-retryable safety-gate error.
- `apps/mobile/lib/services/storage/offline_first_nimmy_repository.dart` — removed unconditional remote merge/upload and swallowed write failures; guarded cloud adapter.
- `apps/mobile/lib/services/storage/supabase_nimmy_repository.dart` — explicit unsupported goal/habit operations.
- `apps/mobile/test/services/sync_safeguards_test.dart` — guard, conflict, failure, local fallback, and real Hive close/reopen regressions.
- `apps/mobile/test/services/supabase_repository_contract_test.dart` — unsupported goal/habit contract regressions.
- `apps/mobile/lib/features/nimmy_orb/nimmy_hydro_bubble_overlay.dart` — one explicit `models/reminder.dart` import, resolving `InteractionSource` at the existing voice/text submission sites.
- `apps/mobile/lib/features/notes/notes_screen.dart` — explicit `InteractionSource` import, removed the unsupported Ideas filter/chip and unused editor category field; see the narrow compile-repair note below.
- `docs/evidence/2026-12-10-sync-safeguards.md` and the linked `2026-12-10-sync-*` raw logs — evidence for this work.

Other changes to bootstrap, auth/settings copy, permissions, voice, backend, CI, and common status documents have separate foundation evidence.

## Additional narrow compile repairs

The first analyzer run found missing `InteractionSource` imports in the hydro overlay and notes screen, plus a reference to nonexistent `MemoryCategory.idea` and an unused notes editor field. The real enum is declared in `models/reminder.dart`; it is now explicitly imported at overlay line 13 and notes line 7. The two subsequently reported unused imports in notes (`app_theme.dart` and `tool_action.dart`) were also removed.

The notes screen retains the supported All, Journal (`MemoryCategory.note`), and Decisions (`MemoryCategory.decision`) filters at lines 40–48 and 119. The unsupported Ideas filter/chip was removed. No category was invented and no stored value or migration was introduced. The unused editor `_category` field was removed; the existing note command and confirmation path are unchanged. `services/tools/tool_registry.dart` already creates notes with `MemoryCategory.note`, and `services/ai/intent_parser.dart` already maps ordinary saved text to `note` unless its existing category heuristics apply.

Verification of these small compile repairs belongs to the final project analyzer/regression run. The 31 storage-only tests do not exercise these UI files. No new UI behavior or real-device validation is claimed.

The later full-suite failures led to a separate bounded orb lifecycle/gesture repair, documented in [2026-12-10-orb-lifecycle.md](2026-12-10-orb-lifecycle.md). Its 11 focused passing tests are separate from the 31 storage cases above.

## Remaining requirements before restoring cloud sync

1. Define account/device ownership and a deliberate local-data migration contract. Local Hive boxes currently remain device-scoped; this patch does not add per-account isolation or encryption.
2. Add durable mutation records and deletion tombstones with crash-safe write ordering. Define retention, acknowledgement, and retry visibility instead of silently discarding failures.
3. Add server-enforced revisions or equivalent atomic conflict detection, an explicit reconciliation policy, and retention of conflicting user changes. Timestamp comparison in the client alone is insufficient to prevent races.
4. Verify idempotent replay, network interruption, process restart, retries, deletion propagation, and concurrent remote updates against the actual schema and access policies.
5. Implement and test cloud goal/habit CRUD only with a verified schema and migration plan. No such migration is included here.
6. Verify the complete production path on a real Android device before marking the sync feature complete.

This guarded repository does not download cloud-only records or propagate local deletions. Using local storage is intentional until reconciliation can be reintroduced without losing either side's data. Separate configured AI/backend traffic remains outside this guard.
