# Primary orb lifecycle and interaction regressions — 2026-12-10

## Result and boundary

**11 focused tests passed, exit code 0.** This covers the primary Flutter orb/widget paths and existing physics/configuration checks. It is not a real-device, native-overlay, microphone, speech-recognition, or audio-playback result. No battery-life or rendering-performance improvement was measured or claimed.

The full primary Flutter run first exposed a `pumpAndSettle` timeout in `hydro_bubble_overlay_test.dart` and a non-completing companion-studio widget fixture. Its original aborted-run evidence is retained with the [primary mobile verification](2026-12-10-mobile-baseline.md). The fixes below were tested without skipping cases, suppressing framework exceptions, or removing the functional assertions.

## Concrete changes

### Stop animation work when motion is disabled

`NimmyOrbWidget` previously started perpetual breath/orbit controllers in `initState`, even when system reduced motion or the existing battery-saver preference made its painted values static. Blink scheduling used a recursive `Future.delayed` chain that could not be cancelled on disposal.

Controllers now start under the current animation policy in `didChangeDependencies`/`didUpdateWidget`. The policy considers `TickerMode`, `MediaQuery.disableAnimations`, and the companion battery-saver preference. Disabled motion stops the breath/orbit controllers, cancels the pending blink timer, and resets blink. Enabled motion resumes the appropriate controllers. Bounce and blink preferences remain separate; a hidden-eye orb does not schedule blink work. A cancellable `Timer` and animation-status listener replace the delayed-future chain, and disposal cancels that timer before disposing controllers.

The meaningful regressions observe the scheduler, rather than only using longer test waits:

- An orb first mounted with system reduced motion has no scheduled animation frame or transient callbacks.
- Advancing six seconds, beyond the maximum existing blink delay, does not start hidden animation work.
- Disabling reduced motion resumes scheduled animation; re-enabling it stops that work again.
- The existing battery-saver preference also stops and resumes scheduling when changed through `CompanionSettingsController`.
- Unmounting a normal-motion orb cancels its pending timer; test teardown verifies that no timer remains rather than waiting for it to expire.

These checks do not isolate every `TickerMode`, `showEyes`, or blink-setting transition individually. A separate read-only review inspected the lifecycle/restart/disposal implementation and found no additional actionable issue; it did not substitute for the runtime tests.

### Preserve the floating bubble's real drag gesture

The expanded interaction test exposed two production problems in the floating overlay:

1. The inner orb's deformation `GestureDetector` competed with the outer floating-bubble drag handler. The floating overlay now owns an explicit opaque hit target; its decorative orb child uses `IgnorePointer`. Standalone/studio orbs retain their existing interaction.
2. Showing the bin inserted another unkeyed `Positioned` sibling before the bubble. That could replace the bubble's active gesture subtree mid-drag. Stable keys now preserve the positioned bubble and identify the positioned bin.

The test follows the actual gesture: cross touch slop, observe `BIN`, move the rendered bubble into the bin, observe `DROP`, release, verify dismissal, then restore it. It also retains the quick-sheet dismissal/restore path.

### Keep widget fixtures bounded and honest

The quick-sheet test uses explicit finite pumps for the single-tap/double-tap recognition window and the subsequent sheet transition. It uses system reduced motion for the static widget fixture rather than waiting indefinitely for the normal idle orb's perpetual animation.

The same test enters a real typed command through the sheet. It verifies a pending `saveMemory` proposal and an empty memory list before confirmation, then presses the real confirmation control and verifies that the local controller/tool registry saved the memory. Native speech is explicitly unavailable in the fixture; no speech-playback result is claimed.

Companion widget tests install an explicit unavailable-native bridge handler for overlay-status queries. The studio test changes theme and hat through the actual controls, then creates another settings controller over the same in-memory store and verifies both selections reload. This is a store-contract/widget result, not durable settings persistence on an Android device. Existing configuration JSON/bounds and store-reload assertions remain. Existing appearance/animation/behavior settings assertions now scroll the actual list to each section before checking it.

## Exact focused command and raw output

Working directory: `apps/mobile`.

```sh
timeout 180s /workspace/scratch/b6f25eda1b28/.verification-primary/flutter/bin/flutter \
  --suppress-analytics test --no-pub \
  test/features/hydro_bubble_overlay_test.dart \
  test/features/companion_studio_settings_test.dart \
  --reporter expanded
```

Toolchain: Flutter `3.47.2`, Dart `3.13.2`, the resolved primary-app lockfile. **Final exit code: `0`; 11 passed, 0 failed.** Final raw output: [2026-12-10-orb-tests-final.txt](raw/2026-12-10-orb-tests-final.txt).

The subsequent whole-project analyzer identified the SDK deprecation of `TickerMode.of`. Inspection of the pinned SDK's `packages/flutter/lib/src/widgets/ticker_provider.dart` verified that `TickerMode.valuesOf(context).enabled` retains the same inherited dependency and enabled-value fallback. That single call was updated without changing the policy. Both existing lifecycle tests were then rerun against the updated source:

```sh
timeout 120s /workspace/scratch/b6f25eda1b28/.verification-primary/flutter/bin/flutter \
  --suppress-analytics test --no-pub \
  test/features/hydro_bubble_overlay_test.dart \
  --plain-name 'Orb animation lifecycle' --reporter expanded
```

**Exit code: `0`; 2 passed, 0 failed.** Raw output: [2026-12-10-orb-lifecycle-api-tests.txt](raw/2026-12-10-orb-lifecycle-api-tests.txt), ending with `00:01 +2: All tests passed!`. The whole-project suite also passed 146 tests before this equivalent API-call update; its raw results and final analyzer are recorded in the primary mobile evidence.

Observed raw lines include the confirmed tool execution and final test count:

```text
[INFO] [tool] Executing confirmed proposal: save_memory
[INFO] [tool] Tool execution finished: success=true | context: {"tool":"save_memory","success":true,"message":"Done. I saved that to your memory."}
00:04 +11: All tests passed!
```

The log preserves full timestamps; only these displayed excerpts omit timestamp prefixes for readability.

### Earlier failed attempts retained

All earlier focused runs exited `1` with ten passing tests and the overlay interaction failing. They are retained to make the debugging evidence reviewable:

| Raw output | Failure and correction |
| --- | --- |
| [First attempt](raw/2026-12-10-orb-tests-first.txt) | The bounded fixture advanced the tap-recognition window but not the sheet transition that starts afterwards; it tried to tap an off-screen state pill. Advance both finite phases. |
| [Second attempt](raw/2026-12-10-orb-tests-second.txt) | The actual typed proposal and confirmation passed, but dragging never displayed the bin. Isolate the outer floating gesture from the inner deformation recognizer. |
| [Third attempt](raw/2026-12-10-orb-tests-third.txt) | The intermediate `IgnorePointer` change required an explicit opaque hit target on the outer gesture handler; the tap otherwise had no hit target. |
| [Fourth attempt](raw/2026-12-10-orb-tests-fourth.txt) | `BIN` appeared but `DROP` did not. The synthetic first drag movement crossed a large touch-slop distance; correct the remaining displacement using the rendered bubble position. |
| [Fifth attempt](raw/2026-12-10-orb-tests-fifth.txt) | Correcting the synthetic movement alone did not fix the lost drag. Add stable keys to the positioned bubble/bin so bin insertion retains the active recognizer. |

The final run passes the same `BIN`, `DROP`, dismiss, and restore assertions; they were not weakened to get a passing result.

The scoped `git diff --check` also exited `0` with no diagnostics; the exact command and exit status are retained in [2026-12-10-orb-diff-check.txt](raw/2026-12-10-orb-diff-check.txt).

## Changed files and implementation references

| File | Relevant implementation/test region |
| --- | --- |
| `apps/mobile/lib/features/nimmy_orb/nimmy_orb_widget.dart` | Lines 55–157: controller policy, cancellable timer, status listener, disposal. |
| `apps/mobile/lib/features/nimmy_orb/nimmy_hydro_bubble_overlay.dart` | Positioned bin/bubble keys and outer hit target around lines 287–365; decorative-child gesture ownership around lines 447–464. The separate missing `InteractionSource` import is documented in the storage/compile evidence. |
| `apps/mobile/test/features/hydro_bubble_overlay_test.dart` | Finite transition/native fixture helpers, retained physics checks, real proposal/confirmation plus both dismiss/restore paths, and scheduler lifecycle regressions. |
| `apps/mobile/test/features/companion_studio_settings_test.dart` | Explicit native-status fixture, retained config tests, studio UI plus store reload, scrolled settings assertions. |
| `docs/evidence/2026-12-10-orb-lifecycle.md` and linked `2026-12-10-orb-*` raw logs | Commands, observed failures/corrections, final result, and limits. |

Final whole-project analysis, regression, and Android build results are recorded in [the primary mobile evidence](2026-12-10-mobile-baseline.md). These focused tests do not establish Android lifecycle correctness, wake-word operation, device-level permissions, notification delivery, live speech cancellation, or real-device performance.
