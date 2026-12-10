# Nimmy master-prompt build — current evidence

Date: 10 December 2026. Repository: `Mannish2323/Nimmy`.
Review branch: `codex/nimmy-foundation-roadmap`.
[Draft PR #3](https://github.com/Mannish2323/Nimmy/pull/3).

## Outcome and revision

The primary Flutter/Kotlin Android application and FastAPI backend implement a
cohesive owner, reviewed-action, voice and microdroplet slice of the saved master
prompt. The complete source checkpoint is
`6b1d788fc61dfadbe6552ec74fdee4aa8afbe8f0`. This is a development build; no whole
product phase is marked COMPLETE.

Hosted Android packaging succeeded on attempt 2 using that unchanged source.
The downloaded **Nimmy 1.1.0 (2) debug APK** passed independent Android signature
and manifest inspection. Final documentation commits preserve the application,
backend and web trees recorded in the [source manifest](2026-12-10-build-source-manifest.json).
No physical device or live provider was used for the host tests. The default APK
has no cloud AI endpoint; it starts with local commands and device speech.

## Fresh software verification

| Gate | Observed result | Evidence |
| --- | --- | --- |
| Locked Flutter dependency resolution | PASS; lock unchanged | [raw output](raw/2026-12-10-recovery-pub-get.txt) |
| Strict full Flutter analyzer | PASS; no issues, exit 0 | [accepted output](raw/2026-12-10-recovery-analyze-accepted.txt) |
| Complete primary Flutter regression suite | PASS; **260 tests**, exit 0 | [full final output](raw/2026-12-10-recovery-mobile-final.txt) |
| Complete reconstructed backend suite | PASS; **157 tests**, 3 existing warnings, exit 0 | [full output](raw/2026-12-10-recovery-backend-final.txt) |
| Web Node contract/physics suite | PASS; **13 tests**, exit 0 | [full output](raw/2026-12-10-recovery-web-tests.txt) |
| Actual Flutter still rendering | PASS; one separate capture harness, two PNGs inspected | [preview and fixture](2026-12-10-preview/README.md) |
| Backend compileall / changed-file whitespace | PASS | [action evidence](2026-12-10-action-runtime.md) |
| Fresh Android native compilation/APK | PASS; hosted attempt 2, debug APK produced | [accepted job excerpt](raw/2026-12-10-hosted-android-attempt2-success.txt) |
| Downloaded APK manifest and signature | PASS; version 1.1.0 (2), min API 24, target API 36, v2 debug signature | [artifact inspection](2026-12-10-apk/README.md) |
| Physical Android, provider and live RLS checks | NOT RUN | Release gates below |

Focused cases are subsets of these suites; counts are not added. A temporary
visual-capture harness, if run, is recorded separately and does not increase the
260-test regression total. Backend provider behavior is mocked; the full optional
ML dependency stack was not installed for the Python tests.

The first reconstructed mobile run recorded 257 passes and three failures. Those
failures exposed an off-screen Studio fixture tap and Hive 2.2.3's duplicate
opening-error propagation in the two wrong-key cases. The fixes preserve the
theme/hat persistence assertions, original file-byte assertions, original-key
reopen and typed failure checks. The accepted run above passes all 260 cases.
[Initial failure log](raw/2026-12-10-recovery-mobile-initial.txt).

The initial strict analyzer reported 92 diagnostics: 90 required-brace lint
findings, one unnecessary import and one context-after-await finding. The code was
fixed without changing analyzer severity or suppressing diagnostics. The accepted
analyzer is clean. [Initial diagnostics](raw/2026-12-10-recovery-analyze-initial.txt).

## What changed and why

### Owner and data protection — F10, F11, F28

- Android device credential/strong-biometric owner gate; private subtree removed
  when locked, secure-window protection, and no private lockscreen activity.
- Attempt-bound native authentication rejects an old callback after lock or a
  newer attempt. Account changes invalidate controller history, pending reviews,
  API token use and audio before another owner's repository opens.
- Separate encrypted Hive data boxes for each owner; protected 32-byte keys;
  recoverable legacy migration only into the local profile. Missing/invalid keys
  do not create a replacement vault over existing data.
- Migration checks conflicting destination values, flushes, verifies, journals,
  then deletes each original. A journal marked verified is rechecked after a
  restore before an original is deleted.
- `crashRecovery:false` prevents Hive 2.2.3 from truncating wrong-key/corrupt
  source files. A narrow open adapter reports one `OwnerStorageUnavailable`
  error, consuming only the identical upstream duplicate and forwarding
  unrelated asynchronous errors. Real-file tests verify unchanged bytes and
  successful original-key recovery.

The UI lock is not per-use biometric cryptographic key authorization. Raw audio
notes are outside the encrypted Hive boxes. See [privacy boundaries](../PRIVACY.md).

### Reviewed execution — F12, F13

- Fifteen strict mobile action schemas and the complete typed AI proposal mapper.
- Backend proposal owner, canonical arguments/hash, expiry, token and target
  version are checked; changed content, cross-owner use, stale approvals,
  cancellation and conflicting replay are rejected.
- SQLite business mutation, final audit and execution outcome commit together;
  an exact retry returns the existing outcome without another mutation.
- Mobile success reports a nonexecuting receipt. It does not repeat the local
  business action on the backend. Receipt failures remain distinguishable from
  local success; no cloud entity synchronization is claimed.
- Web chat and the existing two assistant surfaces use the same
  hash/approve/token/execute handshake, retaining a token for an uncertain retry.
- Runtime policy and capabilities are assembled by authenticated server code.
  Pasted host context, tool output, memory and transcripts cannot grant authority.

Direct authenticated CRUD routes are still separate from the proposal ledger.
Hive, Android alarms and a remote receipt are not a cross-process transaction or
a durable offline outbox. See [action/runtime evidence](2026-12-10-action-runtime.md).

### Voice and reactions — F16–F18, F40–F41

- Explicit wake opt-in with a saved owner preference; restoration does not start
  a microphone. The missing trained Nimmy classifier is reported honestly.
- Shared audio leases and native release acknowledgments coordinate wake, command
  capture, reviewed yes/no capture, TTS and foreground audio utilities.
- Generations invalidate delayed speech callbacks, pending LiveKit connections,
  queued wake starts/resumes and stale approval results after cancellation or
  owner changes. A failed TTS stop retains its pending utterance/audio ownership.
- Spoken approval starts only from the visible review's mic control and is bound
  to that proposal/revision/session. Ambient or stale “yes” is not consent.
- Device language hints and actual TTS volume are wired. Unsupported response-style
  controls are disabled; the action review policy cannot be turned off in Settings.
- Default water-microdroplet sphere with visible separated drops/depth, spring
  touch deformation, actual relative speech-input level, activity fallback when
  no level is measured, reduced motion, lifecycle and battery animation controls.
  Character style is optional. Studio's preview states do not control the live mic.

These are host/widget checks, not measured hardware latency, battery life, wake
accuracy or live microphone/playback acceptance. See [voice](../VOICE.md),
[orb evidence](2026-12-10-microdroplet-orb.md) and
[native race fixes](2026-12-10-recovery-native-races.md).

### Honest daily utilities and configuration

- Reminder saving, OS scheduling acceptance, cancellation and auditing have
  separate outcomes. Failed scheduling/auditing is a warning after a real save;
  an uncertain cancellation does not pretend the record was removed.
- Notification preference and OS access are checked at scheduling and receipt;
  private lockscreen visibility is requested and title/body logging removed.
- Foreground recording shows elapsed capture time, owns audio, stops on exit and
  supports actual native playback completion/stop. It does not claim background
  recording, transcription or encrypted `.m4a` files.
- Unimplemented broad media permissions/UI requests removed. API URL defaults
  empty and timezone to Asia/Kolkata. Device speech remains the default transport.
- Releases require owner-provided signing configuration; debug signing is no
  longer a release fallback. No owner release key was created or supplied.

## Reproduce and configure

The existing Android workflow pins Flutter 3.47.2 at
`d3b14c876900e553bc736ca19295fc09e3853e8e`, with Dart 3.13.2, Java 17,
AGP 9.1.1, Kotlin 2.4.0 and Gradle 9.3.1. Follow
[mobile setup](../../apps/mobile/README.md) and the committed lock.

From `apps/mobile`, use the pinned SDK:

```sh
CI=true BOT=true flutter --suppress-analytics pub get --enforce-lockfile
CI=true BOT=true flutter --suppress-analytics analyze --no-pub
CI=true BOT=true flutter --suppress-analytics test --no-pub --reporter expanded
CI=true BOT=true flutter --suppress-analytics build apk --debug --no-pub
```

The initial local Flutter setup was stopped by automatic approval review because
Flutter's environment detector attempted cloud metadata access. Source inspection
of the pinned official `bot_detector.dart` established that `CI=true`/`BOT=true`
short-circuit before the metadata probe. Subsequent execution uses that supported
mode, with analytics suppressed; the SDK source and access controls were not
modified. Locked resolution and the fresh gates above completed in that mode.

For cloud answers, configure a supported backend model and authenticated HTTPS
endpoint, then supply the app's compile-time configuration. Do not put provider,
JWT signing, LiveKit or service-role secrets in Dart defines or commit them.
`.env.example` documents `NIMMY_OWNER_SUBJECTS` and
`NIMMY_PROPOSAL_TTL_SECONDS`. A server `.env` does not configure the APK by itself.

## Remaining gates

1. Trained/licensed `wakeword/nimmy.onnx`, measured intended activation and false
   wake performance, and real Android lifecycle acceptance.
2. Supported live model/voice configuration and disposable authenticated provider
   checks. No general online-answer service is preconfigured in the default APK.
3. Physical install/unlock/relock, microphone denial/revocation, speech languages,
   TTS stop, audio interruptions, notification appearance, recording/playback,
   overlay behavior, battery/accessibility and update testing.
4. Live Supabase RLS, durable outbox, revisions/tombstones/conflicts and demonstrated
   reconnect before re-enabling cloud sync.
5. Reminder reboot/recurrence reconciliation, background audio/transcription and
   file retention, durable automation/MCP execution, real research/import sources,
   complete export/restore/delete and the remaining master-prompt features.
6. Owner-controlled release keys and release acceptance. A debug APK does not
   establish a signed personal release or seven days of owner use.

The [42-item checklist](../FEATURE_CHECKLIST.md) preserves these acceptance gates.

## Recovery provenance

An unpublished earlier source tree and APK were lost when the workspace reset.
Their old test counts, image captures and APK hash are not reused as proof here.
The published `93388452` baseline survived; the implementation was reconstructed
and saved in successive review-branch checkpoints. The logs linked above were
produced by the reconstructed files. Original prompt reference files are exported
at their recorded byte sizes in [master context](../MASTER_PROMPT_CONTEXT.md).

## Final hosted results and APK

Source: `6b1d788fc61dfadbe6552ec74fdee4aa8afbe8f0`.

- [Repository CI](https://github.com/Mannish2323/Nimmy/actions/runs/48503124697)
  completed successfully: all six jobs. Hosted backend reports 157 passed and
  four existing deprecation warnings. Web lint, 13 Node tests and the Next.js
  production build passed. SQL remains a nonempty-file check, not live RLS.
- [Primary Android checks](https://github.com/Mannish2323/Nimmy/actions/runs/48503124693)
  attempt 1 passed locked resolution, strict analysis and all 260 tests. Packaging
  stopped before app compilation because Maven Central returned HTTP 429 while
  downloading the Kotlin Gradle BOM. Flutter's automatic retry saw the same
  network result. [Observed log excerpt](raw/2026-12-10-hosted-android-attempt1-network-failure.txt).
- A single bounded retry of the failed Android job succeeded: locked resolution,
  strict analysis, all 260 tests, Gradle debug packaging and artifact uploads.
  Source and dependency versions were unchanged. Gradle packaging took 224.0
  seconds. [Accepted attempt 2 excerpt](raw/2026-12-10-hosted-android-attempt2-success.txt).
- [APK artifact](https://github.com/Mannish2323/Nimmy/actions/runs/48503124693/artifacts/16380884635):
  `nimmy-primary-debug-48503124693-2`, ZIP SHA-256
  `4ccb2b587979d0674688c2ee8e0b74cb58e1b6e6c4cc8d36a0059854fd5bc10d`.
  The hosted artifact expires on 17 December 2026; a separately delivered copy
  contains the same inspected APK bytes.

### Inspected Android artifact

| Field | Observed value |
| --- | --- |
| File | `NIMMY-1.1.0-Android-debug.apk` |
| Package / label | `ai.nimmy.nimmy` / Nimmy |
| Version | `1.1.0`, version code `2` |
| APK size | 258,221,818 bytes (about 258.2 MB / 246.3 MiB) |
| Minimum / target API | 24 / 36 |
| Native architectures | `armeabi-v7a`, `arm64-v8a`, `x86_64` |
| Debuggable | Yes |
| Signature | Verified, APK Signature Scheme v2; Android Debug certificate |
| APK SHA-256 | `22bfb0f7cab64b5ec25c385f04f5ba51b69ed93b92eda1acce31b71d8ebc92cc` |

Official Android Build Tools 37.0.0 AAPT2 and apksigner were verified against the
publisher's archive checksum before inspecting the actual downloaded artifact.
The inspection reader was corrected for the tools' `minSdkVersion` and `V2 Signer`
output labels; neither the APK nor any validation requirement changed.
[Manifest, permissions, signer output and tool provenance](2026-12-10-apk/README.md)
are committed separately from the build output. These checks establish artifact
metadata and signature integrity; they do not establish a successful phone
installation, runtime permission behavior or microphone/notification operation.
This is a debug-signed development artifact, not an owner-signed release.
