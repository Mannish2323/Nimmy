# Nimmy v3 — recorded experimental model evidence

**Status: passed the declared experimental preview gate. Physical Android and owner-voice validation remain incomplete.**

This is a trained wake-word classifier for **“Nimmy” and “Hey Nimmy”**. It does not retrain a general-purpose reasoning model or authenticate the speaker. The model was frozen before its fresh final test was scored.

## Fresh final results

| Measurement | Result |
|---|---:|
| “Nimmy” streaming recall | **350 / 400 — 87.5%** |
| “Hey Nimmy” streaming recall | **388 / 400 — 97.0%** |
| Previously unused synthetic speakers | **80** |
| Deliberate near-miss clips activated | **22 / 1,600 — 1.375%** |
| LibriSpeech test-other false events | **1 / 5.341547 source hours — 0.187212/hour** |
| ESC-50 folds 4–5 false events | **0 / 1.111111 source hours** |
| Combined fresh real negative recordings | **1 / 6.452658 source hours — 0.154975/hour** |
| Tail-only false events | **0** |
| PyTorch versus fixed ONNX numerical parity | **130 cases; maximum absolute error 0.000001728535** |
| Production Java/ONNX Runtime 1.21 host checks | **47 passed against the approved bundled assets** |

The final result is [evaluation.json](evaluation.json), distinct from the earlier [exported calibration result](calibration_exported.json). Calibration selected the model and operating threshold. The fresh final result did not change either.

The independent native checks used the normal quality-admission path, with no rejected-model inspection override. Their [commands, raw output and implementation scope](../../../../docs/evidence/2026-12-10-wake-model/README.md) remain separate from the accuracy benchmark. They establish host numerical and lifecycle logic checks, not a physical Android result.

The acceptance rule was recorded in [frozen.json](frozen.json) before fresh test scoring: at least 80% recall for each phrase, at most 2% near-miss clip activations, at most one false event per source-hour both overall and for each negative corpus, at least six real source-audio hours and ONNX parity within `1e-4`. The aspirational 90% recall for the bare word “Nimmy” was not achieved.

## What the negative test measures

The fresh test consists of **2,939 LibriSpeech test-other recordings** and **800 ESC-50 environmental recordings**, with a combined original duration of 23,229.570125 seconds. Each recording was separately streamed after a 2.08-second silent priming prefix. Every source-audio frame was retained. The priming-only classifier window was excluded, source and 0.48-second tail activations were counted, and the false-event denominator contains only original audio duration. The runtime's 2,500 ms cooldown corresponds to 32 frames at the 80 ms cadence and resets between independent recordings.

This is an independent speech/environmental benchmark. It is **not** a continuous household recording, a physical phone-microphone trial or a fresh music/television test. Artificial priming, frame padding and tails are separately accounted for in [independent_features_manifest.json](independent_features_manifest.json).

The acquisition pipeline did not load a classifier. It verified archive identities, all 3,739 original audio hashes, feature/index hashes, complete source boundaries and finite features. Four boundary recordings matched direct streaming through the actual frozen frontend with **zero numerical error**. Literal target-name matches in all official LibriSpeech transcripts were zero. The 33 LibriSpeech test-other speaker IDs were disjoint from all 904 source-speaker IDs in the Piper voice configuration. See [independent_verification.json](independent_verification.json) and [independent_acquisition_manifest.json](independent_acquisition_manifest.json).

## Preserve the v2 failure

The [v2 failed evaluation](v2_failed_evaluation.json) remains part of this record. V2 detected the synthetic phrases reasonably well but produced **115 false events in 10.696556 hours**, or **10.751124/hour**, on its then-independent openWakeWord negative benchmark. It was rejected for app activation.

After that failure, the entire former benchmark was explicitly reclassified as **development and training data for v3**. V3 mined the previous failure regions, their surrounding contexts and diverse general windows from that stream. Its success on those reused features is not an independent validation result. The fresh speaker IDs and the new LibriSpeech/ESC-50 corpora provided the final independent check instead. Unknown source overlap within the large upstream ACAV corpus cannot be exhaustively audited because its source recording IDs are unavailable.

## Training lineage and actual data

| Stage | Actual work | Selection and time |
|---|---|---|
| Base synthetic generation | 20,000 positive training clips and 8,000 near misses from 400 synthetic speakers; separate 60-speaker calibration and 60-speaker original test splits | 31,600 clips total; 398.93 seconds |
| Base classifier | Dense 64-unit network with two blocks; 64,000 ACAV negative windows | 8,000 steps executed; selected step 7,000; 90.50 seconds |
| Streaming refinement | 2,400 additional positive and 8,000 near-miss realizations from the same 400 training speakers; no additional independent speakers | Context generation 175.25 seconds; 5,000 steps executed, selected 4,500; refinement 63.57 seconds |
| V3 development refinement | Same positive/near-miss sources, original ACAV negatives and the now-development former benchmark; 4,069 previous failure-context windows plus diverse/hard windows | 6,000 steps executed and selected; 136.36 seconds |
| Fresh synthetic test | 800 positives and 1,600 near misses from the 80 previously unused speaker IDs | 33.18 seconds generation; no classifier used during generation |
| Fresh real negative preprocessing | Complete LibriSpeech test-other plus ESC-50 folds 4–5 | 78.75 seconds feature extraction; no classifier used |

Execution was CPU-only. The recorded Python/package versions are in [environment.json](environment.json), the original data configuration is in [base_config.json](base_config.json), and the additional recipes are [v2_recipe.json](v2_recipe.json) and [v3_recipe.json](v3_recipe.json). All voice examples are synthetic; no owner recordings were used.

## Exported model contract

| Item | Value |
|---|---|
| Model version | `nimmy-experimental-20261210-v3` |
| Input | `float32[1,16,96]`, named `embeddings` |
| Output | `float32[1,1]`, named `score` |
| ONNX | Opset 13, IR 7 |
| Threshold comparison | Strict `score > 0.5` |
| Operating logit subtracted before sigmoid | `3.8229386670684815` |
| Startup suppression | First 24 frames; first eligible frame is 25 |
| Audio frontend | Mono 16 kHz signed PCM16 amplitudes, 1,280 samples per frame |

The sigmoid shift makes 0.5 the calibration/development-selected operating point. It does not turn the score into a calibrated probability of user intent. The real bundled frontend matched upstream openWakeWord in four batch cases and 40 streaming frames with zero maximum error; see [frontend_verification.json](frontend_verification.json).

The model, golden fixture and metadata hashes are in [artifact_hashes.json](artifact_hashes.json). The app metadata stays compact and references the full evidence instead of embedding thousands of source-recording rows.

## Recheckable commands

From the repository root, after creating the documented environment and training work directory:

```bash
python tools/wakeword/verify_training.py --work-dir WORK --upstream-source OPENWAKEWORD_SOURCE
python tools/wakeword/train_nimmy.py generate --work-dir WORK
python tools/wakeword/cache_streaming.py --work-dir WORK --workers 6
python tools/wakeword/fit_nimmy.py fit --work-dir WORK
python tools/wakeword/generate_training_stream.py --work-dir WORK --workers 6
python tools/wakeword/refine_streaming.py --work-dir WORK --steps 5000 --learning-rate 0.0002 --select
python tools/wakeword/fit_nimmy.py evaluate --work-dir WORK
python tools/wakeword/prepare_fresh_holdout.py --work-dir WORK --workers 6
python tools/wakeword/cache_streaming.py --work-dir WORK/fresh_eval --workers 6 --splits test
python tools/wakeword/refine_development_v3.py --work-dir WORK --steps 6000
python tools/wakeword/evaluate_v3.py export --work-dir WORK
python tools/wakeword/evaluate_v3.py evaluate --work-dir WORK
```

`WORK` and `OPENWAKEWORD_SOURCE` are placeholders for local paths. Acquisition commands, pinned dependencies and telemetry controls are in the [training README](../../README.md). Full training histories and summary manifests are retained here. The full source-audio and feature indices are not distributed here. `acquire_independent_eval.py` regenerates them locally from pinned public sources, and their original hashes remain in the public acquisition and feature manifests. The small final per-recording classifier results remain losslessly compressed as `fresh_negative_recording_results.jsonl.gz`. Audio and bulk feature arrays are reproducibly acquired/generated and are not bundled in this evidence directory.

## Remaining validation and permissions

The target pronunciation remains the provisional “nim-mee” (`n ˈɪ m i`). There is no real-owner recall result, no phone-microphone accuracy result, and no verified physical-device battery or background lifecycle measurement. Fresh music/TV false activations remain unmeasured. The reported rates describe these datasets and do not guarantee future behaviour.

The classifier detects phrases, not identity. Explicit microphone consent, the visible microphone foreground-service notification, owner/device authentication for protected actions, audio-lease coordination, suspension during conflicting audio work and manual microphone fallback remain required.

The classifier is distributed conservatively under **CC-BY-NC-SA-4.0**, with the official openWakeWord negative-data and frontend credits. Piper LibriTTS-R's underlying speech dataset is CC BY 4.0. Fresh LibriSpeech evaluation is CC BY 4.0; ESC-50 evaluation is CC BY-NC 3.0 with individual source credits retained in the locally regenerated audio index and linked upstream license. The fresh evaluation corpora were not used for training this frozen v3 model.
