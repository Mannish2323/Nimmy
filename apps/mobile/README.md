# Nimmy mobile

Primary Android-first Flutter client for the personal Nimmy assistant. This is
the app under development; `apps/android-native` is a separate experiment and
does not supply capabilities to this runtime.

The Android 1.4.0 build opens on Jelly Home. Press and drag the Three.js mesh to deform it. Use **Home → “Hey Nimmy”** to enable the visible hands-free service. See [the hands-free guide](../../docs/evidence/2026-12-20-hands-free.md) for offline language packs, APK inspection and pending phone trials.

Use **Talk to Nimmy** for a single
device voice request or the keyboard button for silent chat. Open **Companion**
to reach Bubble Studio and the Purple 3D viewer. Short questions can run on
the phone without an AI service key. The AI has no access to the tool registry.
Supported commands use the existing review flow or open Android's dialer,
SMS draft, browser or app launcher.

See [Android 1.3.0 verification](../../docs/evidence/2026-12-19-jelly-android.md)
for scope, APK integrity, test results and pending physical phone checks.

## Run locally

Use the Flutter version pinned by the [primary Android workflow](../../.github/workflows/android-primary.yml),
a Java 17 Android toolchain, and the platform/build tools selected by the
checked-in Gradle configuration. The verification toolchain is Flutter 3.47.2 /
Dart 3.13.2, and the current compile platform is Android 37.0. Inspect your own
installation with `flutter doctor -v`.

The Android build needs Python 3. The first build downloads the pinned
[Qwen3 0.6B conversion](https://huggingface.co/litert-community/Qwen3-0.6B/tree/e6bb3e4a1eb3f663153f0c1c12b735d64be657a7).
For a cached build set `NIMMY_LOCAL_MODEL_FILE` to the matching
`Qwen3-0.6B_dynamic_wi4b32_afp32.litertlm`. Both paths check size and SHA-256.
The ARM64 APK includes the model. First use extracts it into private storage.
Allow additional space for model and runtime caches.

From `apps/mobile`, with Flutter on `PATH`:

```sh
flutter --suppress-analytics pub get --enforce-lockfile
flutter --suppress-analytics analyze --no-pub
flutter --suppress-analytics test --no-pub
flutter --suppress-analytics build apk --debug --no-pub --target-platform android-arm64 --split-per-abi
flutter run
```

For an SDK at the repository's `flutter/` directory, the existing PowerShell form
is also valid:

```powershell
..\..\flutter\bin\flutter.bat pub get --enforce-lockfile
..\..\flutter\bin\flutter.bat analyze --no-pub
..\..\flutter\bin\flutter.bat test --no-pub
```

Use a device/emulator with a PIN, pattern or password configured. There is no
developer unlock bypass. Do not clear data to bypass vault/key errors; those
errors protect existing records.

Release signing requires owner-controlled `NIMMY_KEYSTORE_PATH`,
`NIMMY_KEYSTORE_PASSWORD`, `NIMMY_KEY_ALIAS` and `NIMMY_KEY_PASSWORD` environment
values. A release deliberately fails when signing configuration is absent; it
does not silently use the debug key. Keep signing material outside the repo.

## First-use flow

1. Open Nimmy on an unlocked phone. If you enabled app lock, complete the owner check.
2. Open Voice, or tap the floating Hydro Bubble for its quick sheet.
3. Type or explicitly start the mic. Parser examples include `Remember that I
   prefer jasmine tea`, `Remind me in 10 minutes to stretch`, and `Schedule a
   meeting tomorrow at 5 PM`.
4. Review the proposed action and interpreted arguments. Confirm, edit or cancel.
   The visible review also offers an explicit microphone for short `yes` / `no`
   / `haan` / `nahi` decisions. It listens only after being tapped; replaced or
   edited proposals do not inherit earlier approval.
5. Inspect the persisted outcome and activity record. Saving a reminder and
   scheduling its notification are different outcomes; inspect any scheduling
   warning. Failed spoken replies do not undo saved records.

Cancel discards capture and rejects late recognition. Pending startup/cleanup
keeps the audio lease reserved. Text remains a fallback; a failed cleanup is
reported rather than opening another microphone session. See the [voice guide](../../docs/VOICE.md).

## Voice and network configuration

Default `NIMMY_VOICE_TRANSPORT=device` uses the installed Android recognizer
through `speech_to_text` and native TextToSpeech. **No AI backend URL is
configured by default.** A saved personal connection takes priority over the
bundled local model. On this build, removing it in Settings restores local chat.
The small model can give incorrect answers, especially in Hindi. Device
recognition does not guarantee offline speech: engine, locale support and
network behavior require a phone test.

| Compile-time define | Default / meaning |
| --- | --- |
| `NIMMY_TIMEZONE` | `Asia/Kolkata` |
| `NIMMY_AI_BASE_URL` | Empty; configure explicitly for the AI API |
| `SUPABASE_URL`, `SUPABASE_ANON_KEY` | Empty; optional account authentication |
| `NIMMY_VOICE_TRANSPORT` | `device`; `livekit` needs deployed cloud services |

Pass optional values using `--dart-define=NAME=value`. A repository `.env` is not
automatically loaded into `AppConfig`. Never compile LiveKit secrets,
service-role keys, provider secrets or signing passwords into the app. Server
setup is retained in the [voice guide](../../docs/VOICE.md) and
[voice-agent README](../../services/voice-agent/README.md). Setup flags do not
prove live provider, login or language-quality results.

## Hydro Bubble and Studio

The default voice companion uses the Purple model portrait. The optional
`droplets` style is a translucent sphere of separate water droplets with
transparent gaps, depth and touch spring-back. Voice and the quick sheet use
available sound-level callbacks normalized relative to that capture. Without a
sample, animation indicates activity only. Playback amplitude is not invented;
the outer bubble has no shared meter feed.

Tap for the quick sheet, double tap for Voice, long press for Studio, or drag to
the bin and use Restore. Studio previews are visual only and do not alter live
command state or open a microphone. Size, tint, speed, breathing, touch following,
haptics and optional edge snapping remain configurable. `companion` explicitly
opts into saved eyes/hats/expressions; these controls are hidden for droplets.
Reduced motion, battery-saver animation, disabled tickers and app backgrounding
pause continuous orb work. No phone smoothness, frame-rate or power measurement
is implied.

## Private data and wake consent

Private content is hidden at process start and after backgrounding. Android 11+
uses biometric/device-credential verification; earlier supported versions use
device credentials. This gate does not claim the database key is biometric-bound.

Encrypted Hive boxes use separate owner namespaces with secure-storage keys.
Legacy device data stays with the local profile; signing in does not assign or
upload it to a cloud account. Session changes invalidate old work and reopen the
correct vault. Key loss or migration conflicts surface rather than creating an
empty replacement vault.

**Cloud repository sync is deliberately blocked** until durable pending writes,
conflict/version checks and deletion replay exist. Authentication does not turn
it on. Configured AI calls, execution receipts, authentication and cloud voice
can still use the network; this gate is not an all-traffic offline switch.

Version **1.2.0 (build 3)** includes the experimental trained Nimmy/Hey Nimmy
classifier and fixes the startup `OwnerLockService` provider assertion. Wake
requires explicit Settings opt-in, persisted per owner. Restoring consent does
not start capture. Keep the app open and unlocked, enable **Say “Nimmy”**, then
say **Hey Nimmy**, wait for Voice to show **Listening**, and speak the command.
The coordinator waits for actual wake-microphone release before command capture.
Notification Stop revokes the run; lock/background events suspend it.

The [model contract](android/app/src/main/assets/wakeword/README.md) and
[training/evaluation report](../../docs/WAKE_WORD_MODEL.md) document the model
and limits. Wake inference is local; command speech may use the phone provider's
internet service. Manual mic/text remain available. No wake-triggered cloud
voice, boot/lock-screen activation or speaker authentication is claimed.

Current host checks pass 281 Flutter tests and the analyzer. See the
[evidence index](../../docs/evidence/2026-12-10-wake-model/README.md) for exact
commands, the 47 native/model checks and CI/build records. These software checks
do not establish physical wake, live login, microphone handoff, notification
delivery, battery behavior or production release acceptance.
