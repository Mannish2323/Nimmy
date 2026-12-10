# Android development artifact — 10 December 2026

The actual GitHub Actions APK from source
`6b1d788fc61dfadbe6552ec74fdee4aa8afbe8f0` was downloaded and inspected.
The native build completed in
[run 48503124693, attempt 2](https://github.com/Mannish2323/Nimmy/actions/runs/48503124693).
Attempt 1 had already passed analysis and tests but stopped on a Maven Central
HTTP 429 dependency download. The successful retry changed no application source
or dependency version.

## Evidence

| File | Purpose |
| --- | --- |
| [artifact.json](artifact.json) | Source, workflow, artifact identity, byte sizes, hashes and expiry |
| [apk-inspection.json](apk-inspection.json) | Parsed manifest, native architectures and signature results |
| [aapt2-badging.txt](aapt2-badging.txt) | Actual package/version/API levels and launchable activity |
| [aapt2-permissions.txt](aapt2-permissions.txt) | Actual merged APK permission declarations |
| [apksigner-verify.txt](apksigner-verify.txt) | Successful v2 signature verification and certificate |
| [verified-tools.json](verified-tools.json) | Official Build Tools 37.0.0 archive and extracted-tool checksums |
| [inspect_apk.py](inspect_apk.py) | Read-only inspection runner used for these results |

The APK is `ai.nimmy.nimmy`, version **1.1.0 (2)**, minimum API **24**, target API
**36**, debuggable, with ARM32, ARM64 and x86-64 Flutter libraries. Its size is
258,221,818 bytes. SHA-256:

```text
22bfb0f7cab64b5ec25c385f04f5ba51b69ed93b92eda1acce31b71d8ebc92cc
```

The Android Debug signer is expected for this development build. A release uses
the owner's signing configuration; the CI debug certificate is not an owner
release key. Do not assume an older debug installation has the same signer or
recommend clearing its private data as an update workaround.

## Permission interpretation

The merged manifest declares microphone, biometric use, notifications, internet,
network-state access, microphone foreground service, wake lock and overlay
capabilities. The audio dependencies also contribute legacy Bluetooth permission
limited to API 30 and audio-settings modification. The application has a private
dynamic-receiver permission. A declaration is not a user grant or evidence that
a capability has run. This inspection does not grant permissions.

No broad media/storage, camera, contacts, location, SMS or phone-call permission
appears in this artifact. Physical grant/denial, microphone handoff, overlay and
notification behavior still need Android device testing.

## Scope and reproduction

This is static artifact metadata and signature verification. There was no phone
installation, launch, microphone capture, alarm delivery or live AI request.
The default build has no AI backend URL and no trained Nimmy wake classifier.
Use the local commands and explicit voice button; configure and rebuild for
authenticated cloud answers as described in [mobile setup](../../../apps/mobile/README.md).

To repeat the inspection, obtain the official Build Tools archive identified in
`verified-tools.json`, verify its checksum, and extract matching `aapt2` and
`apksigner.jar` into a `tools` directory beside `inspect_apk.py`. The runner checks
their SHA-256 hashes before invoking them and requires Java at `/usr/bin/java`.

```sh
python inspect_apk.py /absolute/path/NIMMY-1.1.0-Android-debug.apk \
  --out /absolute/path/inspection-output \
  --expect-package ai.nimmy.nimmy \
  --expect-version-name 1.1.0 --expect-version-code 2 --expect-min-sdk 24
```

The runner accepts both historical `sdkVersion` / `Signer #1` labels and the
observed Build Tools 37 `minSdkVersion` / `V2 Signer` labels. Its first read-only
run surfaced that label difference; the accepted run correctly parsed the
unchanged raw tool output and passed every original requirement.

The [central report](../2026-12-10-master-build.md) gives fresh software results,
implementation boundaries and remaining release gates.
