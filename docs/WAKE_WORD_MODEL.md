# Nimmy wake model and Android activation

Android 1.4.0 adds a separate [hands-free session and optional private centroid model](evidence/2026-12-20-hands-free.md). The base-model measurements below remain historical. They cannot be applied to a combined detector.

Base-model report, 10 December 2026. Model: **nimmy-experimental-20261210-v3**.
Status: **experimental integration; owner and physical-device acceptance pending**.

Nimmy includes a trained classifier for “Hey Nimmy” and “Nimmy”. This work trains
the wake detector. It does not train a new general-purpose language model, clone
the owner's voice, identify a speaker or supply a cloud AI endpoint. Existing
local commands, owner access and action-review controls retain their boundaries.

## Foreground-only Settings mode

1. Open and unlock Nimmy with the supported phone credential or biometric.
2. In Settings, explicitly enable **Say “Nimmy”** and allow microphone and
   notification permissions. Restoring saved consent alone does not start
   capture; use the Start control when shown.
3. Keep Nimmy open and unlocked. Wait for the active state; startup includes
   asset checks and about two seconds of audio history.
4. Say **Hey Nimmy**, wait for Voice to display **Listening**, then speak the
   command. This longer phrase performed better in the recorded synthetic test.
5. Review proposed actions. Use the notification Stop action or Settings to
   turn off wake mode. Manual mic and text remain available.

The handoff has no audio pre-roll transfer. A single uninterrupted “Hey Nimmy,
create a reminder...” can lose the command's beginning. Use the two-step
interaction above. For screen-off activation, use the separate Home control. A stopped service requires a fresh start.

## App fixes and runtime behavior

The startup error was caused by registering `OwnerLockService`, a
`ChangeNotifier`, with plain `Provider.value`. A debug assertion displayed the
service name and a large framework error. The root now uses
`ChangeNotifierProvider<OwnerLockService?>.value`. A regression boots the real
`NimmyApp` with a non-null lock service, verifies private content stays hidden,
and unlocks through the authentication boundary. The owner gate remains active.
Lock-screen and Settings instructions were shortened.

App-owned Java/Kotlin inference caches its ONNX sessions. It replaces a wrapper
whose sample scaling and session lifecycle did not match the reference frontend.
Signed PCM16 samples are cast to float without dividing by 32768. The runtime
checks hashes, tensor contracts, golden fixtures and the recorded experimental
quality gate before live activation.

One app-wide coordinator validates foreground state, owner session, native
generation, event freshness, unique event ID and conflicting voice sessions.
A single-use activation opens Voice and starts device speech only after native
wake capture has stopped and acknowledged microphone release. Stale and replayed
events cannot reopen capture. Notification Stop revokes the current requested
run and pending activation. The Settings mode suspends on lock and background. Hands-free runs can continue on the isolated public path.

Wake inference is local. Command speech recognition is separate and may use the
phone provider's network service. Wake events do not automatically start optional
LiveKit cloud voice. Recognizing a phrase does not authenticate its speaker or
approve a personal action.

## Fresh final evaluation

V3 weights and its operating point were frozen before these test outcomes were
examined. The positive/near-miss set used 80 previously unused synthetic speaker
IDs. No real owner audio was used in training or testing.

| Fresh final test | Observed result | Scope |
| --- | --- | --- |
| “Hey Nimmy” | **388/400; 97.0%** | Synthetic streaming phrase recall |
| “Nimmy” | **350/400; 87.5%** | Synthetic streaming phrase recall |
| Confusable words and other commands | **22/1,600; 1.375%** activated | Synthetic near-miss clip rate |
| LibriSpeech test-other | **1 false event / 5.341547 h; 0.1872/h** | 2,939 separate read-speech recordings |
| ESC-50 folds 4–5 | **0 false events / 1.111111 h** | 800 separate environmental recordings |
| Combined fresh negatives | **1 false event / 6.452658 h; 0.1550/h** | Sum of those two trials |
| PyTorch-to-ONNX agreement | **130 cases; max error 0.000001729** | Export numerical compatibility |
| Production Java/ORT host verification | **47 checks passed; max streaming score error 0.000000120** | Exact bundled model, frontend and reset/replay behavior |

These are observations on finite datasets, not measured owner accuracy or a
promise of one error every 6.45 hours. Zero observed environmental errors does
not establish zero risk. No new independent music/TV benchmark or continuous
household/phone trial was used.

The predeclared **experimental integration gate** required at least 80% recall
for each phrase, at most 2% near-miss clip activations, at least six real-source
audio hours, at most one false event/hour overall and for each negative corpus,
and ONNX parity within 0.0001. V3 passed. The project's more ambitious personal
target—90/100 real intended activations and at most one false activation in eight
representative hours—remains unverified. Bare-name synthetic recall is also below
90%.

### Replay and separation

The frontend processes mono 16 kHz audio in 80 ms frames. Synthetic evaluation
uses a 2.08-second silent prefix, the complete two-second waveform and a
0.48-second tail. Any activation in its 32 eligible windows counts once per clip.

Fresh real recordings reset history and cooldown per file, with the same priming
and tail policy. Only actual source duration contributes to evaluated hours.
Priming-only windows are excluded; source and tail events count separately. No
tail event occurred. These are independent streaming trials, not a continuous
household recording. Acquisition verified archives, per-file hashes, speaker
lists and boundaries before classifier scoring. Four direct frontend replays
matched cached features exactly.

All 33 LibriSpeech test-other speakers are disjoint from all 904 Piper source
speaker IDs. Transcript scanning found no literal Nimmy matches; this does not
exclude every phonetic confound. Precomputed ACAV training features lack source
speaker/recording IDs, so unknown source or pretraining overlap cannot be fully
audited.

## Training history, including failure

The frozen frontend is from openWakeWord. The classifier has 107,137 parameters:
flattened 16×96 input, three 64-unit dense blocks with layer normalization/ReLU
and training dropout, then one output. Exported scores apply sigmoid after
subtracting the calibration/development-selected operating logit. Threshold
0.5 is a chosen decision point, not a calibrated probability of user intent.

Initial synthesis produced 31,600 examples: 20,000 training positives and 8,000
near misses from 400 speaker IDs, plus separate 60-speaker calibration and
60-speaker initial test sets. Piper LibriTTS-R medium supplies the voices; the
provisional pronunciation is “nim-mee” (`n ˈɪ m i`). Augmentation varies speed,
placement, level, noise, synthetic reverberation and filtering. Another 10,400
streaming examples use only the original training speakers.

General negatives use 64,000 deterministic ACAV training rows, 8,000 separate
calibration rows and 8,000 separate initial test rows. Rows do not overlap;
source identities are unavailable, so these are not claimed speaker-disjoint.
Acquisition ranges and verified hashes are retained.

V1 was refined using streaming hard negatives. V2 improved synthetic recall but
**failed its independent benchmark: 115 false events in 10.696556 hours
(10.751/hour)**. V2 was never installed in app assets or approved for capture.
The failed evaluation is preserved.

For v3, that failed benchmark became explicitly **development/training data**.
Its difficult windows were mined during a fixed 6,000-step refinement; it is
never reported as independent v3 evidence. A fresh 80-speaker synthetic set and
new LibriSpeech/ESC-50 trials were reserved for final frozen v3 testing. Weights
and threshold were not changed after those final results.

## Model contract and release verification

| Property | Value |
| --- | --- |
| Version | `nimmy-experimental-20261210-v3` |
| Classifier size | 436,256 bytes |
| SHA-256 | `bc7fa959aab12a19e6bf492a42338a5b47bca7b00b14a7c09f5832434ac86f74` |
| Input / output | float32 `[1,16,96]` / `[1,1]` |
| ONNX format | IR 7; opset 13 |
| Audio | Mono 16 kHz PCM16; 1,280 samples per frame |
| Warmup | Suppress frames 1–24; first eligible inference at frame 25 |
| Decision | Strict score `> 0.5`; 2,500 ms cooldown |

The [bundled manifest](../apps/mobile/android/app/src/main/assets/wakeword/nimmy.metadata.json)
records hashes, provenance and actual results. The
[host verifier](../apps/mobile/android/tools/verify_wake_runtime.py) uses production
Java code and pinned ONNX Runtime 1.21.0. Its default mode rejects missing,
corrupt or quality-rejected models. The explicit offline inspection mode is
diagnostic only and cannot serve as release acceptance.

The [software evidence index](evidence/2026-12-10-wake-model/README.md) retains
the OwnerLockService reproduction, 281 passing Flutter tests, clean analyzer,
native compilation and final model verification. CI runs native checks before
Gradle packaging. Publication verifies model bytes inside the actual APK;
source filenames alone do not prove inclusion.

## Reproduction and attribution

See [training instructions](../tools/wakeword/README.md) and
[v3 evidence](../tools/wakeword/evidence/v3/README.md) for recipes, manifests,
frozen selection and raw evaluation. Training uses local CPU compute without a
paid model API; acquisition needs network access. ONNX telemetry is disabled
before initialization and through its API.

| Source | License / use |
| --- | --- |
| [openWakeWord](https://github.com/dscripka/openWakeWord) | Apache 2.0 frontend/reference; existing Google embedding credits retained |
| [Piper LibriTTS-R](https://huggingface.co/rhasspy/piper-voices/blob/main/en/en_US/libritts_r/medium/MODEL_CARD) | LibriTTS-R data CC BY 4.0; synthetic voices |
| [David Scripka's openWakeWord features](https://huggingface.co/datasets/davidscripka/openwakeword_features) | CC-BY-NC-SA-4.0 training/development negatives |
| [LibriSpeech](https://www.openslr.org/12) | CC BY 4.0; fresh evaluation only |
| [ESC-50](https://github.com/karolpiczak/ESC-50/tree/33c8ce9eb2cf0b1c2f8bcf322eb349b6be34dbb6) | CC BY-NC 3.0 with individual credits; fresh evaluation only |

The classifier is distributed conservatively under **CC-BY-NC-SA-4.0**, with its
license and credits bundled separately from the application's source license.

Remaining acceptance: independent owner utterances, Hindi/Hinglish accent,
distance/noise trials, fresh music/TV negatives, real microphone handoff and
stop/lock/background behavior, and measured latency, battery and thermals on a
named phone. Keep future adaptation recordings separate from final personal
evaluation. This work uploaded or committed no owner voice recordings.
