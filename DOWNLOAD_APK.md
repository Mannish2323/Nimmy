# Download Nimmy for Android

## Current development APK: Purple AI and direct Home

[Download the current APK archive](https://github.com/Mannish2323/Nimmy/actions/runs/48750371435/artifacts/16503831115)
for source **`91bceb2d82be7b7bf6b1dc3e0a49ea2d83746dac`**. Extract
`app-debug.apk` from the archive. This local-mode PR debug build includes the
user's real Purple AI model, Master Control, direct Home and the corrected
sign-up flow. It is separate from the earlier published 1.2.0 preview below.

| Check | Current PR artifact |
| --- | --- |
| APK size | **272,723,659 bytes** (about 272.7 MB) |
| Software | Clean analyzer, **436 Flutter tests**, native gates and all general/gateway workflows passed |
| Package contents | Nine companion/viewer/portrait files match source bytes, including the actual GLB |
| Signature | Hosted Android `apksigner` verified v2; downloaded APK matches CI SHA-256 |
| Build mode | **Local**; cloud AI is not configured and a live provider was not tested |
| Download expiry | **18 December 2026, 14:41:04 IST** |

APK SHA-256:

```text
9429875ffc51b3629964dd356ff48725645e8f499de1fb2ec86eb0048d06206e
```

**Keep valuable old app data.** This debug APK has a different signer from the
compared `cf63379`, 1.2.0 and 1.1 previews. A normal in-place update over those
builds is unsupported. Use a separate test device or a fresh installation that
does not discard an existing useful workspace. A verified export/restore
migration is not yet available. Physical installation remains untested.

On the current build, launch Nimmy on an unlocked foreground phone: it opens
Home directly, with no separate Nimmy password. Optional app lock defaults off;
Settings can enable it using the phone's existing verification. Open **Master
Control → Purple AI companion** or **Studio → View 3D companion**. Try rotate,
zoom, reset and Back. Fresh appearance settings default to Purple AI; a saved
classic style remains selectable in Studio. Opening the model does not start
the microphone.

For wake, explicitly enable **Settings → Say “Nimmy”**, grant requested Android
permissions and start the current listening session. Say **“Hey Nimmy”**, wait
for **Listening**, then speak the command. Device recognition, TTS, wake,
notification delivery, background/lock transitions and battery behavior still
need the [phone checklist](docs/QA_CHECKLIST.md). General AI answers need a
configured personal provider or the pending live cloud setup.

[Full source/build/download evidence](docs/evidence/2026-12-11-purple-companion/README.md)
· [Model guide](docs/PURPLE_AI_COMPANION.md)
· [Project/function guide](docs/PROJECT_OVERVIEW_HINGLISH.md)

## Earlier published preview: [NIMMY-1.2.0-Android-debug.apk](https://github.com/Mannish2323/Nimmy/releases/download/v1.2.0-preview.1/NIMMY-1.2.0-Android-debug.apk)

**Version 1.2.0, build 3** · Android **7.0 / API 24 or newer** ·
**267,643,141 bytes** (about 267.6 MB).

This inspected development preview fixes the `OwnerLockService` startup
assertion and reduces the lock-screen text. It includes a trained experimental
local wake classifier for **“Hey Nimmy”** and **“Nimmy.”** Physical-phone
installation and audio testing remain pending. General cloud AI is not
configured in this APK.

## Installing over preview 1.1.0

> **The signing certificate has changed. A normal in-place update over the old
> 1.1.0 preview is unsupported. Keep the old app installed if it contains important
> data: this preview has no verified export/restore migration.**

Only remove the old test installation if its local data is expendable. Removing
it can remove its local records. Preserve an installation containing data you
need instead of replacing it to test this preview. The
[signature comparison](docs/evidence/2026-12-10-apk-1.2.0/README.md#installing-over-the-old-preview)
records the different certificates; no physical upgrade test is claimed.

## Find the APK on GitHub

Open the [1.2.0 Android preview release](https://github.com/Mannish2323/Nimmy/releases/tag/v1.2.0-preview.1),
expand **Assets** if needed, and choose **NIMMY-1.2.0-Android-debug.apk**.
The entries named **Source code** are source archives, not Android installers.

Use the versioned link above. This is a prerelease, so GitHub's
`/releases/latest` route does not select it. Release downloads remain available
after the original Actions artifact's retention period.

## Install and try voice activation

1. Set up a PIN, pattern or password in Android if the phone has no screen lock.
2. Download the APK and open it on the phone. Follow Android's installation
   prompts for the app that opened the file, after reading the 1.1.0 note above.
3. Open Nimmy and unlock its owner workspace using the supported Android
   credential or biometric prompt.
4. Open **Settings → Say “Nimmy”**, enable it, and allow the requested microphone
   and notification permissions. Keep Nimmy open and unlocked.
5. If the preference is already enabled but shows **Microphone off**, tap
   **Start** for this session. Wait for wake detection to become active.
6. Say **“Hey Nimmy.”** Wait for **Voice → Listening**, then say
   **“Remind me in 30 minutes to call Rahul.”**
7. Review the interpreted action and confirm, edit or cancel. Saving a reminder
   and scheduling its notification are separate outcomes; check any warning.

Say the wake phrase first and the command after **Listening** appears. Command
audio spoken during the microphone handoff is not retained. The manual
microphone button and text input remain available if wake detection misses.

Wake pauses when the app is locked or backgrounded; notification **Turn off** ends
the explicit run. A saved preference alone does not start capture after a new
app launch. Wake does not identify a speaker or unlock the phone. Android's
command speech recognizer may use the internet even though wake detection is local.

## What has been tested

The successful Android build passed **281 Flutter tests** and **47 native model
checks**. Its downloaded APK passed package/signature inspection, and all five
wake assets plus the required native runtime libraries were checked against
the recorded source and inspection evidence.

Fresh synthetic tests detected **97.0% of “Hey Nimmy”** and **87.5% of “Nimmy”**
examples. Separate public speech/environmental recordings produced **one false
event across 6.45 hours**. These are laboratory results, not a measured accuracy
for your voice or phone. Personal pronunciation, microphone handoff, battery,
music/TV and continuous household use still need testing. See the
[model evaluation and limits](docs/WAKE_WORD_MODEL.md).

The default build supports documented local commands. General cloud answers
require a separately configured AI backend and rebuilt app; downloading this
APK alone does not configure that service.

## Verify the download

- [SHA256SUMS](https://github.com/Mannish2323/Nimmy/releases/download/v1.2.0-preview.1/SHA256SUMS)
- [PROVENANCE.json](https://github.com/Mannish2323/Nimmy/releases/download/v1.2.0-preview.1/PROVENANCE.json)
- [Package, signature and model inspection](docs/evidence/2026-12-10-apk-1.2.0/README.md)
- [Successful main build, attempt 2](https://github.com/Mannish2323/Nimmy/actions/runs/48525600290/attempts/2)

APK SHA-256:

```text
f83f27c461bb36900b98b4b0821e8e498bcf19f4081b59bac0790811b50e742c
```

The package is `ai.nimmy.nimmy`. Its debug signing certificate SHA-256 is:

```text
d28e620472406006b6cb915d70850ef95de729863dac6d1e406b492b102d0b64
```

For source setup, optional backend configuration and project status, see the
[main README](README.md).
