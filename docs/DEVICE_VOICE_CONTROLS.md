# Device voice controls

The existing command controller now recognizes bounded local phone-control commands before model inference. The native bridge requires an active foreground owner session and the Android launcher rechecks the owner lock and device keyguard. Recognized payloads never enter cloud chat history or trigger a model fallback. Only a redacted local-control placeholder and generic outcome enter the interaction transcript.

| Command | Behavior |
| --- | --- |
| Hey Nimmy, dial 123456789 | Open Android dialer; the user places the call. |
| Draft SMS to 123456789 saying Hello | Open one SMS draft; the user sends it. |
| Search web for weather | Open a browser search with the requested query. |
| Play game com.example.game | Request launch of an installed package. |
| End call, screenshot, screen recording, screen analysis | Explicit unsupported response; no capture or action. |

No new Android permission, background wake capability, direct sending, contact lookup, arbitrary URI execution or game automation. Browsing sends the explicit query to Google through the browser. Existing confirmed application-launch and task commands remain separate. Do not operate screen-required controls while driving.

## Verification

Run bash scripts/verify_device_voice_commands.sh with Kotlin/JDK. The exact parser and host-test source passed 63 checks locally before integration. Four Flutter bridge tests cover grammar, one-shot dispatch, malformed response handling, and platform gating. Full Android CI and physical intent-launch acceptance are required before release.
