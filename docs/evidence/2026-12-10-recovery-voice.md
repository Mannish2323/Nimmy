# Reconstructed controller and voice slice — 2026-12-10

Status: **IN_PROGRESS**. This is a source reconstruction against published baseline `93388452ceaa732f7ea7c925dc0b203982d68a14` after the transient execution workspace was lost. Earlier test and APK results concern the lost source and are not evidence for this reconstructed tree. Reconstruction preserves the agreed contracts and known fixes; byte-for-byte equivalence is not claimed.

## Reconstructed behavior

- The 15 mobile mutation types require explicit local confirmation. Model flags cannot authorize execution. The mapper validates supported names, exact fields and values; empty, ambiguous, or foreign task selectors are rejected. Review previews show every consequential typed field, including the internal-calendar scope.
- A confirmed local action sends only a client-reported audit receipt to `/api/v1/tools/receipts`. It does not mirror business arguments to the server execution endpoint. Receipt failure remains a warning on the real local result.
- Owner invalidation clears private cached state and history and makes the old controller inert. Request generations reject late responses, stale proposals, stale confirmation callbacks and receipts after owner transition. A repository or OS operation already entered may finish; cancellation does not claim to roll it back.
- Direct reminder reschedule/delete use the typed registry and preserve the real scheduling/cancellation outcome. Root owns registry/native scheduling changes.
- Wake detection requires explicit opt-in. Restoring its saved preference does not start the microphone. Audio consumers use an exclusive lease; native pause must acknowledge `audioReleased:true`. Failed cleanup retains ownership.
- Explicit review microphone approval is one-use and bound to the exact proposal, owner, current route and review revision. Date/time picker opening immediately invalidates the old revision. Startup timeout revokes callbacks but keeps the audio lease until actual pending startup cleanup finishes.
- Full voice uses the shared droplet renderer with nullable measured activity, a local dark Material theme, device locale/volume settings, cancellation generations and per-operation audio ownership. Failed speech stop retains the original token across a second typed action, so retry can release the actual owner.
- LiveKit cancellation invalidates capture/speech that are still obtaining a token or connecting. Session closure disconnects local playback/capture; ordinary active `stopSpeaking()` success means a stop message was sent, not a remote playback acknowledgement.

## Current evidence

The direct bundled Dart formatter ran on the 21 files listed below. It exited 0 and parsed/formatted those files. Raw command, stdout, warnings and exit code are in `raw/2026-12-10-recovery-voice-format.txt`.

`git diff --check` ran in the checkout and returned exit 0 with no output. This is whitespace validation, not compilation.

The formatter reported that the `flutter_lints` package include could not be resolved because dependency resolution has not been restored. No analyzer, Flutter tests, Gradle build, hosted CI, provider integration or Android device test has run for this reconstructed slice at this handoff. Root paused Flutter CLI execution after an automatic approval review rejected its environment metadata request; this agent did not retry it or bypass the review. Root owns the subsequent integration gate.

## Reconstructed regression coverage (written, not yet executed)

- `controller_action_safety_test.dart`: all 15 mappings; mandatory approval; single local commit/receipt; receipt failure; invalid/ambiguous task lookup; late owner/cancel responses; confirmation/commit races; inert direct callbacks; expiry; reminder scheduling and cancel failure.
- `local_receipt_api_test.dart`: exact receipt payload and route; authentication header; rejected receipts never fall back to execution.
- `voice_approval_session_test.dart`: English/Hinglish/Hindi yes/no, one-use identity/owner binding, ambiguous approval and measured-level normalization.
- `wake_word_service_test.dart`: explicit consent, preference restore, delayed native acknowledgement, competitor exclusion, failed acknowledgement, opt-out and detection suppression.
- `livekit_cancellation_test.dart`: delayed credential resolution followed by capture cancellation, speech stop or shutdown; no late room opening.
- `voice_approval_control_test.dart`: 13 UI regression cases covering stale approvals, startup/permission races, measured renderer, complete event preview, retained failed-stop leases, second typed action plus retry, picker revision and delayed audio handoff.
- Existing AI controller tests use a receipt fake rather than attempting a real localhost server request. Existing device/cloud stop-contract tests remain relevant.

Tests use explicit fakes for voice providers, permissions, wake platform and remote HTTP; they do not prove native microphone cleanup, Android alarm delivery, OEM background behavior or LiveKit remote playback on a real device.

## Files in this slice

- `apps/mobile/lib/core/state/nimmy_controller.dart`
- `apps/mobile/lib/core/network/api_client.dart`
- `apps/mobile/lib/core/native/nimmy_bridge.dart`
- `apps/mobile/lib/models/wake_word.dart`
- `apps/mobile/lib/features/voice/voice_screen.dart`
- `apps/mobile/lib/features/voice/voice_approval_control.dart`
- `apps/mobile/lib/services/voice/livekit_voice_service.dart`
- `apps/mobile/lib/services/voice/voice_service.dart`
- `apps/mobile/lib/services/voice/wake_word_service.dart`
- `apps/mobile/lib/services/voice/wake_phrase_parser.dart`
- `apps/mobile/lib/services/voice/speech_level_normalizer.dart`
- `apps/mobile/lib/services/voice/voice_approval_session.dart`
- `apps/mobile/lib/widgets/confirmation_sheet.dart`
- `apps/mobile/lib/widgets/reminder_review.dart`
- `apps/mobile/test/services/controller_action_safety_test.dart`
- `apps/mobile/test/services/local_receipt_api_test.dart`
- `apps/mobile/test/services/livekit_cancellation_test.dart`
- `apps/mobile/test/services/voice_approval_session_test.dart`
- `apps/mobile/test/services/wake_word_service_test.dart`
- `apps/mobile/test/services/ai_controller_integration_test.dart`
- `apps/mobile/test/features/voice_approval_control_test.dart`
