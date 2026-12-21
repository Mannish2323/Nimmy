# Voice-first review build

The normal launch uses the Android foreground, already-unlocked device session.
There is no separate app credential screen in this mode. Anyone with access to
the unlocked phone can open the local workspace; this is not biometric or speaker
verification. Android's secure lock screen, account authentication, owner-scoped
storage, screen protection, runtime permissions and action confirmation remain.

Legacy splash/onboarding links enter Home. The old placeholder Magic Tools grid
redirects to Master Control. Home and Voice use a procedural holographic sphere
with state-dependent appearance, finite transitions and real measured audio
level when present. This is not the owner's imported GLB. The original model is
not published to this public repository.

## Voice and AI

- Talk opens device command capture from a one-time user tap. A deep link or
  reconstructed route cannot reuse that tap. Android microphone permission is
  still required.
- Enable hands-free requests required permissions explicitly. A saved opt-in
  permits foreground wake restart while the device session is admitted. The
  microphone stops when the app backgrounds. The notification Stop action stops
  the current listener session; turn wake off in Home/Settings to disable saved
  consent.
- Voice and typed chat on the device voice screen use the existing spoken
  response preference and native TTS. A bounded timeout cannot release an
  unacknowledged audio stop. Real Android speech/language availability matters.
- The AI connection dialog offers Save & test. It sends a fixed greeting request
  only after explicit provider/billing consent. It excludes stored preferences
  and local records from that probe. A saved key is not proof of connectivity.
- Default local APK builds do not contain a cloud gateway URL. Connect a personal
  restricted provider key or use an authorized cloud-configured build. No
  private keys are embedded or published. A live provider test may incur cost.
- Confirmed action execution continues through the existing tool registry and
  review flow. Fully hands-free proposal readback is still a separate milestone.

## Acceptance gates

The review branch must pass the existing Flutter/native/backend CI gates.
Physical acceptance: unlocked launch without forced intro/PIN; Home rendering;
microphone permission and one-tap capture; wake after saved consent; no wake
while backgrounded or phone locked; typed and spoken conversation through an
actual configured provider; TTS completion; local task/reminder persistence and
cancellation. No claim of a live AI connection or real-device rendering is made
by the source-only changes. No production deployment is authorized here.
