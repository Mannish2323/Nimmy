# Experimental Nimmy wake-word training

This pipeline trains a real binary classifier for **“Nimmy” and “Hey Nimmy”** on top of the existing openWakeWord speech frontend. It does not retrain Nimmy's reasoning model, create an owner voice clone, or authenticate the speaker.

The generated model is a candidate until its recorded evaluation and Android numerical parity checks pass. Training scripts never copy it into application assets automatically. Physical-device and owner-pronunciation validation remain separate requirements.

## Recorded result: experimental v3

The frozen `nimmy-experimental-20261210-v3` model passed the declared preview evaluation gate:

| Fresh final evaluation | Observed result |
|---|---:|
| “Nimmy”, previously unused synthetic speakers | 350 / 400 detected — **87.5%** |
| “Hey Nimmy”, previously unused synthetic speakers | 388 / 400 detected — **97.0%** |
| Deliberately confusing near-miss clips | 22 / 1,600 activated — **1.375%** |
| LibriSpeech test-other read speech | 1 false event / 5.34155 source hours |
| ESC-50 environmental recordings, folds 4–5 | 0 false events / 1.11111 source hours |
| Both fresh negative corpora | **1 false event / 6.45266 source hours** |

These negative recordings were independent, separately primed streaming trials; they were not an uninterrupted household recording or a physical Android microphone test. Artificial priming and tails are excluded from the source-hour denominator, while tail activations are conservatively counted. The 90% aspiration for the bare phrase was **not** met. Real owner speech, fresh music/TV audio, phone lifecycle and battery behaviour remain unverified.

The exact approved bundled assets also passed **47 production Java/ONNX Runtime host checks** through the normal quality gate. See [the software verification record](../../docs/evidence/2026-12-10-wake-model/README.md); this host result does not substitute for a real Android microphone test.

The preceding **v2 model failed**: 115 false events over its then-independent 10.6966-hour benchmark, approximately 10.75/hour. That result is preserved. After the failure, those features were explicitly reclassified as **v3 development and training data**. They are not independent evidence for v3. The new final test used 80 previously unused synthetic speaker IDs, LibriSpeech test-other and ESC-50 folds 4–5, with model weights and threshold frozen before scoring. See [the complete v3 evidence](evidence/v3/README.md).

## What is trained

The frozen frontend consumes mono 16 kHz signed PCM16 amplitudes. It uses the app's checked-in `melspectrogram.onnx` and `embedding_model.onnx`, verifies their SHA-256 hashes, and produces 96-dimensional embeddings every 80 ms. The classifier accepts `float32[1,16,96]` and exports a single sigmoid score `float32[1,1]` in ONNX opset 13.

The classifier is a small dense neural network: flatten, 64-unit linear layer, layer normalization, ReLU, two 64-unit blocks and a one-unit output. Dropout is active during training only. The exported sigmoid subtracts the calibration-selected operating logit, so **0.5 corresponds to that measured operating point**. Its score is not a calibrated probability of user intent.

Default synthetic data contains:

| Split | Positive clips | Near-miss clips | Distinct synthetic speakers |
|---|---:|---:|---:|
| Training | 20,000 | 8,000 | 400 |
| Calibration | 600 | 1,200 | 60 |
| Final test | 600 | 1,200 | 60 |

Synthetic speaker IDs do not overlap between splits. Both target phrases have equal positive counts. Near misses include names such as Jimmy, Timmy, Kimmy, Mimi, Mini and ordinary commands without the wake phrase. Seeded augmentation varies placement, speaking speed, volume, noise, a synthetic room response and optional frequency filtering.

General negative examples are exact, deterministic row samples from the official openWakeWord ACAV100M feature corpus: 64,000 training, 8,000 calibration and 8,000 original v2 test rows. Their source rows do not overlap. Source speaker/recording identity is unavailable, so these ACAV splits are **not claimed to be speaker-disjoint**. The 10.6966-hour benchmark was reserved for v2 final evaluation, failed that evaluation, and subsequently became v3 development/training data. Its former test designation must not be carried forward into v3 claims.

## Reproduce a run

Use Python 3.12 and a local work directory outside the tracked source tree. No paid compute or API key is needed. The recorded run used CPU-only PyTorch, six speech-generation workers and two classifier-training threads.

```bash
python3.12 -m venv /path/to/nimmy-training/.venv
source /path/to/nimmy-training/.venv/bin/activate
python -m pip install torch==2.15.0+cpu --index-url https://download.pytorch.org/whl/cpu
python -m pip install -r tools/wakeword/requirements.txt
export ORT_DISABLE_TELEMETRY=1
export OPENBLAS_NUM_THREADS=1
export OMP_NUM_THREADS=1
export MKL_NUM_THREADS=1

python tools/wakeword/download_voice.py --output /path/to/nimmy-training/downloads
python tools/wakeword/data_sources.py --output /path/to/nimmy-training/negative_data
python tools/wakeword/train_nimmy.py configure --work-dir /path/to/nimmy-training --workers 6
python tools/wakeword/train_nimmy.py generate --work-dir /path/to/nimmy-training
python tools/wakeword/cache_streaming.py --work-dir /path/to/nimmy-training --workers 6
python tools/wakeword/fit_nimmy.py fit --work-dir /path/to/nimmy-training
python tools/wakeword/generate_training_stream.py --work-dir /path/to/nimmy-training --workers 6
python tools/wakeword/refine_streaming.py --work-dir /path/to/nimmy-training --select
python tools/wakeword/fit_nimmy.py evaluate --work-dir /path/to/nimmy-training

# Preserve the v2 result, then train against its explicitly reused development data.
python tools/wakeword/prepare_fresh_holdout.py --work-dir /path/to/nimmy-training --workers 6
python tools/wakeword/cache_streaming.py --work-dir /path/to/nimmy-training/fresh_eval --workers 6 --splits test
python tools/wakeword/acquire_independent_eval.py \
  --output /path/to/nimmy-training/independent_eval \
  --tts-config /path/to/nimmy-training/downloads/en_US-libritts_r-medium.onnx.json \
  --workers 6
python tools/wakeword/refine_development_v3.py --work-dir /path/to/nimmy-training --steps 6000
python tools/wakeword/evaluate_v3.py export --work-dir /path/to/nimmy-training
python tools/wakeword/evaluate_v3.py evaluate --work-dir /path/to/nimmy-training
```

The explicit `ORT_DISABLE_TELEMETRY=1` setting follows [ONNX Runtime's documented privacy control](https://github.com/microsoft/onnxruntime/blob/main/docs/Privacy.md). The scripts also set it before importing the runtime and disable telemetry through its API. Speech generation, feature extraction, fitting and evaluation use local files; only the explicit acquisition commands need internet access.

The streaming refinement stage preserves the initial candidate under `experiments/v1`. It adds 10,400 synthetic streaming realizations: 8,000 near misses and 2,400 positives from the same 400 training speakers, **zero additional independent speakers**. It periodically mines each training clip's highest-scoring window and fine-tunes for 5,000 steps. This addresses partial-word contexts absent from a full-clip classifier. `--select` copies the selected local candidate only when calibration recall meets the preview gate; it does not install anything in the app. The final test is still untouched at selection time.

V3 preserves v2's final result under `experiments/v2/final_result`, then mines the former benchmark's failure contexts and diverse negative windows. It fine-tunes for 6,000 steps, with checkpoint and threshold selection using development data and the existing calibration set only. Fresh holdout generation and real-audio acquisition never run a classifier. `evaluate_v3.py export` freezes model/checkpoint hashes and verifies the exact exported calibration before any fresh final scores are computed. `evaluate_v3.py evaluate` checks those hashes and refuses to overwrite an existing final evaluation. V3 assets are produced in `experiments/v3/candidate`.

To verify the feature implementation independently against upstream:

```bash
git clone https://github.com/dscripka/openWakeWord.git /path/to/openWakeWord
git -C /path/to/openWakeWord checkout 368c03716d1e92591906a84949bc477f3a834455
python tools/wakeword/verify_training.py \
  --work-dir /path/to/nimmy-training \
  --upstream-source /path/to/openWakeWord
```

`generate` can reuse completed shards. Use a fresh work directory when changing seeds, split definitions, augmentation, worker count or training configuration. Model binaries, downloaded corpus ranges, checkpoints and synthetic audio stay in the chosen work directory. Raw owner recordings are neither requested by these scripts nor uploaded anywhere.

## Evaluation and evidence

Calibration uses only calibration speakers and calibration ACAV rows. It chooses an operating logit from the maximum general-negative calibration score and the 99th percentile of near-miss replay maxima, then selects a checkpoint using the weaker of the two phrase recalls. It never reads final test outcomes to select weights or threshold.

Calibration and test speech are replayed through the exact streaming frontend with a 2.08-second silent prefix, the complete two-second synthetic waveform and a 0.48-second tail. One activation anywhere in the 32 eligible replay windows counts once per clip. Runtime history is deterministic: initial mel history is ones, embedding history is zeros, and classification is suppressed for the first 24 frames. Frame 25 is the first eligible frame after two seconds of real audio.

V2 evaluation separately recorded full-clip and streaming recall, near-miss activations, source-disjoint ACAV windows and events on every 80 ms step of the original continuous feature benchmark. V3 final evaluation uses the fresh data described above. Event counting uses the app's 2,500 ms cooldown, which means 32 frames at this cadence, with the strict comparison `score > 0.5`.

Generated evidence includes:

- `config.json`, `environment.json`, `downloads/voice_manifest.json`.
- `synthetic/manifest.json`, exact speaker/example records and a streaming replay manifest.
- `negative_data/manifest.json`, downloaded-range receipts, `verification.json` and acquisition log.
- `frontend_verification.json`, comparing real local ONNX results with upstream.
- `candidate/training_history.json`, `calibration.json`, `fit_manifest.json` and `evaluation.json`.
- `candidate/nimmy.onnx`, `nimmy.metadata.json` and `nimmy.golden.json`.
- `experiments/v2/final_result/`: the original failed v2 evaluation and model artifacts.
- `experiments/v3/candidate/`: the frozen v3 model, golden fixtures, compact metadata and fresh final evaluation.
- `independent_eval/`: source receipts, transcript/speaker independence checks, actual audio durations, complete per-recording feature boundaries and hash/direct-stream verification.

These are local generated outputs. The full source-audio and feature indices are not distributed in this repository. `acquire_independent_eval.py` regenerates them locally from pinned public sources; the public acquisition and feature manifests retain their hashes, source revisions, durations, split definitions and verification summaries. The small per-recording classifier-result file remains in the [published v3 evidence](evidence/v3/README.md).

The metadata records model/front-end/golden hashes, training data provenance, the selected logit shift, threshold and actual test results. The golden file contains real classifier tensors and full PCM-to-score streaming cases for independent JVM/Android runtime parity checks. Never substitute randomly named or unrelated pretrained weights.

The **experimental integration gate** requires at least 80% fresh synthetic streaming recall for each phrase, at most 2% near-miss replay activations, at most one false event/source-hour both overall and for each fresh negative corpus, at least six hours of real negative source audio, ONNX numerical parity within `1e-4`, and a positive streaming golden case. These are explicit preview gates, not a production-quality or physical-device guarantee. The upstream 0.2 false events/hour objective remains a target; a measured sample rate does not guarantee future real-world behaviour.

## Licensing and attribution

Keep model/data provenance separate from the application's source-code license:

| Component | Provenance / license |
|---|---|
| Frozen frontend and reference algorithm | [openWakeWord](https://github.com/dscripka/openWakeWord), Apache 2.0; existing app notices include the Google embedding attribution |
| Synthetic voice | [Piper LibriTTS-R medium model card](https://huggingface.co/rhasspy/piper-voices/blob/main/en/en_US/libritts_r/medium/MODEL_CARD); underlying LibriTTS-R dataset CC BY 4.0 |
| Negative features | [David Scripka's official openWakeWord features](https://huggingface.co/datasets/davidscripka/openwakeword_features); CC-BY-NC-SA-4.0 |
| Candidate classifier | Distributed conservatively under CC-BY-NC-SA-4.0 with data and frontend credits |
| Fresh speech evaluation | [LibriSpeech test-other](https://www.openslr.org/12), CC BY 4.0; evaluation only |
| Fresh environmental evaluation | [ESC-50](https://github.com/karolpiczak/ESC-50), CC BY-NC 3.0 with individual clip attributions; folds 4–5, evaluation only |

The voice model and dataset are downloaded from pinned revisions with SHA-256 verification. The full 17.28 GB training corpus is not downloaded: the manifest distinguishes its published source hash from the verified hashes of the sampled range bytes.

## Remaining personal validation

The provisional target pronunciation is “nim-mee”; generated Piper phonemes are `n ˈɪ m i`. No owner recordings have been used. Before calling the model reliable for its owner, test independent real recordings of both phrases, ordinary speech, confusable names, different distances and room/noise conditions on the actual Android device. Keep adaptation recordings separate from the final personal test set.

Wake-word recognition does not establish speaker identity. Preserve explicit microphone consent, visible microphone service notification, owner/device authentication for protected actions, suspension while Nimmy speaks or records, and the manual microphone fallback.
