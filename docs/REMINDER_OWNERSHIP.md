# Owner-scoped Android reminders

## What this change fixes

Previously, Android alarm intents contained a title, body and integer request
ID without a verified relationship to the app's current owner. Switching
accounts did not revoke those alarms, and startup did not reconcile saved
`notificationScheduled` flags with native acceptance.

The new implementation binds each delivery to an owner, an active session epoch,
a reminder and a schedule revision. The receiver checks this binding before
posting. Ordinary backgrounding/device locking does not revoke accepted alarms;
an account transition does.

## Authority and delivery flow

```mermaid
flowchart TD
    B["Bind current owner"] --> E["Durable session epoch"]
    E --> S["Accept exact reminder and time"]
    S --> A["Schedule inexact Android alarm"]
    A --> R["Receiver checks owner, epoch and revision"]
    R --> C["Consume revision and post under one lock"]
    E --> X["Account transition"]
    X --> V["Durably revoke epoch"]
    V --> N["Cancel alarms and scoped notifications"]
```

`ReminderAuthority` is a production Java class independent of Android APIs. Its
store contains SHA-256 identity digests, UUID epochs/revisions and accepted times.
Its immutable snapshots prevent callers from mutating authority without a
checked write. A failed store write blocks the current runtime; it is never
reported as successful durable revocation.

`ReminderAlarms` adapts that policy to preferences, AlarmManager, PendingIntent
and NotificationManager. A complete owner/reminder/epoch/revision URI identifies
each PendingIntent; changing extras alone is not used for identity. The same
lock spans receiver consumption/posting and account revocation/removal, so an
old owner cannot post after revocation has been acknowledged.

## Startup and interrupted mutations

Restoration requires **both** a pending future owner-local reminder previously
marked scheduled **and** matching native accepted-time metadata. This prevents
a stale Hive row from recreating a cancelled alarm or restoring an obsolete time
after native rescheduling succeeded but the later record write failed.

Cancel and delivery consumption remove native acceptance. Owner suspension
revokes the active delivery epoch while retaining accepted metadata for later
reviewed restoration. Every re-arm receives a new delivery revision.

Legacy unscoped broadcasts are rejected. After the first upgrade, an old
`notificationScheduled=true` row without native acceptance is marked unconfirmed;
the app asks the owner to reschedule it. Past, disabled, completed and otherwise
unconfirmed reminders are not silently recreated. Startup reconciles the alert
setting without requesting a permission. A restoration warning distinguishes
saved reminders from schedules that could not be re-established.

The native metadata cache contains no title/body. Reminder text still travels
in Android's system-managed PendingIntent extras and notification content;
this change does not claim that text exists exclusively inside encrypted Hive.

## Notification availability

Scheduling and delivery check the saved reminder-alert preference, app-wide
notification availability and the Android 13+ notification permission. On
Android 8+ an existing `nimmy_alarm_channel` with `IMPORTANCE_NONE` also makes
notifications unavailable: scheduling returns `scheduled=false` with reason
`notifications_disabled`, and the receiver does not post through that channel.
A missing channel remains allowed because the receiver creates it before
posting. These checks do not create channels early or request permissions.

This boundary still requires physical-device verification: allow app-wide
notifications, disable only the reminder channel, and confirm scheduling is
reported unavailable; also verify first delivery when the channel does not yet
exist and suppression when a channel is disabled after an alarm was accepted.
An available channel does not establish that Android delivered a notification.

## Authentication and bootstrap ordering

The scheduler registers its cleanup hook immediately after native owner binding,
before any settings or repository awaits. Auth closes the old UI boundary
immediately and awaits native cleanup before reporting logout or admitting a
different owner. Retries use the captured old-owner lease and cannot cancel a
new owner's reminders. Provider-driven sign-out follows the same cleanup path.

Failures remain visible and retryable. A successful native cleanup followed by
failed credential persistence may leave the same owner's scheduler closed; the
application reloads that owner context instead of leaving unusable controls.
Partial bootstrap failure revokes the exact lease it created. Ordinary app
disposal closes resources without treating it as an account transition.

## Implementation dictionary

| File / symbol | Responsibility |
| --- | --- |
| `ReminderAuthority.activate/register/cancel/consume/deactivate` | Persistent owner/epoch/revision policy and accepted-time restoration |
| `ReminderAlarms` | Synchronized Android scheduling, cancellation, persistence and visible-notification cleanup |
| `NimmyAlarmReceiver` | Reject legacy/invalid delivery and post only through authority |
| `NimmyNativeBridge` reminder methods | Typed owner/epoch/reminder arguments and acknowledged native outcomes |
| `NativeReminderScheduler.initialize` | Bind owner, expose cleanup hook and reconcile accepted future schedules |
| `NativeReminderScheduler.schedule/cancel/closeOwnerSession` | Owner-current scheduling and awaited cleanup/retry |
| `AuthService.bindOwnerTransitionCleanup` | Native cleanup barrier for identity transitions |
| `AppBootstrap` and `NimmyApplication` | Owner context construction, failure cleanup and ordinary disposal distinction |

## Verification and remaining limits

The host harness tests the **actual production Java authority** with an
in-memory durable store: 16 cases and 150 assertions. The checked-in runner uses
`--release 17`, warnings as errors and no downloaded compiler. Flutter regression
cases cover native arguments, restoration eligibility, captured cleanup,
identity races and bootstrap ordering. Exact results are in
[the reminder evidence](evidence/2026-12-11-reminder-owner/README.md).

There is no automatic boot/timezone receiver in this slice. Reconciliation runs
when the owner workspace opens; reminders whose nominal time has passed need
review. Recurrence metadata is preserved, but creating or rescheduling a
reminder registers at most one alarm; automatic scheduling of the next
occurrence is not implemented. Force-stop, reboot, Doze, channel/notification
denial, inexact delivery, visible-notification removal and physical account switches still require
Android device evidence. Scheduling remains `setAndAllowWhileIdle`, with no new
exact-alarm permission or silent permission prompt.
