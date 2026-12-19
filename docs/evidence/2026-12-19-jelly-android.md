# Nimmy 1.3.0 Android review

**IN_PROGRESS** · 19 December 2026 · ARM64 debug · Physical phone checks pending

The branch starts at `aecede4b08b1dce8a83f5b0a13fd796f0b2381b0`. It brings selected mobile phone command and streaming client changes over from `667a991fb61dde0700c0ffe2f08af67e49e01f85`. It keeps the owner gate, consent checks, direct Home route and bundled Purple companion. No backend, database schema, CI workflow, signing configuration or deployment was changed.

## Using this build

- Tap the jelly or **Talk to Nimmy** to open a single device microphone session. Grant the Android microphone permission when asked. The keyboard button opens text mode. Enter a short question such as “Which planet is known as the red planet?” and follow it with “What color is it?”
- Voice requests use the installed recognizer and text-to-speech service. The phone may use a network service for speech. Choose English, Hindi or Hinglish under Settings. The model is small. It produced a wrong Hindi geography answer during evaluation. Check important facts independently.
- The local model loads on the first question. Allow space beyond the APK for a 329 MiB private model copy and the runtime cache. The desktop CPU run generated a further 324 MiB cache. Android memory, cache size and speed depend on the phone.
- A saved personal provider takes priority. A fresh install has no keys, paid voice agent or cloud endpoint. Remove a saved connection in Settings to return to local chat on this build. A separately configured cloud build uses its selected gateway.
- Open **Companion** for the 3D viewer or Bubble Studio. The Home character is drawn in Flutter with touch deformation. The existing viewer renders the GLB.
- A matching local command can request a reminder or memory review. Phone commands can open a dialer, SMS draft, search page or app. Make the call or send the message yourself in Android. The language model cannot execute actions.

## Code and boundaries

| Area | Source under apps/mobile | Verification |
|---|---|---|
| Jelly and Talk | [Dashboard](../../apps/mobile/lib/features/dashboard/dashboard_screen.dart), [painter](../../apps/mobile/lib/features/dashboard/jelly_hero.dart), [voice](../../apps/mobile/lib/features/voice/voice_screen.dart) | Widget tests cover narrow layout, reduced motion, folded controls, one-time launch, partial/final transcript, typing and playback |
| Request handling | [Controller](../../apps/mobile/lib/core/state/nimmy_controller.dart), [bridge](../../apps/mobile/lib/services/ai/local_chat.dart) | The model only gets a question of up to 768 UTF-8 bytes and at most one adjacent successful local exchange of up to 384 bytes. Stop, timeout and session changes invalidate results |
| Android runtime | [LocalChatChannel](../../apps/mobile/android/app/src/main/kotlin/ai/nimmy/nimmy/LocalChatChannel.kt), [LocalTextModel](../../apps/mobile/android/app/src/main/kotlin/ai/nimmy/nimmy/LocalTextModel.kt) | Foreground owner admission, single worker, checked private extraction, CPU inference, cancellation on lock. No model tools. First use may be slow |
| Build and model | [Gradle](../../apps/mobile/android/app/build.gradle.kts), [model preparer](../../apps/mobile/android/tools/prepare_chat_model.py) | Python 3 fetches a pinned Qwen3 0.6B INT4 model or reads NIMMY_LOCAL_MODEL_FILE. Size and SHA-256 must match. A corrupt input file was rejected. The APK contains the model, notices and license |
| Tools and networking | [Device commands](../../apps/mobile/android/app/src/main/kotlin/ai/nimmy/nimmy/DeviceVoiceCommands.kt), [API client](../../apps/mobile/lib/core/network/api_client.dart) | Phone routing precedes model routing. Personal connections are optional. Streaming and provider tests use controlled transports. No live provider request or deployment |

## Build and verification

The toolchain used Flutter 3.47.2, Dart 3.13.2, JDK 17, Gradle 9.3.1, Android platform 37.0 and build-tools 36.0.0. The lockfile was enforced. This build used cached dependencies and an already downloaded model. The Android SDK platform archive was installed with its matching repository metadata. The LiveKit build hook was run with the workspace CA to download and checksum the Linux and ARM64 libraries. Each target used its own prebuilt library. The Flutter tests ran on a copy of the same Dart sources and assets with the Linux cache. No workspace certificate or host workaround ships in the APK.

From the repository root, run the following with Flutter, the Android SDK, JDK, Kotlin compiler and Python 3 available.

```sh
bash scripts/verify_device_voice_commands.sh
python3 scripts/test_build_cloud_apk.py -v
cd apps/mobile
python3 android/tools/verify_owner_access.py
python3 android/tools/verify_reminder_authority.py
python3 android/tools/verify_companion_assets.py
python3 android/tools/verify_wake_runtime.py --cache "$HOME/.cache/nimmy-wake"
flutter --suppress-analytics pub get --enforce-lockfile
flutter --suppress-analytics analyze --no-pub
flutter --suppress-analytics test --no-pub --reporter expanded --concurrency=3
flutter --suppress-analytics build apk --no-pub --debug --target-platform android-arm64 --split-per-abi
apk=build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk
tools="$ANDROID_HOME/build-tools/36.0.0"
"$tools/apksigner" verify --verbose --print-certs "$apk"
"$tools/zipalign" -c -P 16 4 "$apk"
"$tools/aapt" dump badging "$apk"
unzip -p "$apk" assets/nimmy.litertlm | sha256sum
sha256sum "$apk"
```

| Check | Observed result |
|---|---|
| Analyzer and Flutter tests | No issues found. All 458 tests passed. The microphone, Android channel and TTS in widget tests are simulated |
| Kotlin phone command grammar | 63 checks passed |
| Native owner policy | 8 cases, 62 assertions passed |
| Native reminder authority | 16 cases, 150 assertions passed |
| Native companion policy | 4 fixed assets, 112 assertions passed |
| Native wake runtime | 47 checks passed including ONNX streaming parity |
| Cloud build helper | 10 tests passed. No cloud credentials configured |
| APK | Build succeeded. ZIP integrity, 16 KiB ZIP alignment and Android v2 debug signature verified. Package ai.nimmy.nimmy, version 1.3.0, split version code 2004, ARM64, min SDK 24, target 36 |
| Build warnings | Android SDK metadata version warning and upcoming Kotlin plugin migration for device_info_plus and flutter_webrtc |

The separate [CPU smoke test](../../apps/mobile/android/host-tests/LocalTextModelSmoke.kt) compiled the production LocalTextModel with Kotlin 2.4 and LiteRT-LM JVM 0.20.1 on a Java 25 runtime. This Linux host needed a test-only CPU-count compatibility shim for missing sysfs CPU topology. The same model bytes are in the APK. Real model outputs were “The red planet is Mars.”, “It is red.” on the follow-up and “6 plus 3 is 9.”. The harness also rejected a revoked request and an oversized prompt. These examples do not establish general accuracy.

To repeat that optional test on a normal Linux host, set LITERT_CP to the JVM classpath for com.google.ai.edge.litertlm:litertlm-jvm:0.20.1 and its dependencies including Kotlin stdlib. From apps/mobile run the following.

```sh
kotlinc -cp "$LITERT_CP" android/app/src/main/kotlin/ai/nimmy/nimmy/LocalTextModel.kt android/host-tests/LocalTextModelSmoke.kt -d /tmp/nimmy-smoke.jar
java --enable-native-access=ALL-UNNAMED -cp "$LITERT_CP:/tmp/nimmy-smoke.jar" ai.nimmy.nimmy.LocalTextModelSmokeKt build/app/generated/nimmyChat/assets/nimmy.litertlm
```

## Integrity of the reviewed file

- APK size of 503,806,918 bytes
- APK SHA-256 `0ed867f2f15335601ee7f0cb5c98d2c317168836c5d4ed6724dcd00aff46348c`
- Model SHA-256 `03e7da1eb1108b50dffaa9bb52cc7bcbad2eb0c66ca990267f480c1e545d2856`
- Android debug certificate SHA-256 `0ddc5a101eea5014c2a3d8aacf810ec8051a4f612fc7659ef265dd29074cf861`

This certificate differs from the previous hosted preview. An existing installation signed with another key cannot update in place. Preserve local data before considering removal. No signing key or prebuilt model is in the source tree.

## Open device checks

- [ ] On physical ARM64 Android, verify fresh install, direct Home and locked/background masking. Check data retention and cancel during loading and generation.
- [ ] In airplane mode, test a new text question and one follow-up. Record model warm-up, storage, memory, battery and response latency.
- [ ] Test Indian English and Hindi device voices with microphone granted and denied. Check audio handoff, interruption, noise, wake opt-in and spoken confirmations.
- [ ] Verify reminder delivery under Doze, notification permission, device intent handoff, GLB rendering and low-power behavior.
- [ ] Validate cloud services separately only when explicitly configured. Database behavior and sync were outside this change. No release or production readiness sign-off.
