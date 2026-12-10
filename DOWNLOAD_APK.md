# Download Nimmy for Android

## [Download NIMMY-1.1.0-Android-debug.apk](https://github.com/Mannish2323/Nimmy/releases/download/v1.1.0-preview.1/NIMMY-1.1.0-Android-debug.apk)

This is the current inspected **1.1.0 (build 2) development preview**, approximately
258 MB, for Android 7.0 / API 24 or newer.

> **Known startup issue:** preview 1.1.0 can display an `OwnerLockService`
> framework error. A corrected APK is being prepared. Downloading this same
> file again does not apply that correction.

## Find it in GitHub

Open the [NIMMY Android preview release](https://github.com/Mannish2323/Nimmy/releases/tag/v1.1.0-preview.1),
expand **Assets** if it is collapsed, and select **NIMMY-1.1.0-Android-debug.apk**.
The APK is attached to the release; the repository's Code view contains source
files and this download guide.

Use the versioned release link above. This is a prerelease, so GitHub's
`/releases/latest` route does not select it.

## Install and try

1. Download the APK and open the downloaded file on your Android phone.
2. Follow Android's installation prompts for the app that opened the file.
3. Open Nimmy and use your device credential/biometric to unlock the workspace.
4. Open Voice and use the microphone button or text input.
5. Try “Remind me in 30 minutes to call Rahul.” Review and confirm, edit or cancel.

The APK has no configured cloud AI endpoint and does not yet include the trained
Nimmy wake-word classifier. Its current supported path is manual microphone/text
and the documented local commands. Physical-device validation remains pending.

## Verify the download

- [SHA256SUMS](https://github.com/Mannish2323/Nimmy/releases/download/v1.1.0-preview.1/SHA256SUMS)
- [Build provenance](https://github.com/Mannish2323/Nimmy/releases/download/v1.1.0-preview.1/PROVENANCE.json)
- [APK package and signature inspection](docs/evidence/2026-12-10-apk/README.md)

APK SHA-256:

```text
22bfb0f7cab64b5ec25c385f04f5ba51b69ed93b92eda1acce31b71d8ebc92cc
```
