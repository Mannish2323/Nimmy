# Plan0009 · IN_PROGRESS

## Android integration · 2026-12-22 · IN_PROGRESS

- P01. The personal debug build uses Android phone admission. A brief inactive sheet hides the admitted route and stops private audio. A real background transition removes that route. Check cold start and ten resume cycles on an unlocked phone, then deny access while keyguard is active. Test first microphone allow, denial, background during grant and Stop.
- P02. AI connection → Remember follow-up questions is off by default. When enabled it sends at most four completed direct provider exchanges with the current request. The context is in memory. Profile changes and interaction cancellation clear it. Confirm with a follow-up in Hinglish, switch keys and verify a fresh conversation. Never include a key or private transcript in evidence.
- P05. Gemini speech stays opt-in and limited to the eligible direct reply. Verify a text-only profile stays silent without a speech failure. Check Aoede playback, Stop and a new turn on hardware. LiveKit requires a separate authorized room and matching worker. Verify real remote audio, interruption, disconnect and microphone release.
- P06. Check Home → Type a message focuses the composer. Settings → Battery & Performance offers Full Performance, Battery Saver and Auto Battery Saver. Toggle Android power saving while in Auto, restart, then compare idle motion with live voice response.
- Local verification used the five dependency-free protocol checks in scripts/plan0009.py and git diff --check. Android CI, actual device and provider checks have separate evidence requirements. No credentials, deployment, release or gate closure here.

### P04 and P05 · Gemini Live dispatch

The optional [realtime worker](../../services/voice-agent/app/realtime.py)
uses the existing authenticated Nimmy dispatch, while nimmy-voice keeps
handling command audio. [Server setup and live checks](../../services/voice-agent/README.md)
include avoiding duplicate registrations, checking interruption and releasing audio.
An existing LiveKit account alone does not verify that a worker was deployed.

[First Android run](https://github.com/Mannish2323/Nimmy/actions/runs/50900854508)
passed native owner checks and analysis. A full-screen microphone fixture did
not deliver its callback. The suite now explicitly sets a foreground lifecycle
and also checks cancellation before a delayed permission result. Verify the
rerun before distributing an APK.

## GOAL
Make the Nimmy plan resumable by another contributor from a clean checkout.

## FEATURES
Ordered P01–P11 queue, Python entry point, voice regression checks, GitHub Actions summary and coding-agent handoff.

## DEPENDENCIES
Python 3.10+ and the checked-out voice protocol. No third-party Python packages needed by the runner.

## UI SCREENS
GitHub Actions → Plan0009 → Run workflow → branch → job summary.

## USER FLOWS
Run locally or via Actions. Review the next task, work on a branch, verify, then record evidence and update the queue.

## DATABASE CHANGES
None.

## API CONTRACTS
Local protocol v1 capture, cancellation, speech, final transcript, Unicode byte budget and rejection of unauthorized commands.

## PERMISSIONS
Read-only workflow token. Manual GitHub dispatch requires repository write access. A local checkout suffices for the portable runner.

## SECURITY
No production credentials, private recordings, deployments or changes to collaborator access.

## ERROR STATES
A malformed queue or failed contract exits nonzero. Legacy protocol reports missing byte-aware serialization as a named skip.

## OFFLINE BEHAVIOR
Run the Python command from a checkout without a network connection. Live services require separate acceptance.

## TESTS
Local Python runner against the protocol at 5e39feb7 reported “Ran 5 tests” and “OK”. At d986569a it reported “OK (skipped=1)”.

## ACCEPTANCE CRITERIA
A fresh checkout shows the next task and verifies applicable voice contracts. Both branches must expose the same plan and instructions.

## KNOWN LIMITATIONS
No phone, microphone or provider was exercised. The runner does not execute arbitrary AI tasks. A coding agent or developer must implement them.

## VERIFICATION RESULTS
See the Plan0009 Actions run for the exact checkout. P01 is open. Collect device evidence for startup, permissions and session changes. Independent P04 protocol checks have started.

## FILES CHANGED
AGENTS.md, Plan0009.md, scripts/plan0009.py, .github/workflows/plan0009.yml and this record.

## P01 · Android stability (IN_PROGRESS)

Based on PR #10 at fdaca76c. In a Flutter engine harness with the repository's
FakeOwnerSessionPlatform, open an admitted session at version 4, suspend it and
resume with a locked version 3 reply. Before the change the service reported
`unlocked=true`. OwnerLockService now ignores older snapshots before applying
cached access or clearing the foreground check. A current reply can still
restore direct access without prompting.

- `python3 scripts/plan0009.py` passed all five voice contracts.
- Both cases in [owner_resume_version_test.dart](../../apps/mobile/test/services/owner_resume_version_test.dart)
  passed via the cached Flutter frontend server and flutter_tester with a
  standalone entry point. They cover resume, retry and manual lock.
  To repeat from apps/mobile run `flutter test test/services/owner_resume_version_test.dart`.
- Only selected files were available locally. Full mobile regression and Android
  device acceptance remain open. ADB could not start its listener. The simulated
  out-of-order reply does not establish the cause of repeated locks on a phone.

Next P01 work is cold launch and repeated foreground changes on Android,
including PIN cancellation, permission dialogs, keyboard and microphone recovery.

### P01 microphone lifecycle · 20 December 2026

Merged integration source fdbb9ed8 and working branch b29ccf6c. Preserved
natural speech settings, owner snapshot handling and the LiveKit launcher.
In the [capture fixture](../../apps/mobile/test/services/livekit_capture_lifecycle_test.dart),
all four cases failed before the service change. Delayed stop and cancel
left the mic enabled until the network completed, a duplicate final produced
two callbacks, and a rejected enable did not attempt cleanup.

After the change all four cases plus the two owner resume tests passed with
the cached Flutter frontend and flutter_tester. The fake participant uses no
real audio, credentials or network. Five Plan0009 Python contracts passed.
Repeat in apps/mobile with
`flutter test test/services/livekit_capture_lifecycle_test.dart test/services/owner_resume_version_test.dart`.

P01 stays open. Next verify Android cold launch, PIN cancellation, system
permission dialogs, mic indicator and retry on hardware. Full mobile CI,
live dispatch, audio and release acceptance are still separate checks.

### P02 · Model selection and session usage · IN_PROGRESS

Includes PR #10 at 5a818b66. AI connections can explicitly list Gemini
generation models, retain manual model entry and opt into one backup model
using the same Google credential. Only chat responses with HTTP 429, 500,
502, 503 or 504 qualify. Provider tests and audio requests never retry here.
The model list indicates generation support. Test & activate checks the primary.

Session counters group chat responses by owner connection, slot and model.
They show reported tokens, rate/billing errors and backup responses.
Counts exclude audio, probes and network failures without a response.
They are neither an invoice nor a remaining balance.

The cached Flutter frontend and flutter_tester ran 19 tests with mocked
network and storage, including [model tests](../../apps/mobile/test/personal_ai_models_test.dart)
and the existing connection suite. All passed. Run from apps/mobile with
`flutter test test/personal_ai_connection_test.dart test/personal_ai_models_test.dart`.
Plan0009 passed five voice contracts. Local analysis reported two Material
import deprecation notices and no errors or warnings.

Next P02 work is scoped live Hinglish chat and voice, provider quota and cost
verification, and validation on a phone. P01 hardware checks remain open.

### P05/P06 · Aurora Bloom mascot and Aoede · IN_PROGRESS

Owner selected the combination of Aurora Glass and Paper Bloom. The original
Flutter-drawn mascot replaces the wire sphere on Home and voice; the native
3D companion and saved bubble styles remain independently available. It
uses real controller state and real microphone capture levels. Local Gemini
speech uses existing Aoede configuration; the visible mouth follows RMS
from PCM WAV samples near the Android player's current playback position.
Unsupported audio and LiveKit without an output-level signal remain
state-only. No audio is recorded for animation. The quick-sheet production
voice path now uses the same opted-in Gemini reply and does not silently use
Android TTS. Local action receipts remain text-only.

Verification commands (CI required):
- `flutter analyze --no-pub`
- `flutter test test/widgets/aurora_bloom_orb_test.dart test/services/natural_voice_envelope_test.dart`
- `flutter test --no-pub --reporter expanded`
- Primary Android checks builds and signature-verifies a debug APK.

Still required: CI result, actual Android render/frame timing, Aoede playback
and interruption, microphone/device acceptance. No live room or backend
deployment was performed for this design change.
