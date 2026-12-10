# Primary mobile reliability and build evidence — 10 December 2026

Status: **Local source checks and debug APK build passed; overall phase remains IN PROGRESS pending remote CI and device/service acceptance.** This record covers the existing `apps/mobile` Flutter application on branch `codex/nimmy-foundation-roadmap`, based on `b9f408229a46911f74b3b00ac0b9828dc0a28fa8`. It does not credit the separate `apps/android-native` prototype as a primary-app capability.

Post-publication follow-up: the first primary Actions run failed before launching jobs. A disallowed job-level `runner` expression was reproduced and fixed; [the workflow context evidence](2026-12-10-primary-workflow-context-fix.md) records the exact local diagnostics and validation. The remote status below is retained as the original pre-publication snapshot, not the current remote outcome.

## Changes under test

- `VoiceGateway.stopSpeaking()` remains `Future<bool>`. `LiveKitVoiceService` now implements that same return type, returns the actual publish result when stopping an active request, and returns `true` for an already-idle service without opening a session. The interface explicitly distinguishes a successfully sent stop request from a remote playback acknowledgement.
- `PermissionService.status()` now reads each permission's `status` property. Only the existing explicit `request()` path requests permission. Reading the permission center no longer calls `requestPermissions`.
- Eight permission regression cases verify non-prompting status reads, status mapping, and the explicit request boundary. Four voice cases cover the native boolean result, native failure, repeated idle cloud stop, and stop after shutdown without a token fetch or room creation.
- `.github/workflows/android-primary.yml` adds strict analysis, all primary Flutter tests, and a debug APK build for scoped pull requests, main/develop pushes, and manual runs. It requires a consistent committed dependency lock, uses read-only repository permission and full SHA action pins, and keeps APK/log artifacts for seven days. No provider credential or live service is required for these build gates.

## Compile and widget findings discovered by the real gates

The initial full analyzer reported 55 issues, including existing theme/splash syntax errors, unsupported enum/icon names, missing model imports, an unsupported logger argument, and lints. These were repaired in place by the owning agents, without changing analyzer severity or excluding source. A follow-up found two unused imports, which were removed. The recorded clean analyzer then exited 0.

The first complete-suite attempt was intentionally aborted after 138 passes and four observed failures because the companion animation test did not settle. It was not a completed test result. Its diagnostics exposed a real missing Material ancestor for ListTile ink, a stale smoke-test interaction, a lazy off-screen calendar row, and animation/gesture test issues. Owners retained their focused regression outputs. The next complete suite finished with **146 passes**, exit 0. The deprecated TickerMode getter in the new orb lifecycle code was then replaced with the verified equivalent API. Its two lifecycle tests passed, the final analyzer reported **no issues in 4.4 seconds**, and the current-revision full suite was run once more: **146 passes in 17 seconds**, exit 0. Onboarding copy was also narrowed to actual tap-to-talk, tasks/reminders and explicitly saved notes, with wake activation described as unavailable in this source snapshot.

## Toolchain selection and baseline dependency defects

The existing lock requires Dart >=3.12 and Flutter >=3.44. The locally verified official Flutter 3.47.2 tag resolves to `d3b14c876900e553bc736ca19295fc09e3853e8e`, containing Dart 3.13.2. This meets the existing lock without choosing a newer major toolchain for its own sake. The CI clone verifies this immutable commit before executing Flutter.

The first real `flutter pub get --enforce-lockfile` failed because the baseline asks for `device_info_plus: ^10.1.4`, a version range with no published 10.x release satisfying it. Publisher metadata lists 10.1.2 as the last 10.x release. Testing that published version exposed a second existing conflict: `livekit_client: ^2.14.0` requires `device_info_plus >=12.3.0 <14.0.0`. The same LiveKit publisher metadata also requires `connectivity_plus ^7.0.0`, conflicting with the baseline's `^6.1.4`.

Only those demonstrated direct constraints are aligned: `device_info_plus ^12.3.0` and `connectivity_plus ^7.0.0`. The LiveKit range and all unrelated direct ranges remain unchanged. The baseline lock also omits LiveKit and device-info entries, so a normal dependency resolution is necessary before the enforced-lock gate can pass. Resolution completed successfully in 181 seconds. The repaired lock adds 15 previously absent entries, including LiveKit 2.15.0 and device-info 12.4.0 within the declared ranges, and changes three existing entries: connectivity_plus 6.1.5 → 7.3.2, dbus 0.7.15 → 0.8.1, and nm 0.5.0 → 0.6.0. All other previously locked package versions remain unchanged. The full delta is in `2026-12-10-mobile-logs/lock-delta.txt`. The follow-up enforced-lock result is recorded below.

For Android API 37.0, AGP moves from 9.1.0 to the documented compatible 9.1.1 patch. Gradle 9.3.1 and Kotlin 2.4.0 stay unchanged. `compileSdk` explicitly selects API 37 with minor API level 0 because the published SDK package is `platforms;android-37.0`; no SDK directory alias or downgraded compile target is used. The wrapper now validates the official Gradle 9.3.1-all distribution SHA-256: `17f277867f6914d61b1aa02efab1ba7bb439ad652ca485cd8ca6842fccec6e43`.

The official Android CLI installed API 37.0, API 36, Build Tools 36.0.0, NDK 28.2.13676358, and platform-tools locally. The real Gradle build also required API 34, API 35 and CMake 3.22.1 for existing plugins; CI now installs these observed requirements explicitly. The initial sdkmanager shim download failed with a connection refusal; downloading the same official Android CLI URL with the normal network client succeeded. The subsequent official CLI SDK install exited 0. No permission or network controls were bypassed.

CI uses JDK 17. Initial inspection found a local OpenJDK 21 runtime without `javac`. A portable Temurin 17.0.21.1+2 JDK was then downloaded from the official Adoptium release, verified against the API-provided SHA-256, and selected for the actual native compile attempt. Both `java -version` and `javac -version` outputs are preserved. No system installation or project Java target change was made.

## Verification status

| Check | Actual result |
| --- | --- |
| Flutter tag and commit | Verified with official Git remote and local machine-version output |
| Android SDK installation | Completed, exit 0 |
| Workflow YAML, every Bash run block, full SHA action pins, permission, trigger and artifact-path checks | Passed locally |
| Baseline enforced pub resolution | Failed: nonexistent device-info range |
| Published 10.x correction | Failed: real LiveKit/device-info constraint conflict |
| Compatible dependency resolution / final lock enforcement | **Passed**, exit 0 on both; lock SHA-256 unchanged under enforcement |
| New permission and stop-contract tests | **12 passed**, exit 0 |
| Entire primary Flutter test suite | **146 passed on the final source revision**, exit 0, 17 seconds; first failed/stalled run retained and labelled aborted |
| Strict primary Flutter analyzer | **Passed on the final source revision**, no issues, exit 0, 4.4 seconds; prior diagnostics preserved |
| Primary debug APK build | **Passed**, exit 0; Gradle `assembleDebug` 789.2 seconds; APK 258,084,330 bytes |
| GitHub Actions execution | **Not run — pre-publication snapshot**; remote verification is a separate gate |
| Real Android device, microphone, wake-word and LiveKit playback | Not run in this session |

Actual commands and bounded raw logs are in [2026-12-10-mobile-logs](2026-12-10-mobile-logs/). The verbose dependency transport log remains outside the repository; its final unmodified summary is preserved with the omission explicitly labelled. No passing test, APK, remote voice operation, or device behavior is inferred from source inspection or workflow syntax checks.

## Native build environment observations

The first APK command reached the Gradle wrapper but failed to download Gradle because the Java client did not inherit the environment's proxy. The next attempt used Gradle's documented `systemProp.http.*` and `systemProp.https.*` settings in the temporary Gradle user home. It downloaded the official distribution and Maven dependencies successfully. This cache-warming run was stopped when the missing JDK compiler was identified; a separate attempt uses the verified JDK 17. Its bundled CA store could not verify the managed network certificate chain; the next scratch-only attempt selects the host-provisioned `/etc/ssl/certs/java/cacerts` store already used by host Java. Previously failing Maven downloads then succeeded. These are distinct setup outcomes. The final JDK 17 attempt completed successfully: Gradle `assembleDebug` took 789.2 seconds and Flutter returned exit 0 with the debug APK. Proxy values and credentials are neither committed nor logged, and certificate verification is not disabled.

### Produced APK

`apps/mobile/build/app/outputs/flutter-apk/app-debug.apk` exists and is 258,084,330 bytes. Its SHA-256 is `65674cdcc36e6ed375e1068e9d33946c0f35f93fcf0d0b7394a989c1d9395e82`. The build produced native Kotlin classes and a Dart kernel newer than the final orb source edit. This is a debug build; no release-signing, physical-device installation, microphone, wake-word or live service result is inferred from it.

The successful build still emits a future-migration warning because `device_info_plus` and `flutter_webrtc` apply KGP, plus SDK XML/deprecated API warnings from dependencies. They did not fail this pinned toolchain. No warning suppression or broad dependency upgrade was used to hide them.

### Final source-check logs

- [Successful APK build command/output](2026-12-10-mobile-logs/build-debug-final.txt), [artifact size/checksum](2026-12-10-mobile-logs/apk-artifact.txt), and [actual Gradle JDK](2026-12-10-mobile-logs/build-runtime.txt).
- [Full 146-test regression run](2026-12-10-mobile-logs/tests-full-final.txt).
- [Clean current-revision analyzer](2026-12-10-mobile-logs/analyze-final.txt).
- [Enforced dependency lock](2026-12-10-mobile-logs/pub-get-enforced-final.txt) and [before/after hash plus exact dependency delta](2026-12-10-mobile-logs/lock-delta.txt).
- [Workflow syntax and configuration checks](2026-12-10-mobile-logs/workflow-validation.txt).
- [Initial aborted suite, explicitly labelled](2026-12-10-mobile-logs/tests-full-initial-aborted.txt).

## Coverage limits

The permission host tests exercise the microphone/notification paths and the plugin status boundary. They do not exercise Android SDK-specific storage permission combinations on a device. The cloud stop tests cover idle and disposed services; they do not prove active remote speech cancellation, publish failure handling, playback acknowledgement, Bluetooth routing, or lifecycle behavior on Android. Those remain separate transport/device acceptance gates.

## Primary references

- [Dart invalid override diagnostic](https://dart.dev/tools/diagnostics/invalid_override).
- [Permission status API](https://pub.dev/documentation/permission_handler/latest/permission_handler/PermissionActions/status.html) and [explicit request API](https://pub.dev/documentation/permission_handler/latest/permission_handler/PermissionActions/request.html).
- [Flutter testing overview](https://docs.flutter.dev/testing/overview).
- [Flutter 3.47.2 release](https://github.com/flutter/flutter/releases/tag/3.47.2) and [verified commit](https://github.com/flutter/flutter/commit/d3b14c876900e553bc736ca19295fc09e3853e8e).
- [Flutter Android tool minimums](https://docs.flutter.dev/release/breaking-changes/android-build-tool-minimum-versions).
- [LiveKit 2.14.0 publisher metadata](https://pub.dev/api/packages/livekit_client/versions/2.14.0).
- [Device-info release history](https://pub.dev/packages/device_info_plus/versions), [12.3.0 requirements](https://pub.dev/packages/device_info_plus/versions/12.3.0), and [12.3.0 publisher metadata](https://pub.dev/api/packages/device_info_plus/versions/12.3.0).
- [Connectivity 7.0.0 requirements](https://pub.dev/packages/connectivity_plus/versions/7.0.0) and [publisher metadata](https://pub.dev/api/packages/connectivity_plus/versions/7.0.0).
- [AGP 9.1.1 compatibility](https://developer.android.com/build/releases/agp-9-1-0-release-notes), [Android compile SDK configuration](https://developer.android.com/build), and [official Gradle checksum](https://services.gradle.org/distributions/gradle-9.3.1-all.zip.sha256).
- [Gradle proxy configuration](https://docs.gradle.org/current/userguide/networking.html) and [Adoptium archive verification](https://adoptium.net/installation/archives).
- [Official Android CLI](https://d.android.com/tools/agents/android-cli) and [SDK Manager](https://developer.android.com/tools/sdkmanager).
- [Ubuntu 24.04 hosted runner inventory](https://github.com/actions/runner-images/blob/main/images/ubuntu/Ubuntu2404-Readme.md).
- Full SHA action pins: [checkout v7.0.1](https://github.com/actions/checkout/commit/3d3c42e5aac5ba805825da76410c181273ba90b1), [setup-java v6.3.0](https://github.com/actions/setup-java/commit/d1374f8ac74474200d16ef8ecee22c7ae7a51880), and [upload-artifact v7.0.2](https://github.com/actions/upload-artifact/commit/cf430e030ddbb5b0abf93d22962f4752f3646cd9).
