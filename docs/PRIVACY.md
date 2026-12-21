# Nimmy personal-build privacy and access

Updated 10 December 2026. This describes implemented source and remaining limits;
physical Android and live-service acceptance remain open. See the
[current build evidence](evidence/2026-12-10-master-build.md) and
[wake-model evidence](evidence/2026-12-10-wake-model/README.md).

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

Wake detection uses the bundled [experimental Nimmy/Hey Nimmy model](WAKE_WORD_MODEL.md).
It requires explicit opt-in/start, microphone and notification permission, and
Nimmy open in the foreground with the owner unlocked. The native classifier
processes its rolling audio in memory on the device. Training used public datasets
and synthetic speech, with no private owner recordings. Recognizing the phrase
does not identify the speaker, unlock the app or approve a tool action.

Restoring an opt-in preference does not start a microphone. A visible microphone
notification provides Turn off, which revokes the active run until an explicit
new start. Backgrounding or locking stops wake capture and clears pending
activations; a previously started run may resume after the app is foreground and
unlocked again. This build does not provide screen-off, locked-app, force-stop or
reboot wake. A valid wake can open device speech capture under this prior opt-in;
the phone's speech provider may use the internet. It never automatically starts
the optional LiveKit transport.

Wake capture, speech recognition, TTS and foreground audio utilities coordinate
ownership. A stop request without acknowledged release does not free that
ownership. Native generations invalidate delayed start/resume/authentication
callbacks; event IDs and owner/session checks reject duplicate or stale wake
activations. Physical-device handoff and interruption acceptance remain required.

Broad shared-media storage permissions were removed from the app-owned manifest
because attachments are not implemented. An optional overlay requires Android's
special-access screen and does not read or automate other apps. Dependency-merged
permissions must be inspected in the actual APK; audio plugins may contribute
Bluetooth/audio-routing declarations.

## Network and execution

The stateless `chat_only` gateway sends only successful general-chat history
and the current question. Private local task/memory/calendar records, local
command transcripts, local advice and correction records are excluded. The
gateway verifies an explicitly allowed Supabase owner before sending messages
to Gemini. It performs no record mutations or cloud sync, rejects anonymous
accounts and returns no executable tools. Stopping or changing owner cancels
the client request and discards late results; this cannot retract a request
already received by a provider. [Verification scope](evidence/2026-12-10-cloud-chat-readiness/README.md)
includes mocked upstream tests; deployed-provider and phone checks remain open.

The separate optional [personal AI connection](PERSONAL_AI_CONNECTIONS.md)
stores an explicitly supplied personal provider key through owner-scoped secure
storage and sends the chosen question directly to that provider. Optional shared
response preferences require opt-in. This does not authorize embedding shared
deployment secrets in the APK, and it does not retrain a foundation model.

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
