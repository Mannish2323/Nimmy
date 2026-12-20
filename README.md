# Nimmy

**A personal Android assistant with voice commands, a private workspace and actions you review.**

## Android 1.4.0 • 20 December 2026

Press and drag the live **Three.js Jelly** on Home or Voice. Jelly touch changes its shape. Use **Talk to Nimmy** for a manual voice command.

For hands-free use, open **Home → “Hey Nimmy”** on an unlocked phone, select Hindi or Indian English and allow microphone and notifications. Wait for listening, say **Hey Nimmy**, then speak after the beep. A visible Android service keeps the wake session active in the background. The screen-off path uses local speech recognition, public phone facts and isolated on-device questions. Private actions still require the unlocked app. Use **Turn off** in the mic notification to end the session.

See [setup, offline assets, verification and phone checks](docs/evidence/2026-12-20-hands-free.md). A signed ARM64 profile APK was verified. Physical lock-screen acceptance is pending. Personalized builds and voice weights stay private.

## Previous development review • 11 December 2026

**Purple AI companion:** the supplied character is integrated as a real 3D model
on the web and in an offline Android viewer, with matching portraits for small
controls. Open **Master Control → Purple AI companion** or **Studio → View 3D
companion**. See the [model and runtime guide](docs/PURPLE_AI_COMPANION.md) and
[current model verification](docs/evidence/2026-12-11-purple-companion/README.md).
The [current PR APK](https://github.com/Mannish2323/Nimmy/actions/runs/48750371435/artifacts/16503831115)
contains this model, direct Home and the corrected sign-up flow.

Start with the [Hinglish practical project guide](docs/PROJECT_OVERVIEW_HINGLISH.md)
for what Nimmy does, how it works, the function dictionary and remaining work.
The [project guide and function dictionary](docs/PROJECT_GUIDE.md) maps the
existing applications, data flow and controls. The [project audit](docs/PROJECT_AUDIT_2026-12-11.md)
records the upgrade work, verification and remaining integration gates on
[PR #8](https://github.com/Mannish2323/Nimmy/pull/8), including the new
[Master Control](docs/MASTER_CONTROL.md). The downloaded 1.2.0 preview below is
an earlier build; it does not automatically include PR changes.

The current code at `91bceb2` passed **436 Flutter tests**, clean analysis,
native checks and the debug APK build. Web tests, 12 actual browser checks,
the offline viewer and all general/gateway workflow jobs passed. The downloaded
**272,723,659-byte** APK matches the CI digest and all nine packaged companion
files match source. Hosted `apksigner` verified its v2 signature. See
[final evidence and APK hash](docs/evidence/2026-12-11-purple-companion/README.md).

This is a **local-mode PR debug artifact**, expiring **18 December 2026 at
14:41:04 IST**. Live-provider and physical-phone acceptance remain open.
Its signing certificate differs from the compared older previews, so a normal
in-place update over those builds is unsupported. Preserve an old installation
containing valuable local data; see the [current installation guidance](DOWNLOAD_APK.md).
The PR remains draft and unmerged. The earlier Master Control checkpoint is
retained in the [historical upgrade evidence](docs/evidence/2026-12-11-project-upgrade/README.md).

## Earlier published preview: [Nimmy 1.2.0 for Android](https://github.com/Mannish2323/Nimmy/releases/download/v1.2.0-preview.1/NIMMY-1.2.0-Android-debug.apk)

[Installation guide](DOWNLOAD_APK.md) · [Release and assets](https://github.com/Mannish2323/Nimmy/releases/tag/v1.2.0-preview.1) · [APK inspection](docs/evidence/2026-12-10-apk-1.2.0/README.md) · [Model report](docs/WAKE_WORD_MODEL.md)

**1.2.0 is an experimental development preview for personal testing.** It fixes
the `OwnerLockService` startup assertion, shortens the lock-screen text, and
includes an actual trained local classifier for **“Hey Nimmy”** and **“Nimmy”**.
The default APK supports documented local commands and device speech. General
cloud AI is not configured, and physical-phone acceptance is pending.

> **Already using preview 1.1.0?** This APK has a different debug signing
> certificate, so a normal in-place update over that preview is unsupported.
> Keep the old app installed if it contains important data. Only remove the old
> test installation if its local data is expendable; there is no verified
> export/restore migration. See the [installation guidance](DOWNLOAD_APK.md#installing-over-preview-110).

## Earlier published 1.2.0 package

| Item | Verified package |
| --- | --- |
| Version | **1.2.0**, build **3** |
| Android | **7.0 / API 24** or newer; target API **36** |
| Package | `ai.nimmy.nimmy` |
| Download | **267,643,141 bytes** (about 267.6 MB); universal debug APK |
| Architectures | `arm64-v8a`, `armeabi-v7a`, `x86_64` |
| Integrity | Android v2 signature verified; packaged model assets match the approved source |

The [inspection report](docs/evidence/2026-12-10-apk-1.2.0/README.md) records the
actual downloaded file, signature and bundled assets. The release also provides
[SHA256SUMS](https://github.com/Mannish2323/Nimmy/releases/download/v1.2.0-preview.1/SHA256SUMS)
and [PROVENANCE.json](https://github.com/Mannish2323/Nimmy/releases/download/v1.2.0-preview.1/PROVENANCE.json).
Release downloads remain available after the original Actions artifact expires.

APK SHA-256:

```text
f83f27c461bb36900b98b4b0821e8e498bcf19f4081b59bac0790811b50e742c
```

## Foreground-only option in Settings

Install the APK and open Nimmy on your unlocked Android phone. It enters Home
directly; there is no separate Nimmy password or repeated introductory tour.
The optional **Settings → Privacy & Data Control → App lock** is off by default.
Turning it on uses your existing phone PIN or supported biometric verification.
Changing the app-lock setting also requires phone-owner verification.

1. Open **Settings → Say “Nimmy”** and enable it. Allow the requested microphone
   and notification permissions. Keep Nimmy open and the owner workspace unlocked.
2. If the preference is already enabled but shows **Microphone off**, press
   **Start** for this session. Restoring a saved preference does not start capture.
3. Wait for wake detection to become active, then say **“Hey Nimmy.”**
4. Wait until **Voice** shows **Listening**, then give a command, such as
   **“Remind me in 30 minutes to call Rahul.”**
5. Review the interpreted action and confirm, edit or cancel it. Check any
   scheduling warning separately from the saved reminder.

Speak the wake phrase and command separately: command audio spoken during the
microphone handoff is not retained. The microphone button and text input remain
available. Android's command speech recognizer may use the internet even though
the wake classifier runs locally.

This Settings mode pauses on lock or background. Choose hands-free on Home to continue with the screen off. The wake phrase grants no identity or unlock authority.
See the [voice/model behavior and limits](docs/WAKE_WORD_MODEL.md).

## Model evaluation

The bundled model is `nimmy-experimental-20261210-v3`. Its weights and operating
threshold were frozen before the fresh evaluation documented in the
[model report](docs/WAKE_WORD_MODEL.md) and [raw results](docs/evidence/2026-12-10-wake-model/v3-evaluation.json).

| Evaluation | Observed result |
| --- | --- |
| Fresh synthetic “Hey Nimmy” examples | **388 / 400 detected — 97.0%** |
| Fresh synthetic “Nimmy” examples | **350 / 400 detected — 87.5%** |
| Fresh synthetic similar-sounding phrases | **22 / 1,600 false activations — 1.375%** |
| Separate public speech/environmental recordings | **1 false event across 6.45 hours** |

These results do not establish your pronunciation accuracy or a household
false-activation rate. Personal voice, phone microphone handoff, latency,
battery, music/TV and continuous real-device behavior still need testing.
The earlier rejected model and its failed evaluation remain in the
[evidence record](docs/evidence/2026-12-10-wake-model/README.md).

## Interface and workspace

The Hydro Bubble is a responsive sphere of individual aqua droplets. Voice and
text share a local command-and-review flow for supported notes, memories,
tasks and reminders. Owner access uses Android authentication with separate
local owner vaults. The [implementation report](docs/evidence/2026-12-10-master-build.md)
documents the wider foundation and its remaining boundaries.

<img src="https://raw.githubusercontent.com/Mannish2323/Nimmy/31201c21182c158afda25e8b160f5281b59f9e80/docs/evidence/2026-12-10-preview/nimmy-voice-idle-actual.png" alt="Nimmy Voice interface with its aqua microdroplet orb and manual voice controls" width="300">

Actual Flutter widgets rendered in an isolated test fixture.
[Capture conditions](docs/evidence/2026-12-10-preview/README.md) describe its scope.

## Build from source

The primary Android app is **`apps/mobile`** on **`main`**. Use **Flutter 3.47.2 /
Dart 3.13.2**, **Java 17**, Python 3.12, and the Android SDK components in the
[primary Android workflow](.github/workflows/android-primary.yml). See the
[mobile setup guide](apps/mobile/README.md) for platform and signing details.

```bash
git clone --branch main https://github.com/Mannish2323/Nimmy.git
cd Nimmy/apps/mobile
flutter --suppress-analytics pub get --enforce-lockfile
flutter --suppress-analytics analyze --no-pub
python3 android/tools/verify_wake_runtime.py
flutter --suppress-analytics test --no-pub
flutter --suppress-analytics build apk --debug --no-pub
flutter run
```

The APK is written to `build/app/outputs/flutter-apk/app-debug.apk` inside
`apps/mobile`. Native verification downloads checksum-pinned public Maven
dependencies and runs actual CPU ONNX inference. A device or emulator needs an
Android screen lock configured. Release builds require owner-controlled signing;
stable signing remains a release-readiness task.

### Optional cloud AI

The standard APK has an empty `NIMMY_AI_BASE_URL`. General cloud answers require
a deployed, authenticated AI backend and a rebuilt app. There is no backend-URL
editor in Settings, and a server `.env` does not configure an installed APK.

Follow the [API setup and authentication contract](docs/API.md#setup-and-authentication)
and [environment template](.env.example). Supply public client configuration
with `--dart-define`; keep provider keys, service-role credentials and signing
secrets outside the client. Account sign-in does not enable cloud record sync.
Live provider and login acceptance remain separate work.

## Verification and provenance

This APK was built from
[`d4d300e`](https://github.com/Mannish2323/Nimmy/commit/d4d300ef68deeffec196400da7e8c10abbf8a5b9),
the merge of [PR #5](https://github.com/Mannish2323/Nimmy/pull/5), in the successful
[main-branch Android run, attempt 2](https://github.com/Mannish2323/Nimmy/actions/runs/48525600290/attempts/2).
The publisher requires the publishing commit to retain that exact mobile tree.

| Check | Recorded result | Evidence |
| --- | --- | --- |
| Flutter analyzer | No issues | [Output](docs/evidence/2026-12-10-apk-1.2.0/analyze.txt) |
| Mobile regression tests | **281 passed** | [Output](docs/evidence/2026-12-10-apk-1.2.0/tests.txt) |
| Native model/audio frontend checks | **47 passed**, including real ONNX parity | [Output](docs/evidence/2026-12-10-apk-1.2.0/wake-native-tests.txt) |
| Android build and downloaded APK | Package, signature, five wake assets and six native libraries verified | [Inspection](docs/evidence/2026-12-10-apk-1.2.0/README.md) |
| Release publisher validation | **13 passed** with the actual artifact ZIP | [Output](docs/evidence/2026-12-10-apk-1.2.0/publisher-tests.txt) |

The first main-build attempt hit Maven HTTP 429 during a test-dependency download.
A retry of the same source passed; [both outcomes](docs/evidence/2026-12-10-apk-1.2.0/README.md#exact-build-provenance)
are retained. These checks establish software and package results, not a phone
installation or a production release. The [owner-startup regression](docs/evidence/2026-12-10-wake-model/README.md)
records the reproduced assertion and its fix.

## Project direction

`apps/mobile/` is the Android runtime. `services/ai-brain/` and
`services/voice-agent/` provide optional backend integrations; `apps/web/` is the
web control center. Training and evaluation live in `tools/wakeword/`.

Physical Android testing, stable signing, complete export/restore, recording
retention and advanced automation remain open. Cloud repository sync is paused
pending durable queued writes and conflict/deletion handling. Raw recordings
have different storage boundaries from encrypted owner vaults; read the
[privacy guide](docs/PRIVACY.md) before adding personal data.

Use the [feature checklist](docs/FEATURE_CHECKLIST.md),
[implementation status](docs/IMPLEMENTATION_STATUS.md) and
[architecture guide](docs/ARCHITECTURE.md) for detailed scope. Start development
from current `main` and submit changes through a pull request. The
[branch workflow](docs/BRANCH_WORKFLOW.md) explains branches and pushes;
[AGENTS.md](AGENTS.md) contains project implementation rules.
