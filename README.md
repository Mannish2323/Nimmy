# Nimmy

**[Download Android APK — NIMMY 1.1.0 preview](https://github.com/Mannish2323/Nimmy/releases/download/v1.1.0-preview.1/NIMMY-1.1.0-Android-debug.apk)** · [Install / find the APK](DOWNLOAD_APK.md)

> **Known issue in preview 1.1.0:** startup can show an `OwnerLockService` error.
> The failure has been reproduced in a production-app regression test. A
> corrected build is being prepared; this existing download does not contain it.

**A personal Android assistant for voice, memory and actions you approve.**

Nimmy brings spoken commands, daily planning and personal context into a focused
Android interface. Its Hydro Bubble is a responsive sphere of individual water
droplets, with interaction states connected to the assistant's actual activity.

[Current Android source](https://github.com/Mannish2323/Nimmy/tree/main)
· [Android preview](https://github.com/Mannish2323/Nimmy/releases/tag/v1.1.0-preview.1)
· [Merged foundation PR](https://github.com/Mannish2323/Nimmy/pull/3)
· [Build evidence](https://github.com/Mannish2323/Nimmy/blob/main/docs/evidence/2026-12-10-master-build.md)
· [Feature checklist](https://github.com/Mannish2323/Nimmy/blob/main/docs/FEATURE_CHECKLIST.md)
· [Branch workflow](docs/BRANCH_WORKFLOW.md)

> **Development status — 10 December 2026:** The Android foundation from PR #3
> is integrated into `main`, and a verified debug APK is available as an Android
> preview. Use `main` for the current source and build commands. The default APK
> supports local commands and device speech; a cloud AI endpoint and the trained
> Nimmy wake classifier are not included. Physical-device acceptance is pending.

## Current Android build

| Item | Recorded result |
| --- | --- |
| App | Nimmy **1.1.0**, build **2** |
| Android | Minimum API **24**; target API **36** |
| Package | `ai.nimmy.nimmy` |
| Distribution | Debug APK; approximately **258 MB** |
| Integrity | Android v2 signature and package metadata verified |
| Acceptance | Physical-device and live-provider testing pending |

**[Download NIMMY-1.1.0-Android-debug.apk](https://github.com/Mannish2323/Nimmy/releases/download/v1.1.0-preview.1/NIMMY-1.1.0-Android-debug.apk)**

The [Android preview release](https://github.com/Mannish2323/Nimmy/releases/tag/v1.1.0-preview.1)
contains the inspected APK, [checksums](https://github.com/Mannish2323/Nimmy/releases/download/v1.1.0-preview.1/SHA256SUMS)
and [build provenance](https://github.com/Mannish2323/Nimmy/releases/download/v1.1.0-preview.1/PROVENANCE.json).
This download is a release asset and does not depend on the original Actions
artifact's seven-day retention. See the
[inspection report](https://github.com/Mannish2323/Nimmy/blob/main/docs/evidence/2026-12-10-apk/README.md)
for package and signature evidence.

APK SHA-256:

```text
22bfb0f7cab64b5ec25c385f04f5ba51b69ed93b92eda1acce31b71d8ebc92cc
```

This is a debug-signed development preview. Owner-controlled release signing and
release acceptance remain open. Android requires the same signing key for an
in-place update; preserve personal data before changing installations if a future
build uses a different key.

### Interface preview

<img src="https://raw.githubusercontent.com/Mannish2323/Nimmy/31201c21182c158afda25e8b160f5281b59f9e80/docs/evidence/2026-12-10-preview/nimmy-voice-idle-actual.png" alt="Nimmy Voice screen with its aqua microdroplet orb and manual voice controls" width="300">

Actual Flutter widgets rendered in an isolated test fixture. This is a UI
capture, not a physical-device test.
[Capture conditions](https://github.com/Mannish2323/Nimmy/blob/main/docs/evidence/2026-12-10-preview/README.md).

## What is included

| Area | Implemented behavior |
| --- | --- |
| Voice and Hydro Bubble | Explicit tap-to-talk, text fallback, spoken replies, cancellation, touch deformation, relative speech-input activity and reduced motion. |
| Personal workspace | Local tasks, projects, goals, habits, notes, memories, reminders and activity records. |
| Owner access | Android credential/strong-biometric gate, separate encrypted owner vaults and invalidation of old account sessions. |
| Reviewed actions | Fifteen typed mobile action contracts, argument-bound approvals and backend checks for stale, changed or repeated requests. |
| Daily utilities | Distinct reminder-save and scheduling outcomes; foreground recording with an elapsed timer and playback controls. |
| Optional AI backend | FastAPI model adapters, authenticated context, controlled proposals, transactional backend execution and nonexecuting receipts for local actions. |

The [implementation report](https://github.com/Mannish2323/Nimmy/blob/main/docs/evidence/2026-12-10-master-build.md)
links source, tests and known boundaries. Software checks do not establish phone
microphone behavior, notification delivery or completion of a whole product phase.

## Build and run

### 1. Check out the active Android source

```bash
git clone --branch main https://github.com/Mannish2323/Nimmy.git
cd Nimmy/apps/mobile
```

Use **Flutter 3.47.2 / Dart 3.13.2**, **Java 17**, and the Android SDK components
pinned in the [primary Android workflow](https://github.com/Mannish2323/Nimmy/blob/main/.github/workflows/android-primary.yml).
A device or emulator must have a PIN, pattern or password configured for owner
unlock. Detailed platform setup is in the
[mobile guide](https://github.com/Mannish2323/Nimmy/blob/main/apps/mobile/README.md).

### 2. Resolve, verify and build

```bash
flutter --suppress-analytics pub get --enforce-lockfile
flutter --suppress-analytics analyze --no-pub
flutter --suppress-analytics test --no-pub
flutter --suppress-analytics build apk --debug --no-pub
flutter run
```

The APK is written to `build/app/outputs/flutter-apk/app-debug.apk` inside
`apps/mobile`. Release builds require the owner's signing configuration; they do
not fall back to the debug key.

### 3. Try a local command

Unlock Nimmy, open **Voice**, then type or explicitly start the microphone:

- “Remind me in 30 minutes to call Rahul.”
- “Nimmy, remember this: I prefer a minimal dashboard.”

Review the interpreted action and confirm, edit or cancel. Device speech can use
the installed Android recognizer's network service; offline recognition depends
on the device and language. Saving a reminder and scheduling its notification
are separate outcomes, so inspect any scheduling warning.

## Connect an AI backend

The standard build has an **empty `NIMMY_AI_BASE_URL`**. General cloud answers
require a supported model service, an authenticated backend and a rebuilt app.
There is no backend-URL editor in Settings, and a server `.env` does not configure
an installed APK.

From `apps/mobile`, supply public client configuration at build time:

```bash
flutter build apk --debug \
  --dart-define=NIMMY_AI_BASE_URL=https://nimmy.example.com \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_KEY
```

Use the reachable HTTPS backend origin without `/api/v1`. For the implemented
mobile sign-in flow, configure the backend for the same Supabase project and open
**Settings → account card → Sign In**. Its access token supplies Bearer
authentication. If `NIMMY_OWNER_SUBJECTS` is configured, that subject must be
allowed. Signing in does not enable cloud record synchronization.

| Client define | Default |
| --- | --- |
| `NIMMY_AI_BASE_URL` | Empty; optional AI client disabled |
| `SUPABASE_URL`, `SUPABASE_ANON_KEY` | Empty; optional account authentication |
| `NIMMY_TIMEZONE` | `Asia/Kolkata` |
| `NIMMY_VOICE_TRANSPORT` | `device`; `livekit` requires deployed services |

Keep model-provider, service-role, JWT signing and LiveKit secrets on the server.
The Supabase anon key is public client configuration. Follow the
[API setup and authentication contract](https://github.com/Mannish2323/Nimmy/blob/main/docs/API.md#setup-and-authentication)
and [environment template](https://github.com/Mannish2323/Nimmy/blob/main/.env.example).
Provider configuration still needs a live verification pass; review the recorded
[model lifecycle finding](https://github.com/Mannish2323/Nimmy/blob/main/docs/RESEARCH_NOTES.md#9-model-lifecycle)
before enabling the legacy Gemini default.

## Verification record

The preview APK was built from
[`6b1d788`](https://github.com/Mannish2323/Nimmy/commit/6b1d788fc61dfadbe6552ec74fdee4aa8afbe8f0).
The checks below describe that inspected build and its source. The recorded
application, backend and web trees are listed in the
[source manifest](https://github.com/Mannish2323/Nimmy/blob/main/docs/evidence/2026-12-10-build-source-manifest.json).
Subsequent CI, delivery and documentation changes preserve those runtime trees;
the [release provenance](https://github.com/Mannish2323/Nimmy/releases/download/v1.1.0-preview.1/PROVENANCE.json)
records the original build and the separate publishing commit. The publisher
requires their mobile source trees to match before releasing the APK.

| Check | Observed result |
| --- | --- |
| Flutter analyzer | No issues |
| Mobile regression suite | **260 passed** |
| Backend suite | **157 passed**; existing warnings documented |
| Web Node suite | **13 passed** |
| Android Gradle packaging | Debug APK produced |
| Downloaded artifact inspection | Manifest, version and signature passed |

[Raw evidence and scope](https://github.com/Mannish2323/Nimmy/blob/main/docs/evidence/2026-12-10-master-build.md)
· [Successful Android run](https://github.com/Mannish2323/Nimmy/actions/runs/48503124693)
· [Successful repository CI](https://github.com/Mannish2323/Nimmy/actions/runs/48503124697)

Backend provider tests use mocks. Physical Android, live model/login and Supabase
RLS checks are not established by these results. An old successful run is not
proof for a later source revision; use the
[current Actions results](https://github.com/Mannish2323/Nimmy/actions)
to inspect subsequent commits. The [GitHub recovery report](docs/evidence/2026-12-10-github-recovery.md)
and [release receipt](docs/evidence/2026-12-10-release.json) record the CI fixes
and verified release assets.

Android packaging previously hit Maven Central HTTP 429 while downloading
Kotlin dependencies. CI now preserves each attempt and applies a bounded retry
only to that dependency-download failure. Analyzer, test and compiler failures
continue to fail the job. Historical failed runs remain available alongside the
successful verification record.

## Repository structure

| Path | Responsibility |
| --- | --- |
| `apps/mobile/` | Primary Flutter app and Kotlin Android services |
| `services/ai-brain/` | FastAPI reasoning, action contracts and SQLite persistence |
| `services/voice-agent/` | Optional LiveKit voice-agent integration |
| `apps/web/` | Next.js control center |
| `database/migrations/` | Supabase schema and RLS definitions |
| `docs/` | Product contracts, roadmap, privacy, status and evidence |
| `releases/` | Reviewed APK selection and preview distribution |

The primary Android runtime is `apps/mobile`; separate native experiments and
Go/Rust/C++ services do not supply its default functionality. See the
[architecture guide](https://github.com/Mannish2323/Nimmy/blob/main/docs/ARCHITECTURE.md).

## Remaining work and privacy

- **Wake activation:** the trained `wakeword/nimmy.onnx` classifier is missing.
  Use manual mic or text; always-available “Nimmy” detection is not enabled.
- **Safe sync:** cloud repository synchronization remains paused until durable
  queued writes, conflict handling and deletion replay are verified. Receipts do
  not upload business records or provide an offline outbox.
- **Recordings and data controls:** raw audio is outside the encrypted Hive
  vaults. Background transcription, retention and complete export/restore/delete
  workflows remain open. The UI lock does not claim biometric-bound encryption.
- **Real-device acceptance:** permissions, audio interruptions, reminders,
  overlays, battery behavior and release updates need physical testing.
- **Advanced workflows:** durable automation execution, supported external
  integrations and the remaining master-prompt modules need their own evidence.

The [42-item checklist](https://github.com/Mannish2323/Nimmy/blob/main/docs/FEATURE_CHECKLIST.md)
and [implementation status](https://github.com/Mannish2323/Nimmy/blob/main/docs/IMPLEMENTATION_STATUS.md)
track the remaining work. Read the
[privacy boundaries](https://github.com/Mannish2323/Nimmy/blob/main/docs/PRIVACY.md)
before using personal data.

## Development workflow

`main` is the source for the integrated Android preview. The existing
`codex/nimmy-foundation-roadmap` branch is retained for continued development;
keep it aligned with `main` before starting another change and publish reviewed
work through a pull request. Pushing a development branch does not update the
repository's default branch automatically.

PRs [#1](https://github.com/Mannish2323/Nimmy/pull/1),
[#2](https://github.com/Mannish2323/Nimmy/pull/2) and
[#3](https://github.com/Mannish2323/Nimmy/pull/3) are merged.
The rollback [PR #4](https://github.com/Mannish2323/Nimmy/pull/4) is closed without
merging; its branch and history are preserved.

The [branch and push guide](docs/BRANCH_WORKFLOW.md) records the branch inventory,
merge status and commands for checking where updates are going. Project-wide
implementation rules are maintained in
[AGENTS.md](https://github.com/Mannish2323/Nimmy/blob/main/AGENTS.md).
