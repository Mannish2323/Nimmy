# Android 1.4.0 • Hands-free voice and Jelly

**20 December 2026, review branch.** Software tests and a signed ARM64 profile build passed. Physical Android acceptance is open. This page covers the mobile client only.

## Start a session

1. Open **Nimmy Voice** on an unlocked phone. This side-by-side build has its own workspace. Stop the previous listener if it is running.
2. On Home, enable **“Hey Nimmy”**, select Hindi or Indian English and grant microphone and notification access. Wait for the listening status. Use an installed offline TTS voice in the chosen language and turn up media volume.
3. Say **Hey Nimmy**. Wait for the beep, then ask **“कितने बजे हैं?”** or **“What time is it?”** The phrase and question are separate. The first recorder releases the mic before the command recorder starts.
4. Leave the app or lock the phone with the notification still present. The public path can answer time, date, battery or a general question. It cannot unlock, open activities, access private context, invoke tools or confirm actions. Anyone nearby may trigger an audible reply. Reopen and unlock for private commands.
5. Use **Turn off** in the Android notification or switch off on Home. The app has no boot listener for microphone capture. Re-enable after a reboot, force-stop or service termination.

**Settings → Say “Nimmy”** retains its original foreground scope when enabled from Settings. Existing saved preferences cannot grant background capture. A separately selected hands-free session runs a visible microphone foreground service. Removing a notification permission or the microphone permission stops the service. Off-screen wake reliability, device thermal behavior and standby consumption depend on the phone.

## How it works

- The local ONNX detector processes 16 kHz PCM. An optional private classifier compares the centered 16 by 96 embedding window with two unit centroids. The existing model operating threshold is unchanged. A private template match at cosine similarity 0.76 can also trigger a wake. This is phrase matching, never authentication.
- No owner data ships in the repository. The local Java fitting tool consumes ten trimmed, consented PCM files and writes two normalized templates. Keep training inputs, learned weights and any personalized APK private. Default builds lack the private template. Only the explicitly configured profile source set can package it.
- The Android microphone service preloads the selected Vosk speech pack. A foreground private command requires the original owner admission, an acknowledged pause and a current generation. Lock cancels that capture. A background turn has a separate local path with no transcript delivery to Dart. Successful public turns and command timeouts return to the detector. Android provides the offline spoken voice.
- The public question path uses a fresh on-device Qwen conversation with tools disabled and no history. Time, date and charge come from the phone. No provider credentials are required. Recognition and generated answers can be wrong. Manual Talk still uses the existing Android speech path.
- Home and Voice use an offline Three.js mesh with surface displacement, touch dents, spring recovery and state-dependent expression. The face is shaded on the surface. The WebView receives render state and normalized levels only. It cannot request microphone access or load external resources. A drawn interactive fallback covers unavailable WebGL. The separate Purple viewer remains available under Companion.
- Three.js 0.186.0 and the two Vosk archives are pinned by SHA-256 at build time. Source files and notices travel with the APK. No runtime model download is required. See [Vosk models](https://alphacephei.com/vosk/models), [Android foreground services](https://developer.android.com/develop/background-work/services/fgs/service-types) and [start restrictions](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start).

## Recheck

Use JDK 17, the repository Flutter toolchain and Android SDK 37.0. The tested toolchain used Flutter 3.47.2, Dart 3.13.2, Gradle 9.3.1 and NDK 28.2.13676358. Run from the repository root.

```sh
bash scripts/verify_device_voice_commands.sh
python3 scripts/test_build_cloud_apk.py -v
cd apps/mobile
flutter --suppress-analytics pub get --enforce-lockfile
flutter --suppress-analytics analyze --no-pub
flutter --suppress-analytics test --no-pub --reporter expanded --concurrency=3
python3 android/tools/verify_wake_runtime.py --cache "$HOME/.cache/nimmy-wake"
python3 android/tools/verify_owner_access.py
python3 android/tools/verify_reminder_authority.py
python3 android/tools/verify_companion_assets.py
NIMMY_PREVIEW=true flutter --suppress-analytics build apk --no-pub --profile --target-platform android-arm64 --split-per-abi
apk=build/app/outputs/flutter-apk/app-arm64-v8a-profile.apk
apksigner verify --verbose --print-certs "$apk"
zipalign -c -P 16 4 "$apk"
aapt dump badging "$apk"
```

The build reads the local archive cache from NIMMY_ASSET_CACHE if configured. A first build otherwise fetches pinned files. For a private build, pass an absolute path to the output of tools/wakeword/FitPersonalWake.java in NIMMY_PRIVATE_PROFILE with NIMMY_PREVIEW=true. The fit uses the production ONNX pipeline and the host verifier's pinned JVM dependencies. An ordinary rebuild will differ in signing key and private assets. The reviewed APK used the Android debug certificate and profile mode. It is a private test artifact, excluded from releases and Git.

## Observed results

| Check | Output |
| --- | --- |
| Flutter analysis | No issues found! |
| Flutter tests, isolated Linux host cache | 00:44 +466: All tests passed! |
| Wake runtime with JVM ONNX | PASS 72 native host checks including real ONNX streaming parity. |
| Owner admission | 8 cases, 62 assertions passed |
| Reminder authority | PASS 16 reminder authority cases, 150 assertions |
| WebView asset allowlist | PASS 8 fixed assets, 184 assertions |
| Kotlin phone grammar compiled on JVM | 63 checks passed |
| Cloud APK configuration | Ran 10 tests, OK |
| Flutter profile packaging | Built app-arm64-v8a-profile.apk (494.1 MB) |
| APK inspection | Package ai.nimmy.nimmy.handsfree, version 1.4.0 (2005), min SDK 24, target 36, ARM64, one valid v2 signer, ZIP CRC and alignment passed |
| APK contents | Verified 14 files per speech pack, Qwen SHA-256, wake assets, optional template bytes, Jelly code, both Three.js modules, eight ARM64 libraries and new DEX classes. No raw training clips. |
| Scripted Chromium WebGL 2 with SwiftShader | Ready, press/drag and four state renders inspected, stable while inactive, canvas released on dispose. Narrow touch layout fit at 320 px. |
| Speech pack host smoke | Both models loaded and produced empty text on silence. Only one of four synthetic English speakers transcribed a clock question exactly. These are diagnostic samples. |

Flutter tests used the same app source and Linux LiveKit FFI binary. The APK used the ARM64 FFI binary. The command grammar check used the Gradle Kotlin compiler directly. A host pass does not verify the Android microphone, TTS, WebView, notification or the full service lifecycle.

## Required phone acceptance

- [ ] Cold start with denied permissions, approve from Home, check the notification, verify cancellation from Home and notification.
- [ ] Test the beep, recognized command, answer and next wake with Home visible, Home backgrounded, screen off and secure keyguard shown. Include long idle intervals, airplane mode, incoming audio, battery saver and permission revocation.
- [ ] Verify no display unlock, stale transcript, chat history, reminder or action leaks onto the public path. Stop during recognition and speech. Reopen and check a fresh foreground command.
- [ ] Measure at least 90 detections in 100 fresh intended owner attempts and at most one false activation in eight hours of unrelated speech, television and everyday noise. Exclude all training material and its variants. Historical v3 benchmarks do not measure the personalized detector.
- [ ] Inspect frame pacing, reduced motion, language support, missing voice packs, response time, memory and battery drain on the intended phone.
