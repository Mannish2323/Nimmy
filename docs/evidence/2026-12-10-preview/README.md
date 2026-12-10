# Actual Flutter render preview

These PNGs were rendered from the production `VoiceScreen` and shared
`NimmyOrbWidget` at source commit `6b1d788fc61dfadbe6552ec74fdee4aa8afbe8f0`.
They are Flutter widget pixels, not image-generator mockups or photos of a phone.

- Empty local repository and no AI endpoint.
- Preview-only voice/wake gateways cannot start microphone, TTS or wake inference.
- Still capture uses reduced motion and bundled Roboto/Material icon fonts.
- Owner gate is outside the directly rendered screen; this capture does not test
  Android authentication or represent a private data session.
- A successful capture proves rendering only. Actual audio, animation frame rate,
  device battery and accessibility acceptance remain separate checks.

Root inspected both images for readable text, complete controls, visible droplet
separation and overflow. No clipping or overflow was observed in these two sizes.

[Voice screen](nimmy-voice-idle-actual.png) — 860×1864.
[Droplet renderer](nimmy-droplet-idle-actual.png) — 1200×1200.
[Fixture metadata](capture-context.json).
[Raw capture log](../raw/2026-12-10-recovery-render.txt).

The single temporary capture case is excluded from the 260 regression-test total.
To reproduce from `apps/mobile` with the pinned SDK, run:

```sh
CI=true BOT=true NIMMY_PREVIEW_DIR=/tmp/nimmy-render \
  flutter --suppress-analytics test --no-pub --reporter expanded \
  ../../docs/evidence/2026-12-10-preview/render_reconstructed_voice_test.dart
```

![Production VoiceScreen in preview fixture](nimmy-voice-idle-actual.png)
