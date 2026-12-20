# Purple AI companion evidence — 11 December 2026

Scope: integrate the user's actual uploaded GLB as Nimmy's visual companion on
web and Android, with derived posters on compact surfaces. This is independent
of the earlier Master Control/service-upgrade evidence.

**Final verified source: `91bceb2d82be7b7bf6b1dc3e0a49ea2d83746dac`.** All three
hosted workflows passed, including **436 Flutter tests**, actual browser
rendering and the Android debug build. The downloadable APK contains Purple AI,
direct Home and the corrected sign-up flow. Its downloaded bytes, packaged
companion files and source match the recorded build; hosted `apksigner` verified
its v2 signature. Physical-phone and live-cloud acceptance remain open.

[Download the current APK archive](https://github.com/Mannish2323/Nimmy/actions/runs/48750371435/artifacts/16503831115)
· [Final hosted results](final-hosted-results.json)
· [APK inspection](apk-inspection.json)
· [Signer comparison](apk-signer-comparison.json)

This is a **local-mode PR debug artifact**. Its signer differs from the compared
older previews, so normal in-place updating over them is unsupported. Preserve
an existing installation containing valuable local data. The archive expires
**18 December 2026 at 14:41:04 IST**.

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

## First hosted verification and corrections

Published model source: `43affc6b8f15c056b082b2eae1d126db0db72ca2`.
General run `48745475602`, gateway run `48745475604`, Android run
`48745475660`. The general PR checkout was
`0a22e594a338a1105d759a1c8b813db46c24fe14`.

- Web: 55 tests and 10 offline-adapter tests passed; asset validation,
  deterministic bundle, lint and production build passed. Actual hosted
  Chrome 158 rendered the GLB, its portrait and one canvas. Turn/zoom/reset,
  keyboard and drag changed/restored rendered pixels. The subsequent motion
  change gate failed (`57 != 55` GPU draws). The test used a fixed sleep without
  acknowledging the document's asynchronous media-change event. The correction waits for the
  real MediaQueryList event and rendering observers, then retains the strict
  no-extra-draw and restart assertions. Subsequent passing runs are recorded below.
- Android: analyzer, 47 native wake checks, 112 companion-resource assertions,
  and 150 reminder assertions passed. Flutter reported **403 passed / 5 failed**;
  APK generation was correctly skipped. Test fixes use the real route animation
  duration before disposal, scroll lazy Studio controls into existence, and use
  Flutter's platform variant cleanup before its invariant check. Assertions for
  single disposal, persisted settings and failure recovery remain required.
- Unchanged components: AI Brain 231, voice agent 26, Rust 13 and gateway 97
  tests passed. Gateway helpers passed 10 build-config + 9 smoke-check cases.
  PostgreSQL owner/anonymous/CRUD/linked/audit checks and four migration-coverage
  tests passed. Compose validation and Go build passed; Go has no test files.

[Exact failing output](first-hosted-failures.txt) is retained. The browser
artifact from that run is `16501311867`; its ZIP SHA-256 is
`4aea1a57dd08d04df3a7f1b1963ca5cf1354b58d49dd8a73f1c859b6b41cfa56`.
The desktop screenshot was visually reviewed; it is actual browser rendering,
not an Android screen or a generated mockup.

## Direct Home and sign-up continuation

The same continuation changes startup to `/home`, defaults optional app lock
off, and preserves a native foreground/unlocked-phone session. A separate
versioned Java policy handles acknowledged preference changes and stale
session/verification results. Gate attachment and resume require a current
native observation; inactive/background transitions conceal private content.
Settings retains an inline lock-change error across the OS credential handoff.
No new microphone or wake auto-start is introduced.

Sign-up now returns an explicit authenticated/confirmation-required outcome.
Pending confirmation leaves Sign In open, retains email, clears password and
does not claim email delivery or login. Tests retain all four existing Auth
screen cases and add three session/confirmation widget cases plus five service
cases. The direct-Home slice adds 18 admission/lifecycle cases and extends the
real startup/router regression to three cases.

Local production Java logic passed **8 cases / 62 assertions** using the
existing compiler's `-source 17 -target 17`. Local strict `--release 17` is
unavailable, so the committed `android/tools/verify_owner_access.py` runs under
hosted JDK 17. Dart formatting/parsing and `git diff --check` passed. These do
not establish a Flutter runtime or Android prompt result.

## Second hosted run

Source `c74913125b1f1e5366731f9718ba39d59a53b2d7` and its PR merge
`2a86192801ac948ad278f0f225a2a226d8dde362` have the same complete tree:
`6a4620dda88e5e4e2ce17c13323cfff096745c17`.

- General run `48746799453`, web job `149852367556`: all **12 actual web
  browser checks passed**, with screenshots for desktop/narrow Studio and
  Dashboard, plus the fallback. The downloaded browser ZIP matches GitHub's
  SHA-256 `57b8a2fcbe88106d17e859fe6a3c3130df56cebfa2d3a20bd4c6feeaa47e83a7`.
  The desktop and narrow screenshots were visually inspected.
- The offline viewer rendered the actual GLB with SwiftShader, reported
  loading/ready, hid native-mode browser controls, and passed rotate/zoom/reset
  pixel comparisons. Its next positive animation check measured zero callbacks
  in a short fixed interval and failed. A bounded observation of actual runtime
  callbacks and failure-state diagnostics is required before accepting it.
- Android run `48746799443`, job `149852366977`: strict Java 17 reminder
  **16 cases/150 assertions**, companion **112 assertions**, and new owner
  admission **8 cases/62 assertions** passed. Analyzer stopped on one redundant
  `foundation.dart` import after the platform-variant test correction. The
  import is removed; Flutter and APK steps were skipped in that run.
- Gateway run `48746799379`, job `149852367286`: **97 + 10 + 9** gateway,
  build-config and smoke-helper cases passed. Live provider calls remain absent.

The Android workflow now also runs the existing installed Android Build Tools
`apksigner verify --verbose --print-certs` against the built APK before upload,
retaining its verification and public certificate. This checks the artifact's
signature; it does not change the signing key or establish update compatibility
with an older APK without comparing their signers.

## Third hosted run and test-harness correction

Source `fefaad98bcb1b61be124a12df4e9d9e75dc12cb5` and PR checkout
`c27e430e2a76b4af6fba764a6585d0b1a2929a46` share the full tree
`196fba620b9b93bf5ade9c0023d373f16941326f`.

- General run `48747820559`, web job `149855791332`: the **12 web browser
  checks and the complete offline viewer check passed**. The bounded observation
  saw two actual animation callbacks, followed by zero callbacks while paused,
  with motion disabled and after disposal. Rotate/zoom changed pixels, reset
  restored them exactly, and failed model loading kept the actual poster visible.
  No unexpected network request or uncaught page exception occurred.
- Browser artifact `16502497340` was independently downloaded and its ZIP digest
  verified: `00e30140f9ff6296209a65e565189a1fdbb183400d1c3b8a96745d4dfd6d08af`.
  Its offline screenshot hashes were also verified. The error-poster and disposed
  screenshots were visually inspected. These are Chrome 158 / SwiftShader
  results, not physical-phone graphics or performance measurements.
- Android run `48747820546`, job `149855791821`: analyzer and all strict native
  policy checks passed; the 47 trained-wake/native-audio checks passed. Flutter
  reported **427 passed / 9 failed**. APK generation/signature checks were skipped.
- The nine failures were traced to test observation: four Auth assertions read
  URL information after an imperative route push; one Companion lookup skipped a
  temporarily offstage pushed route; four lifecycle assertions expected a frame
  after the paused binding had disabled frame scheduling. The correction checks
  the current visible route, uses its actual transition timing, verifies privacy
  concealment during inactive before paused, and proves the paused attachment
  test actually mounts its gate. All original state, disposal and privacy
  assertions remain. No production code changed for these test corrections.

See [third-run metadata](third-hosted-results.json) and
[exact Android failure excerpts](third-android-failures.txt). The subsequent
hosted runs below record verification of those corrections.

## Fourth hosted run

Source `3fd2fa8cb1d7113c18ca47a4eba35436d888d928` and PR checkout
`de43468e53d4e4d5fb496acbde3a03b7ca3b7f43` share the full tree
`a0b8b61ef8caf25e8f0db24bbe7ff84da1f4d7fb`.

- General run `48749331715` passed all seven jobs; gateway run `48749331805`
  passed. All component counts are unchanged from the third run. The 12 web
  browser cases and complete offline viewer check passed again.
- Browser artifact `16502543202` (2,282,475 bytes) was downloaded and its SHA-256
  verified as `a1657b08ee0103a511d3c98cebd6f6a720791d07ece3cc6e145a11d974e02624`.
  Offline screenshot hashes match the result manifest. Durable copies of the
  [web result](browser-3fd2fa8/web-results.json),
  [offline result](browser-3fd2fa8/offline-results.json),
  [actual 3D view](browser-3fd2fa8/viewer-ready.png),
  [desktop Studio](browser-3fd2fa8/studio-desktop.png) and
  [narrow Studio](browser-3fd2fa8/studio-narrow.png) are included here.
- Android run `48749331630`, job `149860841144`: analyzer and native gates
  passed. Flutter improved to **435 passed / 1 failed**: all Auth and Direct
  Home corrections passed. The remaining Studio Back test saw the restored
  route before observing final native-view removal. Its exact disposal and
  absent-subtree assertions still failed; the APK/signature steps were skipped.
  [The raw failure](fourth-android-failure.txt) is retained for the correction.

The subsequent test correction observes `TransitionRoute.completed` while
advancing a bounded fake clock, then retains the exact removal, single-dispose
and absent-subtree assertions. Flutter completes this future only after the
outgoing overlay is removed and the route is disposed; the router path and a
fixed animation duration did not establish that event. The final run below
passed this test with all cleanup assertions intact.

The [source inventory](source-inventory.json) records 741 tracked files and 103
changed paths against the previous upgrade documentation snapshot at this code
revision. These are file/change counts, not a completion percentage.

## Final passing source and downloadable APK

Published source `91bceb2d82be7b7bf6b1dc3e0a49ea2d83746dac` and PR merge checkout
`132f12855904ac3b12817f13714d62ed688909cf` have the same complete tree:
`6d7312ddae77a3868c6859cea6cf7d14b5a3a3c6`. The built mobile tree is
`73ac5966b180e9a80dcd53be034ab0c2e4b874cf`.

| Gate | Actual result |
| --- | --- |
| Android analyzer / Flutter | Clean; **436 passed, 0 failed** |
| Native wake and audio | **47 checks**, including real ONNX streaming parity |
| Strict Java 17 policies | Reminder **16 cases / 150 assertions**; companion **112 assertions**; owner **8 cases / 62 assertions** |
| Android build helper | **12 passed**; actual debug APK compiled on attempt **1**, Gradle **314.0 seconds** |
| APK signature | Hosted `apksigner` verifies **v2**, one Android Debug RSA-2048 signer |
| Web / offline | **55 Node + 10 bridge tests**, lint, production build, **12 browser checks** and complete offline browser verification passed |
| AI Brain / cloud gateway | **231 / 97 passed**; config/probe helpers **10 / 9 passed** |
| Voice / Rust / Go | **26 / 13 passed**; Go builds, with no test files |
| Database / Compose | Four policy tests and actual PostgreSQL RLS assertions passed; Compose configuration passed |

[Android run](https://github.com/Mannish2323/Nimmy/actions/runs/48750371435)
· [General CI](https://github.com/Mannish2323/Nimmy/actions/runs/48750371444)
· [Gateway CI](https://github.com/Mannish2323/Nimmy/actions/runs/48750371438)

The independently downloaded APK archive is **272,723,799 bytes** and matches
GitHub SHA-256 `2d66e6d503b98b33ce87cebd1e2aceb5f24e1845b4c6976efdf46302e49a1839`.
Its inner `app-debug.apk` is **272,723,659 bytes**, with SHA-256:

```text
9429875ffc51b3629964dd356ff48725645e8f499de1fb2ec86eb0048d06206e
```

This matches CI's APK digest. The verification ZIP also matches its GitHub
digest. All **nine packaged companion/viewer/Flutter portrait files** match
source bytes, including the actual GLB. See [APK inspection](apk-inspection.json)
and [build configuration](android/build-source.json): `build_mode=local`,
`cloud_ai_configured=false`, `live_provider_tested=false`.

[Full Flutter output](android/tests.log), [analyzer](android/analyze.log),
[native wake](android/wake-native-tests.log), [build](android/build-debug.log)
and [signature output](android/apk-signature.txt) are retained. Trailing line
whitespace is normalized in copied logs; original/retained hashes are recorded
in [final hosted results](final-hosted-results.json). The original verification
archive remains linked there.

The public signer certificate is
`9b240726a389972820d70fb8d49e6efed026b17840197e88d6a66ab6bea7f02b`.
Independent extraction from the downloaded file agrees with CI. This extraction
does not repeat signature cryptography locally; the hosted verifier and matching
downloaded APK digest establish that result. The certificate differs from the
compared `cf63379` APK and recorded 1.2/1.1 preview certificates; v3-family
schemes are absent. Normal in-place updating over those builds is unsupported.
Use a separate test device or a fresh installation without discarding valuable
old local data; no verified export/restore migration exists yet.

The final general run's browser artifact is `16502827880`; its digest is recorded
as metadata-only. The independently downloaded screenshots/results retained
above come from `3fd2fa8`, whose web and offline-viewer source trees are identical
to this final source. Final CI also passed the same browser checks. No phone
GPU, battery or physical lifecycle result is inferred from software WebGL.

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
