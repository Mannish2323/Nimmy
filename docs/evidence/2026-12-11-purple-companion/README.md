# Purple AI companion evidence — 11 December 2026

Scope: integrate the user's actual uploaded GLB as Nimmy's visual companion on
web and Android, with derived posters on compact surfaces. This is independent
of the earlier Master Control/service-upgrade evidence.

## Source and asset checks

- Source: `tripo_pbr_model_51bacd52-4760-4c7f-8ce0-ff7ad72e082e_meshopt.glb`.
- Source SHA-256: `221862ad63caf391d8f8fcd3a05d7ba8fc806a468d7f9c088a504d0fa53fc27b`.
- Runtime SHA-256: `c97da14054c156b805e82119aa866d90232af0c9784d33c72a69b1642890ae42`.
- Original: 33,566,204 bytes / 4,994,644 triangles; runtime: 6,140,260 bytes /
  99,998 triangles / 111,826 exported vertices.
- Original and simplified front renders compared visually. Final front/bust
  portraits inspected after correcting Blender's quaternion rotation mode.
- Actual final GLB: one mesh/material, three embedded PBR textures, no rig,
  no animation clips and no required decoder extensions.
- `python tools/companion/verify_assets.py`: PASS, eight identical cross-platform
  copies verified against the manifest, with geometry, bounds and texture checks.

The complete machine-readable asset provenance is
[`model-manifest.json`](../../../tools/companion/model-manifest.json).

## Local software verification

| Check | Result | Evidence |
| --- | --- | --- |
| Full web Node suite | 55 passed, 0 failed; 15 new runtime regressions | [Output](web-node-tests.txt) |
| Web lint | Exit 0 | [Output](web-lint.txt) |
| Web production build / TypeScript | Exit 0, 10 static pages | [Output](web-build.txt) |
| Offline bridge suite | 10 passed, 0 failed | [Output](offline-bridge-tests.txt) |
| Offline bundle regeneration | Byte-identical `build.cjs --check`; typecheck passes | Packaged `viewer-build.json` |
| Asset copies / geometry / materials | PASS, eight copies | [Output](asset-validation.json) |
| Native URL policy | Production policy passed 112 host assertions with existing compiler source/target 17 | Strict `--release 17` remains a hosted gate |
| Dart syntax/format | Pass; local `flutter_lints` include unresolved | Not Flutter analysis or execution |
| Actual browser rendering | Local launcher missing; official browser download returned 403 | [Offline blocker](browser-software-webgl.json), [web blocker](web-browser-local.json) |

The shared runtime review found and fixed a first-render failure followed by
false-ready. Native review found and fixed early-ready delivery before Dart
attachment, JS calls into a crashed renderer, and an inactive-camera rejection
incorrectly failing the entire viewer. The regression suites cover the relevant
runtime/controller boundaries. Physical lifecycle/GPU behavior remains separate.

## Hosted verification pending

The general workflow now requires actual Chromium software-WebGL checks for
the web and offline viewer, retaining screenshot/JSON artifacts. The Android
workflow requires the strict Java policy check, analyzer, full Flutter suite
and debug build. Those results will be recorded against the published source.
Earlier APK artifacts predate this model and must not be described as containing
Purple AI.

## Acceptance boundaries

- Browser software-WebGL proves GLB decoding/rendering and controls only in that
  tested browser environment; it is not physical Android acceptance.
- Native/Flutter host tests use fake platform/method-channel surfaces where
  noted. They do not measure Android GPU behavior or touch responsiveness.
- A debug APK proves compilation/package generation. It does not prove install,
  update compatibility, phone WebView support, lock/overlay behavior or battery.
- No skeleton, facial rig, animation clips, walking or lip-sync are claimed.
- Opening the viewer must not change assistant state or activate voice/actions.
- Feature remains `IN_PROGRESS` until the physical acceptance checklist is run.
