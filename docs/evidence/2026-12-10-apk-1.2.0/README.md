# NIMMY 1.2.0 Android preview inspection

Date: 10 December 2026. This report covers the **actual downloaded APK** from the
successful `main` push build, not an inferred package from source filenames.
Physical installation and phone audio behavior remain untested.

## Public download verified

The [1.2.0 preview release](https://github.com/Mannish2323/Nimmy/releases/tag/v1.2.0-preview.1)
is public, with the APK, `PROVENANCE.json` and `SHA256SUMS` attached. The
[publisher run](https://github.com/Mannish2323/Nimmy/actions/runs/48528620995)
completed successfully after downloading and hash-checking every uploaded asset.
The [publication receipt](release-publication.json) records the release and asset
IDs, digests and publishing commit.

An additional anonymous request to the public APK URL returned HTTP **200** for
both HEAD and GET. The complete **267,643,141-byte** public download matched the
inspected APK's SHA-256. See [public download verification](public-download-verification.json).
This verifies delivery of the actual file; it does not establish successful
installation or microphone behavior on a physical phone.

## Verified file

| Field | Observed result |
| --- | --- |
| Filename | `NIMMY-1.2.0-Android-debug.apk` |
| Size | **267,643,141 bytes**; about 267.6 MB / 255.2 MiB |
| Package | `ai.nimmy.nimmy` |
| Version | **1.2.0**, code **3** |
| Android | Minimum API **24**; target API **36** |
| Flutter ABIs | `arm64-v8a`, `armeabi-v7a`, `x86_64` |
| Signature | Valid Android v2 signature; debug signer |
| Wake model | `nimmy-experimental-20261210-v3`; all five packaged asset hashes match approved source |
| Native ONNX runtime | Both required ELF libraries present with matching architecture for all three Flutter ABIs |
| License/notices | Trained-model CC-BY-NC-SA-4.0 license and source credits match their source files |

APK SHA-256:

```text
f83f27c461bb36900b98b4b0821e8e498bcf19f4081b59bac0790811b50e742c
```

Current signing certificate SHA-256:

```text
d28e620472406006b6cb915d70850ef95de729863dac6d1e406b492b102d0b64
```

## Installing over the old preview

The current certificate differs from preview 1.1.0's certificate
`5ddb98586c8a6afce9cfafa64c7d100ec44cabc8f36ec620c47560e1260c4316`.
The new APK verifies under v2, with all reported v3-family schemes false. Normal
in-place updating over 1.1.0 is therefore not a supported installation path.
See [Android's signing requirements](https://developer.android.com/studio/publish/app-signing).

Only remove the old test installation if its local data is expendable. Keep it
installed if it contains important records; this preview has no verified
export/restore migration. This report does not claim a physical update test.
Stable owner-controlled signing is still required for dependable future updates.

## Exact build provenance

Source: [`d4d300ef68deeffec196400da7e8c10abbf8a5b9`](https://github.com/Mannish2323/Nimmy/commit/d4d300ef68deeffec196400da7e8c10abbf8a5b9),
the merge of [PR #5](https://github.com/Mannish2323/Nimmy/pull/5).

The successful source is a `push` to `main`,
[run 48525600290, attempt 2](https://github.com/Mannish2323/Nimmy/actions/runs/48525600290/attempts/2).
The downloaded [build-source.json](build-source.json) records that the actual
checkout and workflow SHA both equal this source commit. The mobile Git tree is
`c22204396a4ca3f5452dae9fb27be1b785a40837`.

The APK artifact is **16397940332**, named
`nimmy-primary-debug-48525600290-2`. Its ZIP is 267,643,281 bytes and SHA-256
`846cb62548ab21f91d854c3af51f8fcaf43c380abd3b27dd71fa13d63ad94c49`.
The archive contains exactly `app-debug.apk`; that fixed member was copied to
the filename above. [artifact.json](artifact.json) records the API identities,
digests, source and separate verification-log artifact.

Attempt 1 failed with **Maven HTTP 429** during the pinned host-tool download,
before native compilation/inference or APK production. A same-source failed-job
retry passed without source changes or weaker gates. The
[original failure](main-primary-attempt1-maven-rate-limit.json) is retained beside
the [successful attempt](main-primary-attempt2-verification.json). The earlier
[PR verification](pr5-primary-android-verification.json) used a synthetic PR
merge checkout and is not the APK promoted by this release.

## Commands and evidence

The official AAPT2/apksigner tools were verified against the recorded publisher
checksum and local SHA-256 values in [verified-tools.json](verified-tools.json).
The inspection command was:

```bash
python3 /workspace/scratch/b6f25eda1b28/.verification-primary/apk-inspection/inspect_apk.py \
  /workspace/scratch/b6f25eda1b28/nimmy-delivery/NIMMY-1.2.0-Android-debug.apk \
  --out /workspace/scratch/b6f25eda1b28/nimmy-development/docs/evidence/2026-12-10-apk-1.2.0 \
  --expect-version-name 1.2.0 --expect-version-code 3 --expect-min-sdk 24
```

The exact original JSON is preserved as
[apk-signature-inspection.json](apk-signature-inspection.json). Before preserving
it, its bytes were checked against the original wake helper's recorded input
hash. Raw command output is in [AAPT2 badging](aapt2-badging.txt),
[permissions](aapt2-permissions.txt) and [apksigner](apksigner-verify.txt).
The [inspection script](inspect_apk.py) is included; official tool binaries are
not redistributed here and must be obtained/verified using the tool receipt.

The wake inspection was then run against that immutable original record:

```bash
python3 /workspace/scratch/b6f25eda1b28/wake-native-tools/inspect_apk_wake.py \
  /workspace/scratch/b6f25eda1b28/nimmy-delivery/NIMMY-1.2.0-Android-debug.apk \
  --approved-assets /workspace/scratch/b6f25eda1b28/nimmy-development/apps/mobile/android/app/src/main/assets \
  --approved-host-evidence /workspace/scratch/b6f25eda1b28/wake-native-tools/v3-approved-bundled-native-acceptance.json \
  --apk-inspection /workspace/scratch/b6f25eda1b28/nimmy-development/docs/evidence/2026-12-10-apk-1.2.0/apk-signature-inspection.json \
  --out /workspace/scratch/b6f25eda1b28/nimmy-development/docs/evidence/2026-12-10-apk-1.2.0/wake-apk-inspection.json
```

Exit code was **0**. The [helper](inspect_apk_wake.py) and its
[result](wake-apk-inspection.json) bind exact APK bytes to the prior signature
inspection and approved host-tested assets. The report records each native ELF
library's hash, size and architecture. It does not execute Android native code.
The final [apk-inspection.json](apk-inspection.json) combines the original
package/signature fields with the successful `wake_word`, signer comparison and
separately verified license records; the original input file remains unchanged.

| Check | Actual result | Raw output |
| --- | --- | --- |
| Flutter analysis on GitHub | No issues | [analyze.txt](analyze.txt) |
| Flutter regressions on GitHub | **281 passed** | [tests.txt](tests.txt) |
| Default native/model verification on GitHub | **47 passed** | [wake-native-tests.txt](wake-native-tests.txt) |
| APK packaging | Passed | [build-debug.txt](build-debug.txt), [actual attempt](build-debug-attempt-1.txt) |
| Release publisher validation with this actual ZIP | **13 passed, no skips** | [publisher-tests.txt](publisher-tests.txt) |

The [release manifest](../../../releases/android-preview.json) selects this exact
artifact. The publisher requires its successful owned-branch push source,
matching mobile tree, inspected package/signature identity, ZIP/APK digests and
all five actual packaged wake assets. It rejects quality-failed models and a
legacy manifest that hides trained assets. It downloads uploaded release assets
for byte verification before making the prerelease public.

## Product and evaluation scope

The source fixes the `OwnerLockService` debug-provider startup assertion and
shortens lock/Settings instructions. It adds the real experimental wake model
and foreground/unlocked, consent-gated activation coordinator. Wake inference
is local; command recognition may use the phone speech provider's internet
service. Say **Hey Nimmy**, wait for **Listening**, then give the command.

Fresh synthetic recall is 97.0% for Hey Nimmy and 87.5% for Nimmy. Fresh separate
speech/environmental trials produced one false event in 6.452658 source hours.
Those results do not establish real owner or phone performance. See the
[model report](../../WAKE_WORD_MODEL.md) and
[software evidence](../2026-12-10-wake-model/README.md).

There is no configured general cloud AI endpoint in the default build. Physical
installation, microphone handoff, owner speech, music/TV negatives, notification
delivery, latency, battery and production signing remain separate acceptance
work. This is a debug-signed personal test preview, not a declaration that the
whole assistant or any production phase is complete.
