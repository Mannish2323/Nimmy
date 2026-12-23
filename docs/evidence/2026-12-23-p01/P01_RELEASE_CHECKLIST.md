# Nimmy personal Android APK: 10 major release gates

Base: integration branch `review/nimmy-integrated-cloud-20261211`, revision
`7ee83c36aa4b42dbec424e9dba591997fe200d98`.

This is an unpushed candidate, not a completed Plan0009 milestone. Do not mark
P01 checked until the real-device acceptance gates are exercised. "Patch" means
implemented in the local diff, not proven on a phone.

| # | Major issue / acceptance criterion | Candidate status |
|---|---|---|
| 1 | Cold start: on an unlocked phone, enter Home without Nimmy PIN or onboarding. | Existing direct Home route preserved. Startup now shows public animated jelly during real load, with no minimum delay; tests passed. |
| 2 | Repeated lock: personal debug APK must never call app authenticate or change app lock on retry. | Patch + new channel regression passed. |
| 3 | Permission dialog/keyboard/slow resume: hide private content, wait up to 3.2 seconds for current native admission, then restore the same route. | Patch + slow-dialog/temporary-read regression passed; keyboard device test pending. |
| 4 | OS security: actual device lock, background, stale read, malformed snapshot or owner change must fail closed. | Existing native policy unchanged; Dart regression suite passed; native toolchain and physical tests pending. |
| 5 | Optional/manual lock in non-personal release: verified preference change, PIN cancellation, and manual lock remain intact. | Existing explicit release flow unchanged; regression tests passed. |
| 6 | Microphone: permission denial/retry, background release, no spontaneous capture. | Existing native/Dart audio-stop policy unchanged; regression passed; physical tests pending. |
| 7 | App battery saver: personal build stays in full animation mode even after saved manual/auto saver preference or Android saver event. | Patch + controller regression passed; Android OS saver and accessibility policy not changed. |
| 8 | Jelly mascot: foreground animation, stable rendering, tap, audio reaction, no per-vsync widget/painter reconstruction. | Patch + painter identity and startup-jelly regressions passed; frame timing and speaking animation physical tests required. |
| 9 | Existing features: Motion Studio original preview, stored API keys, direct chat and live voice settings survive an update; no credential disclosures or fallback without consent. | No corresponding source/storage change; physical and live-provider tests pending. Cloud backend/LiveKit acceptance is a separate P03/P04 gate. On 23 Dec, Vercel project nimmy-voice-m2323 had 0 deployments; LiveKit Nimmy reported Sleeping, 0 replicas. |
| 10 | Release candidate: Flutter analyzer and tests, native checks, APK build/signature, install/update compatibility, device smoke test and direct download. | Analyzer clean and 493 Flutter tests passed; native build, signature, install and phone acceptance pending. Push requires owner's exact-diff approval. |

## Evidence

- `python3 scripts/plan0009.py`: 5/5 voice contract tests PASS; 11 task gates remain open. It is not an Android test.
- `git diff --check`: PASS.
- Dart formatter parsed all 9 changed Dart files successfully; this is not a compile or test result.
- Native policy verification requires a working JDK 17 toolchain. The local runner could not compile with `--release 17`.
- Flutter analyzer: **No issues found**. Full Flutter suite: **493 tests passed** (0 failed). Targeted intro + lock tests: 30 passed. Physical phone and APK checks not performed.

## Phone acceptance (after a successful build)

Install **over** the existing APK only when signed with a compatible certificate;
never uninstall an installation containing valuable keys or local records.
With the unlocked phone, open Nimmy repeatedly, type using the keyboard, deny
then allow the mic, background and resume five times, lock the phone, unlock and
return, verify Home reopens without its own PIN. Observe mic stops on background.
Compare Motion Studio and jelly animation with the original preview; measure
frame timing on the physical phone instead of guessing. Verify saved key
settings without displaying the key, then test Gemini text and live voice
separately with explicit cost authorization if required.
