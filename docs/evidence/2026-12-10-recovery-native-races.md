# Native recovery race review and repair — 2026-12-10

Status: **IN_PROGRESS**. Source review and repair are complete for this bounded slice; native compilation and Android-device verification remain pending the root integration gate. No earlier APK result is credited to this reconstructed revision.

## Reviewed and changed

- `apps/mobile/android/app/src/main/kotlin/ai/nimmy/nimmy/OwnerAccess.kt`: each authentication attempt owns its generation and result. Lock revokes the attempt before cancellation callbacks run. Biometric callbacks can finish only their own attempt. Legacy credential activities receive distinct request codes for the Activity lifetime, so an older activity result cannot complete a newer unlock.
- `apps/mobile/android/app/src/main/kotlin/ai/nimmy/nimmy/NimmyBridgeChannel.kt`: wake start is recorded before Android service dispatch. Pause/stop synchronously invalidate queued start/resume generations and include the generation in service intents. Pause success requires both the receiver acknowledgement and actual runtime audio release. A timed-out or superseded callback cannot subsequently run an old stop side effect. `TextToSpeech.stop()` returning `ERROR` leaves the original utterance result pending; it does not falsely resolve playback and free the Dart audio lease.
- `apps/mobile/android/app/src/main/kotlin/ai/nimmy/nimmy/NimmyForegroundService.kt`: queued capture work checks the current request before starting. Engine start and generation checks share a short synchronized boundary; pause joins owned recording jobs under the engine mutex. Cleanup timeout is failure, not acknowledgement. Destruction publishes stopped only after owned recording jobs complete. Capture ownership is tracked per service instance so older destruction cannot clear a newer instance's audio ownership.
- `apps/mobile/android/app/src/main/kotlin/ai/nimmy/nimmy/WakeWordRuntime.kt`: synchronized request generations, pending dispatch state, service identity and audio-owner accounting support these boundaries.

`MainActivity.kt`, the manifest and app Gradle configuration were reviewed but not changed in this slice. Root retains ownership of `PersonalTools.kt` and the utilities recorder flow.

## Evidence actually obtained

Command from the repository root:

```text
git diff --check -- apps/mobile/android/app/src/main/kotlin/ai/nimmy/nimmy/OwnerAccess.kt apps/mobile/android/app/src/main/kotlin/ai/nimmy/nimmy/NimmyBridgeChannel.kt apps/mobile/android/app/src/main/kotlin/ai/nimmy/nimmy/NimmyForegroundService.kt apps/mobile/android/app/src/main/kotlin/ai/nimmy/nimmy/WakeWordRuntime.kt
```

Actual output: empty. Exit code: `0`.

`command -v kotlinc` returned no path, exit code `1`. No standalone Kotlin compiler or native tests were run by this agent. No Flutter command, dependency install, Gradle build or device run was started during this review. Whitespace validation and code inspection are not compilation or device proof.

## Required runtime checks

1. Cancel authentication A, start authentication B, then deliver A's delayed callback/result: B must remain pending and native access must remain locked.
2. Dispatch wake startup, immediately request microphone ownership, then delay service creation or engine initialization: pause must not acknowledge until old startup is revoked and recording is released; the old job must not begin recording afterward.
3. Delay a pause result beyond its timeout, start a new valid wake operation, then deliver the old callback: the old callback must not stop the newer operation or report a successful handoff.
4. Force a TTS stop failure while speech remains active: the original speak future and audio lease remain owned, and a later stop retry or actual completion can clean them up.
5. Exercise service destruction/recreation during capture cleanup: an old instance's completion must not declare a newer microphone owner released.

These checks are not marked passed. Root's fresh native build is the next required gate; real microphone, biometric, TTS and OEM lifecycle behavior still requires an Android device.
