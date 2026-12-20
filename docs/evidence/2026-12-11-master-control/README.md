# Master Control integration evidence — 11 December 2026

**Feature/Phase 1 status: IN_PROGRESS.** This work builds on PR #8 at
`c40b4d57241e582eea32e79d0f06245583a87b86`. It adds the primary Android control
panel and real module routing; it does not certify a completed live assistant.
The final software gates passed at `cf63379`; physical acceptance is still open.

## Scope

- Central searchable directory and real preference/action callbacks.
- Home and More entry points, plus capability-aware full-backend tools.
- Tasks/Projects/Goals/Habits query routing, retained-route updates and fallback.
- Current module/function documentation without private cloud-account metadata.

The [feature dictionary](../../MASTER_CONTROL.md) describes the controls and
their dependencies. Existing services, local stores, owner gate and controlled
tool review are reused. No backend, cloud account, database or OS permission
configuration is changed by this slice.

## Initial slice verification

| Command/check | Initial result | Evidence |
| --- | --- | --- |
| Cached pinned Dart `format --output=none` on nine changed Dart files | Exit 0; syntax parsed, package-lint include unavailable; existing formatting differences not written | [Raw parse output](dart-parse.txt) |
| `git diff --check` | Exit 0, no whitespace errors | [Raw result](diff-check.txt) |
| Independent changed-source review | No remaining production blocker found; two test-fidelity suggestions applied | Review scope below |
| Initial hosted analyzer | Failed on one test-only `use_super_parameters` lint | [Run 48705178741](https://github.com/Mannish2323/Nimmy/actions/runs/48705178741); regression/APK steps were skipped |

The table above preserves the initial slice's evidence. Final hosted
source/artifact provenance is recorded below; earlier cloud-chat results
establish their earlier revision only. [Changed files](changed-files.txt) and
[implementation locations](implementation-locations.txt) identify this slice.

The initial suite contained 26 cases: 18 focused catalog/control cases and eight
real-router navigation cases. At that checkpoint they were written and parsed.
Platform, persistence-error and provider fakes are confined to tests. Layout
fixtures use the production theme at 320 x 740 with 2x text, and 840 x 390 with
normal text; the latter exercises the two-column layout branch.

## Final hosted software result

[Android run 48711187077](https://github.com/Mannish2323/Nimmy/actions/runs/48711187077)
passed analyzer, 47 native wake checks, 16 strict-JDK17 reminder cases, the full
395-case Flutter suite and APK compilation. Code source was
`cf6337957bb9c9cb6ce9dc7b3427d812cb4ccea1`, with matching mobile tree
`502a07997a8d2bff662e2992f74d9256e0cfb2fd` in the PR merge checkout.

The final Master Control tests include 18 focused cases and nine real-router
cases. The extra case covers direct entry, root-modal and shell round trips,
retained search and Home fallback. The routing fix shares one shell navigator;
the Dashboard heading now fits the original viewport. No failing case was
removed and exceptions are not ignored. Full source, artifact and other
component results are in the [final upgrade evidence](../2026-12-11-project-upgrade/README.md).

## Publication authorization and first hosted result

The GitHub `create_tree` action for this reviewed source/documentation change
was rejected by automatic approval review. Its stated reason was that explicit
user-authored authorization to publish the potentially sensitive files to
`Mannish2323/Nimmy` had not been established. No alternate upload/push route was
attempted. The proposed destination is the existing PR #8 branch
`feat/live-chat-supabase-vercel`.

The user subsequently explicitly authorized reviewed code publication to that
repository and tests/builds. The reviewed 21-file change was published as
`c3ec53de41df5e2045b5a9a50aab2e6f02e9c4f3`. Its full Git tree
`ab3bbee9a062a82f4472c09bd524fa448900b67a` exactly matches the local reviewed
commit `651c5299e0cde3c44f419b0e5e7ff0057dc7de34`. The publication gate is resolved.

The first Android run checked out merge commit
`13df0e6856898faf12cb7522fae41402e784edf3`, with matching mobile tree
`7ab612482d2afac9b7d11a702075eac119cc3269`. Analysis found one test-only
`use_super_parameters` lint in `master_control_screen_test.dart`; tests and APK
were skipped. The follow-up project upgrade corrects it and records subsequent
verification in [the project-upgrade evidence](../2026-12-11-project-upgrade/README.md).
No pass is inferred from source publication or this failed run.

Local dependency bootstrap previously encountered an automatically rejected
credential-sensitive metadata request. That setup is not retried in this slice.
The cached Dart formatter can parse source without establishing Flutter type
analysis or runtime behavior. The existing GitHub Android workflow is the
verification/build path for this revision.

## Required acceptance

- Real router Home/More entry and Back behavior.
- Correct productivity tabs, creation flow and unknown-query fallback.
- Search, visible empty results and explicit unavailable-capability behavior.
- Real preference writes and failures, duplicate-tap prevention and session checks.
- No permissions/audio/tool execution merely from opening the panel.
- Small-screen and large-text layout; current mobile regression suite.
- Exact-revision analyzer and debug APK evidence.

Physical Android acceptance remains open for navigation/text scaling,
voice/wake/native behavior and a safe installation/update. Test fakes do not
establish actual microphone, notification, speech or recorder behavior. The
default workflow APK is unconfigured for cloud AI and is not a published
production release.

## Independent review

A separate reviewer checked actual routes, controllers, capability semantics,
unsupported legacy bridges and inert settings before implementation. It
identified the distinction between repository sync and AI availability, the
chat-only automation/LiveKit restriction, placeholder Magic Tools and the need
for real productivity tab routing. Its changed-source review also corrected
launcher/SMS/Bubble Studio descriptions and searchable settings aliases. The
focused tests use the production theme and mode-matched fake client. The review
did not run Flutter or certify phone behavior.
