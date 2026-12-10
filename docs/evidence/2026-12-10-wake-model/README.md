# Wake model, owner startup and voice activation evidence

Date: 10 December 2026. Scope: primary `apps/mobile` version **1.2.0+3**.
Phase 6 and personal/device acceptance remain **IN_PROGRESS**.

## Observed software results

| Verification | Result | Raw record |
| --- | --- | --- |
| Production-app owner startup before fix | Reproduced `Provider` assertion naming `OwnerLockService?` | [Before](owner-startup-before.txt) |
| Owner startup after `ChangeNotifierProvider` fix | Six focused tests pass; private UI stays gated until unlock | [After](owner-startup-after.txt) |
| Full Flutter analyzer | No issues found | [Analyzer](mobile-analyze.txt) |
| Full Flutter suite | **281 tests passed** | [Tests](mobile-tests.txt) |
| Wake coordinator/Voice/owner regressions | **40 tests passed** | [Focused tests](wake_flutter_focused.txt) |
| Java/Kotlin source typecheck | Production Java and ten Kotlin sources compiled against recorded real dependencies | [Commands, hashes and scope](native-source-verification.json), [output](native-source-verification.txt) |
| Frozen frontend versus upstream | Four clips and 40 stream frames; maximum error **0.0** | [Result](frontend_verification.json) |
| V3 default native verification | **47 checks passed**, quality admission and actual ORT streaming parity | [Command/hashes](v3-approved-bundled-native-acceptance.json), [output](v3-approved-bundled-native-acceptance.txt) |
| V3 fresh final classifier evaluation | Predeclared preview gate passed | [Results](v3-evaluation.json) |

The focused tests are subsets of the full suite, not additional independent
passes. Mock native boundaries in Flutter tests establish session/permission
logic and app layout, not actual Android audio or biometric behavior. Host Java
verification runs real ONNX inference but does not install an APK.

## Commands

From `apps/mobile`, the current full checks were:

```bash
CI=true BOT=true /workspace/scratch/b6f25eda1b28/.verification-primary/flutter/bin/flutter --suppress-analytics analyze --no-pub
CI=true BOT=true /workspace/scratch/b6f25eda1b28/.verification-primary/flutter/bin/flutter --suppress-analytics test --no-pub --reporter expanded
```

Owner regression uses `test/features/owner_startup_regression_test.dart` and the
existing owner gate/service tests. It boots the real app with a real non-null
`OwnerLockService`, while replacing only platform authentication. Earlier app
fixtures passed a null lock service and missed the debug Provider assertion.

The native default command, from the repository root, was:

```bash
python3 apps/mobile/android/tools/verify_wake_runtime.py \
  --cache /workspace/scratch/b6f25eda1b28/wake-native-tools
```

It used neither `--inspect-rejected-candidate` nor `--gates-only`. Exit status
was zero. It compiles the production Java pipeline and uses pinned real ONNX
Runtime CPU inference. Golden tones and synthetic held-out speech have maximum
score differences of approximately 5.96e-8 and 1.19e-7; final embeddings agree
exactly. Reset/replay and authority/asset checks pass. All five asset hashes
were stable during verification.

The separate Java/Kotlin source compilation record includes exact commands,
dependency digests and all 14 source hashes. Its generated Android resource ID
stub is explicitly identified. It is source typechecking, not Gradle packaging.
The later GitHub build and inspected APK must supply packaging evidence.

## Model evaluation and preserved failures

The trained model is `nimmy-experimental-20261210-v3`; classifier SHA-256:

```text
bc7fa959aab12a19e6bf492a42338a5b47bca7b00b14a7c09f5832434ac86f74
```

Fresh synthetic results are 388/400 Hey Nimmy, 350/400 Nimmy and 22/1,600
near-miss activations. Fresh real negatives are one event across 5.341547 hours
of LibriSpeech and zero across 1.111111 hours of ESC environmental recordings.
These separate trials total 6.452658 actual source hours. See
[model methodology and limits](../../WAKE_WORD_MODEL.md) and
[training evidence](../../../tools/wakeword/evidence/v3/README.md).

V2 failed: 115 false activations over 10.696556 hours. Its numerical graph
compatibility passed, which did not establish acceptable detection quality.
The [rejected evaluation](rejected-v2-evaluation.json),
[calibration](rejected-v2-calibration_exported.json),
[training selection](rejected-v2-selection.json),
[fit manifest](rejected-v2-fit_manifest.json) and
[native rejection record](v2-native-rejection-and-parity.json) preserve this.
The default runtime rejects that metadata. Explicit offline inspection printed
**NOT APPROVED FOR LIVE ACTIVATION**.

V3 training reuses the failed v2 benchmark as development data and therefore
cannot cite it as independent v3 accuracy. V3 weights/threshold were frozen
before the new 80-speaker synthetic set and new real negative corpora were
scored. The [pending-quality native record](v3-pending-quality-native-inspection.json)
also demonstrates that the same numeric graph remained blocked until the
independent final gate had actually passed. No threshold was adjusted after
the fresh final outcomes.

## Source changes and limits

Implementation locations include the root provider in `lib/main.dart`, compact
`owner_lock_gate.dart`, Settings, Voice, the app-wide wake coordinator and scope,
the shared wake lease, and native `WakeCaptureGate`, `WakeModelManifest`,
`WakeOnnxPipeline`, `NimmyWakeWordEngine`, bridge and microphone service. All
paths are under `apps/mobile`. The [source manifest](source-manifest.json) records
changed file hashes; [changed files](changed-files.txt) lists this source slice.

The app requires explicit consent, an unlocked owner, foreground activity and
permissions. Restoration does not auto-start the microphone. Each activation
is fresh, generation-bound and consumed once; actual native release precedes
command capture. Notification Stop revokes the request. Wake does not start
cloud voice automatically, does not authenticate a speaker and does not claim
background/locked operation. Command speech may use the phone provider's
internet service. Speak the wake phrase, wait for Listening, then the command;
no command pre-roll transfer exists.

No physical Android device or owner voice recordings were available for these
checks. Installation, live microphone handoff, personal pronunciation, latency,
battery, music/TV negatives, continuous household behavior and Android lifecycle
acceptance remain open. The original 90/100 personal activations and at most one
false activation in eight representative hours target remains unverified.
No whole phase or production release is declared complete.
