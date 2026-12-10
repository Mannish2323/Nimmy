# Reconstructed microdroplet orb and quick-sheet safeguards — 10 December 2026

## Status and recovery boundary

**IN_PROGRESS** for F40 (orb), F41 (effective appearance settings), and affected
F16/F18 voice UI boundaries. Source was reconstructed after the workspace/runtime
reset from the restored baseline
`93388452ceaa732f7ea7c925dc0b203982d68a14` and retained implementation context.
This is not claimed to be byte-identical recovery of the lost worktree.

Earlier host results and renderer reviews belong to the lost source snapshot.
They are historical, not verification of these reconstructed files. Original
lost logs and hashes have not been recreated or relabelled as new output. The
[new hashes](2026-12-10-orb-reconstruction/source-sha256.txt) identify the current
12-file implementation/test snapshot only. The parent [integration evidence](2026-12-10-master-build.md)
will record newly executed whole-app gates.

## Reconstructed behavior

- `NimmyOrbWidget` defaults to a sphere of individual translucent aqua droplets.
  Transparent gaps remain between drops; there is no filled body, compulsory
  face/hat, outer ring or background glow in this style. Depth ordering,
  perspective, larger/brighter front drops and smaller/dimmer rear/rim drops
  establish the intended spherical appearance.
- The renderer creates one reusable droplet sprite and uses projection/atlas
  buffers and cached depth/light colors. Particle count is bounded to 280–960
  according to size. This is an implementation choice, not measured performance
  evidence. A new rendered-image check and visual comparison remain pending.
- A bounded spring deforms the droplets under touch and returns to rest. The
  floating overlay owns drag/tap gestures, passing normalized deformation to the
  inner renderer. Configured bubble size affects clamps and bin geometry;
  keyboard insets, optional edge snapping, haptics and reduced motion are
  respected. Droplet dismissal particles have no character-mode beams.
- Nullable `audioLevel` distinguishes unavailable input from a measured relative
  sample. The quick sheet forwards recognizer callbacks through the shared
  `SpeechLevelNormalizer`, and clears its level when capture ends. The outer
  bubble has no shared meter and passes null. No playback amplitude is invented.
- Continuous droplet work pauses for reduced motion, battery-saver animation,
  disabled `TickerMode`, backgrounding and disposal. The optional companion
  renderer also pauses its blink/animation work on backgrounding.
- `orbStyle` persists `droplets` or `companion`; default/missing/unknown values
  select droplets while preserving saved accessory settings. Character-only
  controls are shown only for companion mode. Studio uses local preview state;
  a listening/success preview cannot start audio or mutate the live controller.
- The quick sheet uses the shared audio lease and controller owner/session/
  interaction guards. Stop calls cancellation, discarding late transcripts.
  Disposal revokes only the owned request without notifying while the widget
  tree finalizes. Proposal confirmation binds to the displayed proposal; edit
  revokes approval and restores the original command.
- Pending capture startup is tracked. Cleanup waits for it, cancels any late
  microphone activation, and releases the lease only after successful cleanup.
  Concurrent cleanup is serialized; disposal/lock can suppress wake resumption.
  Text remains usable while cleanup waits, without starting TTS or releasing
  the retained lease. Failed cleanup keeps the lease reserved.
- Failed TTS preserves the committed record and presents a playback warning
  without a mutation retry. Stopping spoken output preserves the written action
  and reports a stop request, not proof that remote playback has stopped.

Shared controller, Voice screen, voice gateways, wake coordinator, settings,
owner lock and native integration are reconstructed by their respective owners.
This slice depends on those contracts; formatting alone does not verify their
integration.

## Checks actually executed after reconstruction

| Check | Actual outcome | Raw record |
| --- | --- | --- |
| Direct bundled Dart formatting of all 12 owned source/test files | Exit 0; `Formatted 12 files (0 changed)` in the final run; unresolved `flutter_lints/flutter.yaml` warnings because package resolution is not ready | [dart-format.txt](2026-12-10-orb-reconstruction/dart-format.txt) |
| Scoped `git diff --check` | Exit 0; no whitespace findings | [diff-check.txt](2026-12-10-orb-reconstruction/diff-check.txt) |
| Dependency-resolved analyzer | **UNVERIFIED after reset** | No new result claimed |
| Focused widget/unit tests | **UNVERIFIED after reset** | No new result claimed |
| Rendered screenshot capture/comparison | **UNVERIFIED for reconstructed renderer** | No new result claimed |
| Full Flutter suite / Android APK | Parent integration gate; not run by this slice after reset | See current integration evidence |
| Physical Android / live providers | **UNVERIFIED** | No device or live-account session performed |

The parent reported an automatic approval-review rejection when Flutter startup
attempted a metadata-address probe. This agent did not retry Flutter, run pub,
start tests/builds, change the environment to bypass review, or claim the gate
passed. Direct bundled Dart formatting was the permitted local syntax check.
Its raw output is preserved, including dependency warnings. It is not a Dart
analyzer, type check, Flutter build or runtime test.

Exact command, working directory, stdout/stderr and exit code are in each raw
record. The formatting executable was the restored SDK's bundled Dart binary;
it did not invoke Flutter startup. The new hashes were computed from actual
current bytes after formatting; they do not reconstruct any lost hash values.

## Reconstructed regression assertions — execution pending

These tests are restored source, not asserted passing results:

- Spring convergence and bounded large frame delta; null/nonfinite input does
  not count as a measured sample.
- Actual renderer pixels must contain both visible droplets and transparent
  interior gaps. An empty canvas or filled membrane fails that assertion.
- A relative input level changes geometry; clearing it restores activity-only
  rendering under reduced motion. Optional `NIMMY_PREVIEW_DIR` captures the
  actual host renderer into a requested directory.
- Reduced motion/battery/ticker/background pause, resume and clean disposal.
- Real local parser/controller/tool confirmation before in-memory persistence,
  and drag-bin-dismiss/restore behavior.
- Actual capture callback levels reach the orb; cancellation discards a late
  final transcript; disposal releases capture.
- A stale modal cannot approve a replacement proposal. Same-owner interaction
  revocation blocks late capture; edit restores the original command.
- Failed/stopped speech preserves committed memory and avoids mutation retry.
- A typed confirmed action cannot release a lease retained after audio cleanup
  failure.
- Cancelling delayed startup retains the lease while typed review remains
  usable; late speech cannot propose another action; late-started capture is
  cancelled before another owner acquires audio.
- Style serialization/backward compatibility, accessory persistence and Studio
  preview isolation from real controller state.

For later verification, the focused command is:

```sh
flutter --suppress-analytics test --no-pub \
  test/features/hydro_droplet_orb_test.dart \
  test/features/hydro_quick_sheet_voice_test.dart \
  test/features/hydro_bubble_overlay_test.dart \
  test/features/companion_studio_settings_test.dart --reporter expanded
```

This command is documented for the next permitted run; it was **not executed**
for the reconstructed snapshot in the checks above.

## Files changed in this scope

```text
apps/mobile/lib/features/nimmy_orb/nimmy_orb_widget.dart
apps/mobile/lib/features/nimmy_orb/hydro_droplet_orb.dart
apps/mobile/lib/features/nimmy_orb/hydro_droplet_motion.dart
apps/mobile/lib/features/nimmy_orb/companion_orb_widget.dart
apps/mobile/lib/features/nimmy_orb/nimmy_hydro_bubble_overlay.dart
apps/mobile/lib/features/nimmy_orb/hydro_bubble_physics.dart
apps/mobile/lib/features/bubble_studio/bubble_studio_screen.dart
apps/mobile/lib/models/companion_config.dart
apps/mobile/test/features/hydro_droplet_orb_test.dart
apps/mobile/test/features/hydro_quick_sheet_voice_test.dart
apps/mobile/test/features/hydro_bubble_overlay_test.dart
apps/mobile/test/features/companion_studio_settings_test.dart
docs/VOICE.md
apps/mobile/README.md
docs/evidence/2026-12-10-microdroplet-orb.md
docs/evidence/2026-12-10-orb-reconstruction/dart-format.txt
docs/evidence/2026-12-10-orb-reconstruction/diff-check.txt
docs/evidence/2026-12-10-orb-reconstruction/source-sha256.txt
```

No new dependency, commit, publication, external account operation, migration
against user data, or physical-device session was performed by this slice.
No scientific fluid-simulation, calibrated acoustic, 60 FPS, battery-saving or
production-readiness claim is made. Missing wake model, live speech quality,
native microphone release and physical-device acceptance remain unresolved by
this renderer.
