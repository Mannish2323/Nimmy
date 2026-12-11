# Master Control integration evidence — 11 December 2026

**Feature/Phase 1 status: IN_PROGRESS.** This work builds on PR #8 at
`c40b4d57241e582eea32e79d0f06245583a87b86`. It adds the primary Android control
panel and real module routing; it does not certify a completed live assistant.

## Scope

- Central searchable directory and real preference/action callbacks.
- Home and More entry points, plus capability-aware full-backend tools.
- Tasks/Projects/Goals/Habits query routing, retained-route updates and fallback.
- Current module/function documentation without private cloud-account metadata.

The [feature dictionary](../../MASTER_CONTROL.md) describes the controls and
their dependencies. Existing services, local stores, owner gate and controlled
tool review are reused. No backend, cloud account, database or OS permission
configuration is changed by this slice.

## Verification status

| Command/check | Actual current result | Evidence |
| --- | --- | --- |
| Cached pinned Dart `format --output=none` on nine changed Dart files | Exit 0; syntax parsed, package-lint include unavailable; existing formatting differences not written | [Raw parse output](dart-parse.txt) |
| `git diff --check` | Exit 0, no whitespace errors | [Raw result](diff-check.txt) |
| Independent changed-source review | No remaining production blocker found; two test-fidelity suggestions applied | Review scope below |
| Hosted analyzer/full Flutter tests/debug APK | Blocked pending explicit authorization for GitHub publication | No pass inferred from earlier code |

Current hosted source/artifact provenance will be recorded here after
completion. Prior cloud-chat and Android results establish the earlier
revision only. No current analyzer, regression or APK result is inferred from
source inspection or formatting. [Changed files](changed-files.txt) and
[implementation locations](implementation-locations.txt) identify this slice.

The new suite contains 26 cases: 18 focused catalog/control cases and eight
real-router navigation cases. They have been written and parsed, not run.
Platform, persistence-error and provider fakes are confined to tests. Layout
fixtures use the production theme at 320 x 740 with 2x text, and 840 x 390 with
normal text; the latter exercises the two-column layout branch.

## Publication and hosted-validation blocker

The GitHub `create_tree` action for this reviewed source/documentation change
was rejected by automatic approval review. Its stated reason was that explicit
user-authored authorization to publish the potentially sensitive files to
`Mannish2323/Nimmy` had not been established. No alternate upload/push route was
attempted. The proposed destination is the existing PR #8 branch
`feat/live-chat-supabase-vercel`; the work is prepared locally for review.

Publishing that change and starting the repository's normal Android checks
requires the user's explicit approval. No current-revision hosted tests, APK,
remote PR update or release is claimed. The earlier PR remains at its previous
published revision until publication is authorized.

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
