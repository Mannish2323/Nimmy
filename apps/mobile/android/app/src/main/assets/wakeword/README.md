# Nimmy experimental wake classifier

This directory contains `nimmy-experimental-20261210-v3`, trained for **Hey
Nimmy** and **Nimmy**, its versioned manifest and real numerical golden fixtures.
It is a wake detector, not owner authentication or a general reasoning model.
No owner recordings were used.

| Asset | Purpose |
| --- | --- |
| `nimmy.onnx` | Trained float32 `[1,16,96]` to `[1,1]` classifier; IR 7 / opset 13 |
| `nimmy.metadata.json` | Contract, SHA-256 values, provenance and measured evaluation |
| `nimmy.golden.json` | Real classifier and PCM-to-score cases for JVM verification |

The app owns the cached ONNX frontend: raw signed PCM16 at 16 kHz, 1,280 samples
per frame, existing mel/embedding assets and 16 embedding frames. Classification
starts at frame 25, with a strict score above 0.5 and a 2,500 ms cooldown. The
score is not a calibrated probability of intent. UI code cannot override the
manifest's operating point.

Runtime verifies assets, digests, tensors, numerical fixtures and the recorded
experimental quality gate before capture. Invalid or rejected models remain
unavailable; manual mic/text stay usable. From the repository root, run:

```bash
python3 apps/mobile/android/tools/verify_wake_runtime.py
```

Detection needs explicit owner-scoped Settings opt-in, microphone/notification
permissions, an unlocked owner session and a resumed app activity. Restoring
consent does not start capture. Notification Stop revokes the current run;
backgrounding or locking suspends it. No boot, lock-screen or persistent
background wake behavior is promised.

Say **Hey Nimmy**, wait for Voice to show **Listening**, then speak the command.
The coordinator acknowledges wake-microphone release before command capture.
It does not preserve a command spoken continuously after the wake phrase.
Device command speech may use the phone provider's internet service, even though
wake inference is local.

Fresh test: Hey Nimmy 388/400 (97.0%); Nimmy 350/400 (87.5%); near misses
22/1,600 (1.375%); one false event across 6.452658 hours of separate real speech
and environmental recordings. Positive voices are synthetic. Owner, physical
phone, music/TV, battery and continuous household acceptance remain unverified.

See `docs/WAKE_WORD_MODEL.md` and `tools/wakeword/evidence/v3/README.md` at the
repository root for methods, rejected experiments, attribution and raw results.
Classifier weights are CC-BY-NC-SA-4.0; the full license and credits are in the
parent asset directory, separate from the app's source license.
