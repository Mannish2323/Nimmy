# F15 — Indian-accent and personal wake evaluation (proposed)

This is an additive local-only workflow. The existing experimental v3 model,
Android assets, Java runtime, native quality gate and F15 status are unchanged.
The new classifier trains from scratch on the frozen app frontend; it does not
claim to reproduce or improve v3 until an independent benchmark says so. The
existing `tools/wakeword/README.md` remains the synthetic v3 reproduction guide.
No personal audio or model is published. Wake is not identity authentication.

## Environment and local data

Use the environment in `README.md` (Python 3.12, pinned dependencies, CPU torch).
For the optional interactive microphone recorder, install `sounddevice` and the
OS PortAudio runtime. Phone recordings may instead be copied manually to a
private directory as WAV/FLAC; do not use an online conversion service.

```bash
export ORT_DISABLE_TELEMETRY=1
export OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MKL_NUM_THREADS=1
export W="$HOME/nimmy-private-wake"
mkdir -p "$W/audio"
chmod 700 "$W" "$W/audio"
python tools/wakeword/personal_manifest.py record \
  --audio-root "$W/audio" --csv "$W/recordings.csv" \
  --split train --role positive --transcript 'Hey Nimmy' \
  --speaker owner --group owner-train-day01 --accent hi-IN-Hinglish \
  --condition quiet --consent-ref local-owner-consent-01
```

Recording begins only after the explicit `RECORD` input. The result is local;
listen, reject clipping/truncation/wrong words, and set `reviewed=true` only after
review. For phone recordings add CSV rows with the same schema. Store signed or
otherwise documented consent and licenses privately; never put names, phone
numbers, transcripts, raw clips, model candidates or manifests in Git. Permission
references are local receipt IDs or public source license links, not proof by
themselves. Honor withdrawal and delete affected data/candidates. Do not collect
bystander speech or TV/music without the right to record and use it.

Suggested collection (not measured data):

| Split | Owner | Other consented Indian-accent speakers |
| --- | --- | --- |
| Train | 100 per phrase across multiple sessions | At least 20 speakers, 10 per phrase each |
| Calibration | 25 per phrase in later distinct sessions | At least 5 new speakers |
| Final test | 50 per phrase across later days | At least 10 different speakers |

Use balanced Hindi/Hinglish, Telugu, Tamil, Bengali, Marathi and other English
accents as available; speaker/region labels are voluntary and self-described.
Mix quiet, household noise, 0.5m/2m distance and normal/fast/soft speech. Do not
label a synthetic voice as a real Indian speaker. Near misses: Jimmy, Timmy,
Mimi, Mini, Nimmi-like pronunciation if judged non-target, and common commands
without Nimmy. Keep at least 100 independent near-miss clips in the final test.
For representative ambient evaluation reserve at least 8 hours of lawful fresh
negative streams including household, conversation and music/TV. Record in
contiguous files up to one hour; do not split a recording across data splits.
Avoid intentionally saying a wake phrase within the ambient streams. Owner is
allowed in multiple splits only with separate recording session IDs. All other
speech speaker IDs must be globally disjoint across splits; assign the same
pseudonym across datasets if the person is known to overlap.

## Licensed datasets and manifest

- LibriSpeech `train-clean-100` (CC BY 4.0, https://www.openslr.org/12) is a
  training-negative option. Download/extract from the official source on your
  authorized machine; verify archive integrity and retain the release/hash and
  attribution. The adapter generates a review CSV from official transcripts;
  it never silently approves the audio. Use a bounded subset for a small CPU run.
- AI4Bharat Svarah (CC BY 4.0,
  https://huggingface.co/datasets/ai4bharat/Svarah) is reserved as **fresh
  Indian-accent negative evaluation only**. Obtain it under the source terms,
  retain release and checksums, and map its actual speaker IDs, audio paths and
  transcripts into review CSV rows. Do not treat it as wake-positive data or
  train on its final-test clips. Include the authors' attribution from the card.
- Consented purpose-recorded wake phrases are the positive source. Verified
  licensed, target-free noise (e.g. ESC-50 permitted material, CC BY-NC 3.0;
  retain per-clip credits and avoid the prior v3 test/development recordings) can
  be `noise` in train only. Use new sources rather than claiming reused v3
  benchmarks are independent. Noncommercial and share-alike license obligations
  remain applicable; the candidate is private and not cleared for distribution.

```bash
python tools/wakeword/personal_manifest.py librispeech-review \
  --audio-root "$W/audio" --corpus LibriSpeech/train-clean-100 \
  --output "$W/librispeech-review.csv" --limit 200
```

Merge reviewed recording and licensed-data rows locally with one header:

```csv
path,split,role,transcript,speaker,group,accent,condition,source,source_id,license,permission_ref,owner,reviewed
phone/owner-001.wav,train,positive,Hey Nimmy,owner,owner-train-day01,hi-IN-Hinglish,quiet,consented-recording,owner-001,consented-private,local-owner-consent-01,true,false
```

The example is a schema illustration, not a supplied recording. Set `role` to
`positive`, `near_miss`, `ambient` or `noise`. For lawful personal negative
streams use `source=personal-environment`, `license=consented-private`, and
conditions `conversation`, `music-tv`, `household`. Use a truthful transcript
or a nonempty review description for ambient/noise; `non-speech` speaker is
allowed only for ambient/noise. For multispeaker room streams use a unique
session group; manually check participants are not overlapping evaluation
speakers. Supply recording IDs and source URLs/consent IDs. `from-csv` computes
SHA-256, checks paths, consent/review flags, permitted license labels, duplicate
bytes/source IDs and grouping. It cannot prove rights, transcript correctness,
speaker identities, recording circumstances, re-encoded duplicate audio or
upstream frontend pretraining independence. Review those before freezing.

```bash
python tools/wakeword/personal_manifest.py from-csv \
  --csv "$W/recordings.csv" --audio-root "$W/audio" --output "$W/manifest.jsonl"
python tools/wakeword/personal.py audit \
  --audio-root "$W/audio" --manifest "$W/manifest.jsonl" --run "$W/candidate01"
```

## Fit / freeze / evaluate

The fit stage sees only train and calibration features. Test paths/hashes and
metadata are audited but test audio is not scored or featurized during training.
The app `Frontend` verifies the existing mel/embedding SHA-256 values. Resample
mono PCM16 to 16 kHz; 1,280 samples/frame; silent prime for 26 frames; stream the
source and six tail frames. Augmentation uses train-only noise, speed, gain,
placement and short echoes; a seed makes augmentation reproducible. Multiple
instance max-window loss learns one positive event per phrase, while penalizing
negative maxima. Calibration uses the maximum negative logit, then chooses the
epoch maximizing weaker phrase recall; it never consults final scores. The
max-negative rule may be overly conservative: low calibration recall is a real
failure, not a reason to use the final test to retune. Use small data subsets
initially; the default 600-bag budgets cap train/calibration memory, 128 frames
per negative bag. Larger corpora need measured RAM and time budgets; no GPU is
required. Export uses fixed `[1,16,96]` to `[1,1]`, names `embeddings`/`score`,
float32, opset 13 / IR 7, sigmoid shifted to strict `>0.5`. Compare PyTorch to
ONNX on real calibration feature windows; freeze model, manifest, frontend and
pipeline hashes before final scoring. Do not reuse a run directory.

```bash
python tools/wakeword/personal.py fit \
  --audio-root "$W/audio" --manifest "$W/manifest.jsonl" --run "$W/candidate01" \
  --epochs 8 --threads 2 --augment-copies 2
python tools/wakeword/personal.py evaluate \
  --audio-root "$W/audio" --manifest "$W/manifest.jsonl" --run "$W/candidate01"
```

Alternatively evaluate the current exact v3 baseline without training, with
`freeze-baseline` followed by `evaluate` and a new run directory. Predeclare all
models to be evaluated before unsealing a holdout; once results are viewed, do
not tune and reuse that holdout. Subsequent refinements require fresh holdout
recordings. The scripts prevent overwrite/retry in the same run, not deliberate
reuse via a different folder. An interrupted final attempt is marked and needs
review rather than silent retry.

`evaluation.json` counts all eligible source/tail scores with the runtime's
strict threshold and 32-frame cooldown (2.5 seconds at 80ms cadence); source
hours exclude silent priming, artificial padding and tail. Reset between files,
not within a file. Report per-phrase recall, owner recall, accent and condition
slices, near-miss clip rate, per-source ambient counts and total events/hour.
The local personal gate is stricter than F15's aggregate 90/100: >=50 owner
trials per phrase and >=90% for each, >=8 hours in representative personal
streams spanning all three conditions, <=1 event across those streams, >=100
near-miss trials with <=2% activating. Svarah/public hours cannot replace
personal environment hours. These are proposed offline gates, not live device
acceptance. Record uncertainty and report failures; do not select a model on the
same final test. A successful offline gate does not mark F15 complete.

## Release boundary

Outputs are private research candidates. This workflow does not produce the
Android-admission `nimmy.metadata.json` and PCM golden fixtures, change the
bundled model, publish an APK or claim native acceptance. To promote a candidate,
extend the existing manifest/golden generator and run
`python3 apps/mobile/android/tools/verify_wake_runtime.py` against the exact
staged assets, then verify actual Android microphone handoff, lock/stop and
foreground lifecycle, distance/noise, latency, battery and thermal behavior.
Obtain explicit permission before distributing weights adapted on private voice
recordings and review every license. Existing preview stays intact.

Host tests (synthetic toy fixtures, no speech claims):

```bash
python -m pytest -q tools/wakeword/test_personal.py
```
