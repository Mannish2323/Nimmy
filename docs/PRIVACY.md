# Nimmy personal-build privacy and access

Updated 10 December 2026. This describes implemented source and remaining limits;
physical Android and live-service acceptance remain open. See the
[current build evidence](evidence/2026-12-10-master-build.md).

## Owner access and device storage

Private app views are hidden until Android confirms a device credential or a
supported strong biometric. The activity relocks on background transitions,
cancels private interaction and prevents stale authentication callbacks from
granting a newer attempt. The Android secure-window flag suppresses private
screen capture/recent-app previews. This is the device's enrolled-user boundary,
not speaker authentication or a separate biometric enrollment system.

Tasks, calendar events, reminders, memories, projects, goals, habits and audit
records use separate owner-derived Hive namespaces and AES-encrypted boxes.
The key is held through flutter_secure_storage using Android protected storage.
This is not a claim that every read requires biometric-backed cryptographic key
authentication. The app can open its vault during bootstrap before the view gate
is unlocked; this gate is a UI/native-action boundary.

Legacy device-wide records migrate only into the local profile. Migration checks
existing destination values, flushes copied records, verifies them and writes an
encrypted journal before deleting each source box. A verified journal is checked
again against the destination before deleting restored source data. Missing,
invalid or wrong keys and conflicting/damaged records fail closed. Hive's default
recovery truncation is disabled, so failed opening does not intentionally erase
source records. Restore/export UX is not yet complete; do not clear app data to
recover a missing key.

Identity changes discard the previous controller, conversation, pending action
and audio session before opening another owner's repository. Signing out does
not erase that owner's local vault or remote account. Appearance settings remain
device preferences; wake opt-in is stored separately by owner.

## Audio and permissions

Microphone access is requested for a user-started voice command or recording.
Device speech transport uses the Android recognition provider; it may use network
recognition. The transport name does not promise fully offline speech. LiveKit is
an optional separately configured cloud path. Raw voice-note `.m4a` files are
app-private and stored in owner-derived folders, but are **not encrypted by the
Hive vault**. Recording stops when leaving the screen or backgrounding.

Wake detection requires explicit opt-in, a supported device, microphone and
notification permission, and the proper model. This build does not contain a
trained `wakeword/nimmy.onnx`. Restoring the opt-in preference does not silently
start a microphone. The wake service exposes a visible foreground notification
and supports stop. There is no promise of activation after force-stop, reboot or
all battery restrictions.

Wake capture, speech recognition, TTS and foreground audio utilities coordinate
ownership. A stop request without acknowledged release does not free that
ownership. Native generations invalidate delayed start/resume/authentication
callbacks. Physical-device handoff and interruption acceptance remain required.

Broad shared-media storage permissions were removed from the app-owned manifest
because attachments are not implemented. An optional overlay requires Android's
special-access screen and does not read or automate other apps. Dependency-merged
permissions must be inspected in the actual APK; audio plugins may contribute
Bluetooth/audio-routing declarations.

## Network and execution

The APK defaults to no AI endpoint, Asia/Kolkata and device speech transport. A
configured AI request can transmit its conversation and selected personal context
to the authenticated backend/provider. Paused repository sync does not prevent
those explicitly configured AI or voice transmissions.

Backend ownership derives from verified authentication. An optional
`NIMMY_OWNER_SUBJECTS` allowlist narrows accepted verified subjects. The explicit
local-development identity mode is not authentication and is off by default.
Provider keys, service-role credentials, JWT signing secrets and LiveKit keys
belong on the server, never in the APK.

Backend proposal execution binds owner, arguments hash, expiry and approval token.
Its SQLite business action, execution result and audit are transactional. Direct
authenticated CRUD routes remain outside that uniform proposal contract. The
mobile app executes local actions once and may report an audit receipt remotely;
that endpoint does not execute or synchronize the business action. A failed
receipt does not undo a local save. Local Hive and Android alarm operations are
separate effects, so a later failure is reported as partial rather than rolled
back.

## Notifications, logs and deletion

Scheduling requires the Reminder Alerts preference and notification access. The
receiver rechecks both. Notifications use private lockscreen visibility. Saving a
record, Android accepting a schedule and a notification actually appearing are
different outcomes. The native bridge schedules one inexact alarm; recurring and
reboot reconciliation are unfinished.

Native reminder title/body logging was removed. Provider failures use bounded,
sanitized diagnostics in the hardened paths. This is not a promise that every
dependency or every pre-existing application log has received a privacy audit.

The backend's transcript-record retention does not establish deletion of Android
audio files or a continuously running cleanup worker. Complete export, restore,
account deletion, durable sync and a verified retention pipeline remain open.

The delivered debug APK is a development artifact. Owner-controlled release keys
are required for a release build; no release credentials are supplied here.
