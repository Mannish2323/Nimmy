# PaperSurface and reminder-entry smoke — 2026-12-10

The full Flutter suite exposed a real framework assertion: dashboard `ListTile` ink was painted on a Material ancestor behind the opaque cream `ColoredBox` in `PaperSurface`.

`apps/mobile/lib/widgets/paper_surface.dart` now uses `Material(color: cream, child: child)` for that shared surface. The existing color and layout remain; tiles can paint ink on the visible surface. No framework errors or warnings were filtered.

The dashboard still contains the real **Add reminder** action at `/voice?compose=reminder`. The original `test/widget_test.dart` expected it before scrolling the default test viewport. The smoke test now scrolls to and taps that action, verifies the real composer contains `Remind me `, checks that merely opening it creates no reminder, and closes the route. Wake-word capability is explicitly unavailable in this host test through a platform fake; it does not access a microphone or claim native wake detection.

`test/features/app_shell_test.dart` also now waits for the voice route to finish dismissing, with a three-second settlement bound, and asserts that `VoiceScreen` is absent before its independent rapid-navigation phase. The rapid-switch loop and its timing/assertions are unchanged. This fixes test setup; it does not claim that taps during an active modal-dismissal animation should reach the underlying navigation bar.

## Actual verification

From `apps/mobile`, using Flutter 3.47.2 / Dart 3.13.2:

```bash
flutter --suppress-analytics test --no-pub test/widget_test.dart test/features/app_shell_test.dart --reporter expanded
```

**Final rerun: 2 tests passed, exit 0, with no framework exceptions or missed-tap warnings.** Raw output is retained in [2026-12-10-paper-surface-tests.txt](2026-12-10-paper-surface-tests.txt).

The initial focused run passed but exposed a missed tap because the rapid-navigation phase started before the preceding modal had finished dismissing. The final rerun above verifies the bounded dismissal setup; no warning suppression or framework exception filtering was introduced. This result is a host widget-test check, not a screenshot/appearance comparison or real-device validation. Whole-app verification remains recorded separately by the Android verification task.
