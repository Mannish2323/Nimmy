# Wake runtime host checks

Run from the repository root:

```sh
python3 apps/mobile/android/tools/verify_wake_runtime.py
```

The script compiles the **production** Java model pipeline and capture-authority
gate, then uses ONNX Runtime CPU **1.21.0**, matching the Android dependency
version, to run the bundled model and golden fixtures. Dependencies come from
Maven Central and have pinned SHA-256 values. The Java telemetry environment is
disabled before process startup; the production pipeline also calls
`OrtEnvironment.setTelemetry(false)` before creating sessions.

Checks cover classifier shape/output/hash preflight, actual raw PCM16 → mel →
embedding → classifier parity with the trainer's Python fixtures, deterministic
resume/reset, startup warmup, rejected corrupt/empty classifier assets, owner and
foreground requirements, stale starts after revocation, and audio-release
ownership. A revoked generation cannot falsely acknowledge recorder cleanup or
free a newer owner's audio lease.

`--gates-only` permits the authority and PCM conversion subset while training
assets are being generated. Its output explicitly says model parity was **not
run**. CI acceptance uses the full command, which fails if any model/metadata/
golden artifact is missing or inconsistent.

Live activation and the default CI test additionally require
`evaluation.experimental_integration_gate.passed` to be the JSON boolean `true`.
A missing or failed quality gate is rejected even if graph hashes and numerical
fixtures are valid. `--inspect-rejected-candidate --assets PATH` can run **offline numerical
inspection** of a rejected training candidate without changing its metadata. It
prints that the result is not model acceptance; it does not start a microphone or
enable the candidate in the app. Never use that option as the CI acceptance gate.

The host checks execute no Android microphone, Activity, foreground service,
permission dialog, or phone power-management behavior. They are not a substitute
for an Android build and physical-device testing. They also do not measure wake
recall or false activations; those belong to the training evaluation and device
recordings.

## Streaming contract

- 16 kHz mono signed PCM16; one 1,280-sample frame per call.
- Preserve signed sample amplitudes when converting to float32.
- Keep 480 prior samples; the mel graph sees 1,280 samples initially and 1,760
  subsequently, yielding five then eight mel frames.
- Transform mel values with `value / 10 + 2`; keep the latest 76 × 32 values.
- Generate one 96-value embedding each frame and keep the latest 16 embeddings.
- Reset with empty audio, mel ones, and embedding zeros. Suppress scores for the
  first 24 frames; frame 25 has a complete real audio context for all embeddings.
- Compare the sigmoid score strictly above the manifest threshold; retain its
  2,500 ms cooldown across a pause/resume in the same engine.

The feature contract follows the Apache-2.0 [openWakeWord AudioFeatures source](https://github.com/dscripka/openWakeWord/blob/main/openwakeword/utils.py).
Startup uses a documented deterministic warmup instead of random initial
embeddings. Training fixtures and evaluation must use the same startup policy.
