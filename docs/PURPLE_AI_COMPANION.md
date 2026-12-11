# Purple AI: Nimmy ka uploaded 3D companion

The character is the user's supplied Tripo PBR model. The shipped geometry,
textures, full-body poster and portrait all come from that asset. The model is
part of the visual companion; the existing assistant controller still owns
listening, thinking, speaking, tools and account state.

## Kahan dikhega aur kaise chalega?

| Surface | Behavior |
| --- | --- |
| Web dashboard / main HUD | Actual local GLB, one Three.js canvas, rotate/zoom/reset controls, keyboard and horizontal drag. |
| Web Studio | Actual model preview with effective motion and battery controls. |
| Web floating companion | Small portrait rendered from this model; it does not allocate another WebGL renderer. |
| Android companion screen (`/companion`) | Interactive GLB in an offline bundled viewer. Flutter owns controls and real assistant state. |
| Mobile Voice, Studio preview and in-app bubble | Small portrait from the same model, with the existing actual state and audio-level contract. |
| Android floating overlay | Native bitmap portrait for the Purple AI appearance; no persistent 3D renderer in an overlay. |

New appearance settings default to Purple AI. A valid saved classic appearance
is retained and remains selectable in mobile Studio. Rendering this character
does not start a microphone, wake session, cloud chat or tool action.

Model loading has its own loading/ready/error state. It does not change idle
into thinking or fabricate speech. A loading or failed 3D renderer shows the
actual model poster; Retry attempts a new renderer. Unsupported platforms show
the portrait and explanation. Back and Home remain available.

## Original aur runtime model

| Property | Uploaded source | Shipped model |
| --- | ---: | ---: |
| GLB bytes | 33,566,204 | 6,140,260 |
| Triangles | 4,994,644 | 99,998 |
| Vertices | 2,580,249 | 111,826 after glTF UV/normal seam splitting |
| Base color texture | 4096 × 4096 | 2048 × 2048 JPEG |
| Roughness/metallic texture | 4096 × 4096 | 1024 × 1024 JPEG |
| Normal texture | 4096 × 4096 | 1024 × 1024 PNG |
| Rig / animation clips | None / 0 | None / 0 |
| Required compression decoder | Meshopt | None |

The runtime GLB is about 81.7% smaller by file size and has about 98% fewer
triangles. These are asset-size/geometry measurements, not phone frame-rate,
battery-life or load-time claims. One mesh and the original three-texture PBR
material are retained. Texture resizing and simplification are lossy, so the
original upload remains the source of truth for future detailed renders.

The real-model poster is 768 × 1024 (57,166 bytes WebP); the bust portrait is
512 × 512 (41,140 bytes WebP). Both have transparent backgrounds. The model
faces +Z in glTF coordinates, uses +Y up, and has its feet at Y=0.

The source has no skeleton or facial shape keys. Current motion is bounded
whole-character rotation, gentle sway/float and actual audio-level response.
Walking, hand gestures, expressions and lip sync require a rigged asset and
animation work. Legacy SVG hats, eyes and moods are not applied to this GLB.

## Runtime aur files ka dictionary

| File / directory | Responsibility |
| --- | --- |
| `apps/web/src/lib/purpleCompanionRuntime.ts` | Framework-neutral GLB loader, camera, lighting, state/motion, pause, cleanup and failure handling. |
| `apps/web/src/components/PurpleCompanionView.tsx` | Lazy web renderer, poster fallback, accessible controls and retry. |
| `apps/web/src/components/PurpleCompanionPoster.tsx` | Lightweight real-model poster/portrait for small surfaces. |
| `apps/web/src/lib/orbState.ts` | Lightweight state labels and asset paths without importing Three.js. |
| `packages/companion-viewer/` | Small Android browser adapter, bounded native protocol and reproducible offline bundle build. |
| `apps/mobile/lib/features/companion/` | Flutter viewer screen, native controller and state synchronization. |
| `apps/mobile/lib/features/nimmy_orb/purple_companion_portrait.dart` | Compact portrait preserving actual app-state semantics. |
| `apps/mobile/android/app/src/main/assets/companion/` | Packaged viewer script/HTML, GLB, poster/portrait and license/provenance. |
| `apps/web/public/models/` | Same GLB and pictures served by the web app. |
| `tools/companion/model-manifest.json` | Source checksum, preparation parameters, runtime counts, texture metadata and identical-copy hashes. |
| `tools/companion/verify_assets.py` | Standard-library CI check of all eight asset copies, checksums, embedded resources, geometry and texture budgets. |

The Android viewer loads only packaged resources from its fixed local origin.
Its bridge accepts bounded visual state and camera commands. It receives no
message text, tokens, task records, account details or tool authority. The bundle
contains the existing locked Three.js dependency and requires no CDN. The
native overlay reads the small portrait separately.

Motion stops when inactive, hidden, offscreen, zero-sized or when reduced-motion
settings request it. Normal motion is capped at 30 renders per second; battery
mode uses 15 and a lower pixel ratio. These are scheduling limits. The device
may render more slowly. Explicit camera changes still render a new still view.
Leaving or replacing the view releases owned geometry, material, texture,
image-bitmap, environment, renderer and event resources.

## Rebuild from the original upload

Asset preparation uses Blender 4.3.2, the Meshopt decoder already locked with
`three@0.186.0`, and Pillow only for PNG-to-WebP encoding. Install the web app's
locked dependencies with `npm ci` before preparing or bundling. CI does not
need Blender, Pillow or the original 33 MB file to verify shipped assets.

From the repository root, choose a separate scratch output directory:

```bash
node tools/companion/decode_meshopt.mjs ORIGINAL.glb WORK/source-decoded.glb
blender -b --factory-startup -t 4 --python tools/companion/prepare_model.py -- WORK/source-decoded.glb WORK 100000
blender -b --factory-startup -t 4 --python tools/companion/finalize_model.py -- WORK/optimized-unoriented.blend WORK/final
```

Inspect the original and optimized angle renders. For this source, `source-90`
is the front. The finalize script explicitly changes Blender's quaternion
rotation mode to Euler, rotates the character by -90 degrees around Z, grounds
and centers it, exports its GLB, and renders its frontal poster and bust.
Inspect those final portraits before installation:

```bash
python tools/companion/install_assets.py ORIGINAL.glb WORK
python tools/companion/verify_assets.py
node packages/companion-viewer/build.cjs
node --test packages/companion-viewer/tests/*.test.ts
node packages/companion-viewer/build.cjs --check
```

The `--check` bundle build compares committed output against fresh deterministic
output and locked source/dependency/asset hashes. Regenerate it after changing
the shared runtime, adapter or model/poster. Retain the bundled MIT notice.

## Work done aur baaki work

The supplied model has been decoded, simplified, oriented, exported, rendered
and installed across the web and Android asset paths. Source-vs-simplified
front renders and final portraits have been visually inspected. The exact
verification results and hosted build are tracked in
[the Purple AI evidence](evidence/2026-12-11-purple-companion/README.md).

Physical Android WebView compatibility, rotate/zoom touch behavior, app-lock
transitions, overlay appearance, battery and memory measurements still need a
phone. A software browser render or compiled APK does not close those checks.
Rigging, facial animation and lip sync are additional animation work. Existing
live-cloud, synchronization and release limitations in the project audit remain
separate from this model integration.
