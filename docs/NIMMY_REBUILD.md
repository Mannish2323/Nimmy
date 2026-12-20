# Nimmy · Android rebuild blueprint

## User journey

Home → System check → Chat provider → AI connections & learning → paste a restricted key → review provider, model and destination → Test & activate → Talk to Nimmy.

The phone keeps up to 12 encrypted profiles per owner. The active profile is first. A test sends only a fixed greeting to the selected provider. A successful reply permits activation. A rejected key never replaces the working profile. Generic prefixes require manual selection. No automatic cross-provider retry. Replace any key disclosed in chat or screenshots.

## Workforce

| Role | Entry | Work | Completion evidence |
|---|---|---|---|
| Coordinator | Home | Pick voice, text, mission or task | Correct route opens |
| Planner | Missions | Break a goal into steps | Saved steps survive restart |
| Executor | Tasks and Master Control | Review proposed actions and approve explicitly | Completed item and audit entry |
| Scheduler | Reminders | Confirm time and notification access | Alarm observed on phone |
| Reviewer | Recent activity | Inspect recorded actions | Cancelled actions never reported as completed |

These roles describe the owner's workflow. No autonomous worker has permission to send messages or act in the background.

## Voice architecture

1. Talk requests microphone access only after user action. Android recognizer → transcript → local intent routing → selected provider for conversation → Android text to speech. Native speech availability depends on the device.
2. For LiveKit, provide an authenticated HTTPS AI Brain with POST /api/v1/voice/token, a signed-in owner, scoped room tokens, an independent running voice worker and server-side LiveKit configuration. A Gemini key supplies conversation only.
3. System check reports local prerequisites. A configured URL does not prove that an agent joined. Confirm room join, transcript, audible reply and disconnect separately. No provider keys belong in the APK, CI variables for mobile builds, or logs.

## Acceptance checklist

| Area | Check | Expected |
|---|---|---|
| Android CI | Analyze Flutter, run widget and service tests, native wake checks, APK signature | Green at the APK commit |
| Direct startup | Cold start 5 times with app lock off, phone unlocked | No extra PIN or misleading lock prompt |
| Protected startup | Enable app lock, relaunch, cancel verification | Private workspace stays hidden |
| Lock recovery | Verify and turn off app lock, reopen, test manual lock and Retry | Native verification required for policy change and manual unlock |
| Lifecycle | Open keyboard, allow or deny microphone, background, unlock phone | No stuck screen, no private audio while suspended |
| Gemini | Test a new restricted key, ask a Hinglish question | Real answer, no key displayed |
| Multiple keys | Add another key, try invalid credentials, switch back | Last successful profile stays active on failure |
| Voice | Try microphone, listen, cancel, retry, test speaker and Bluetooth | One transcript, one answer, no duplicate audio |
| LiveKit | Verify token, agent join, speech, network loss and reconnect | Record device evidence before claiming live support |
| Layout | Check 360 dp, large text, keyboard, dark mode | Controls reachable with no clipped content |

Record Android version, device, commit, test time and observed result. Keep API keys, bearer tokens and private transcripts out of evidence. CI cannot certify physical microphone, biometric or provider behavior.
