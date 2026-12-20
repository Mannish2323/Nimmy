package ai.nimmy.nimmy

import ai.nimmy.nimmy.reminders.ReminderAuthority
import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject

/** Android adapter. Every registry mutation and notification delivery uses one lock. */
object ReminderAlarms {
    const val ACTION = "ai.nimmy.nimmy.REMINDER_V2"
    const val EXTRA_VERSION = "reminder_version"
    const val EXTRA_OWNER = "reminder_owner"
    const val EXTRA_REMINDER = "reminder_key"
    const val EXTRA_EPOCH = "reminder_epoch"
    const val EXTRA_REVISION = "reminder_revision"
    const val EXTRA_TIME = "reminder_time"
    private const val NOTIFICATION_PREFIX = "nimmy-reminder:"
    private val lock = Any()
    private var authority: ReminderAuthority? = null

    private fun registry(context: Context): ReminderAuthority =
        authority ?: ReminderAuthority(PreferenceStore(context.applicationContext)).also { authority = it }

    fun activate(context: Context, ownerId: String): Map<String, Any> = synchronized(lock) {
        val registry = try {
            registry(context)
        } catch (error: RuntimeException) {
            clearDisplayedReminders(context)
            throw error
        }
        val before = try {
            registry.entries()
        } catch (error: RuntimeException) {
            clearDisplayedReminders(context)
            throw error
        }
        val binding = try {
            registry.activate(ownerId)
        } catch (error: RuntimeException) {
            // The registry fails closed in this process; still attempt OS cleanup.
            cancelArtifacts(context, before)
            clearDisplayedReminders(context)
            throw error
        }
        val cancelled = cancelArtifacts(context, binding.previous)
        val hidden = clearDisplayedReminders(context)
        if (!cancelled || !hidden) {
            runCatching { registry.deactivate(ownerId, binding.epoch) }
            throw IllegalStateException("Previous reminder cleanup could not be confirmed")
        }
        mapOf("active" to true, "epoch" to binding.epoch)
    }

    fun deactivate(context: Context, ownerId: String, epoch: String): Boolean = synchronized(lock) {
        val registry = registry(context)
        val ownerKey = ReminderAuthority.digest(ownerId)
        val before = runCatching { registry.entries() }.getOrDefault(emptyList())
        val revoked = try {
            registry.deactivate(ownerId, epoch)
        } catch (_: RuntimeException) {
            // Never let stale cleanup cancel artifacts from a newer lease.
            cancelArtifacts(context, before.filter { it.ownerKey == ownerKey && it.epoch == epoch })
            clearDisplayedReminders(context, ownerKey = ownerKey, epoch = epoch, includeLegacy = false)
            return@synchronized false
        }
        if (revoked == null) {
            // Retry a partially completed cleanup only while no owner is active.
            // An old A lease must never clear notifications after B has bound.
            if (!registry.isInactive()) return@synchronized true
            val cancelled = cancelArtifacts(context, before)
            val hidden = clearDisplayedReminders(context)
            return@synchronized cancelled && hidden
        }
        // Durable revocation precedes OS cancellation and notification removal.
        val cancelled = cancelArtifacts(context, revoked)
        val hidden = clearDisplayedReminders(context)
        cancelled && hidden
    }

    fun schedule(
        context: Context,
        ownerId: String,
        epoch: String,
        reminderId: String,
        title: String,
        body: String,
        triggerAtMillis: Long,
        restoreOnly: Boolean
    ): Map<String, Any> = synchronized(lock) {
        val registry = registry(context)
        if (!registry.isCurrent(ownerId, epoch)) {
            return@synchronized mapOf("scheduled" to false, "reason" to "owner_closed")
        }
        if (!notificationsEnabled(context)) {
            return@synchronized mapOf("scheduled" to false, "reason" to "notifications_disabled")
        }
        if (triggerAtMillis <= System.currentTimeMillis()) {
            return@synchronized mapOf("scheduled" to false, "reason" to "past")
        }
        val registration = try {
            registry.register(ownerId, epoch, reminderId, triggerAtMillis, System.currentTimeMillis(), restoreOnly)
        } catch (_: RuntimeException) {
            return@synchronized mapOf("scheduled" to false, "reason" to "registry_unavailable")
        } ?: return@synchronized mapOf("scheduled" to false, "reason" to "acceptance_mismatch")

        val entry = registration.entry
        if (registration.previous != null && !cancelArtifacts(context, listOf(registration.previous))) {
            runCatching { registry.cancel(ownerId, epoch, reminderId) }
            return@synchronized mapOf("scheduled" to false, "reason" to "previous_alarm_cleanup_failed")
        }
        val intent = alarmIntent(context, entry).apply {
            putExtra(NimmyAlarmReceiver.EXTRA_TITLE, title)
            putExtra(NimmyAlarmReceiver.EXTRA_BODY, body)
            putExtra(EXTRA_VERSION, 2)
            putExtra(EXTRA_OWNER, entry.ownerKey)
            putExtra(EXTRA_REMINDER, entry.reminderKey)
            putExtra(EXTRA_EPOCH, entry.epoch)
            putExtra(EXTRA_REVISION, entry.revision)
            putExtra(EXTRA_TIME, entry.triggerAtMillis)
        }
        try {
            val pending = PendingIntent.getBroadcast(
                context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            // Keep the existing inexact semantics. This never requests permissions.
            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pending)
            mapOf("scheduled" to true)
        } catch (_: RuntimeException) {
            runCatching { registry.cancel(ownerId, epoch, reminderId) }
            cancelArtifacts(context, listOf(entry))
            mapOf("scheduled" to false, "reason" to "alarm_unavailable")
        }
    }

    fun cancel(context: Context, ownerId: String, epoch: String, reminderId: String): Boolean = synchronized(lock) {
        val registry = registry(context)
        if (!registry.isCurrent(ownerId, epoch)) return@synchronized false
        val previous = try {
            registry.cancel(ownerId, epoch, reminderId)
        } catch (_: RuntimeException) {
            return@synchronized false
        }
        val cancelled = previous == null || cancelArtifacts(context, listOf(previous))
        // Consumed entries are no longer in the admission cache, but their
        // already displayed notifications still belong to this exact lease.
        val hidden = clearDisplayedReminders(
            context, ReminderAuthority.digest(ownerId), epoch, ReminderAuthority.digest(reminderId), false
        )
        cancelled && hidden
    }

    fun deliverIfCurrent(context: Context, intent: Intent, notify: (String) -> Boolean): Boolean = synchronized(lock) {
        // Version-one intents contained no owner authority. Never display them.
        if (intent.action != ACTION || intent.getIntExtra(EXTRA_VERSION, 0) != 2) return@synchronized false
        val ownerKey = intent.getStringExtra(EXTRA_OWNER) ?: return@synchronized false
        val reminderKey = intent.getStringExtra(EXTRA_REMINDER) ?: return@synchronized false
        val epoch = intent.getStringExtra(EXTRA_EPOCH) ?: return@synchronized false
        val revision = intent.getStringExtra(EXTRA_REVISION) ?: return@synchronized false
        val triggerAtMillis = intent.getLongExtra(EXTRA_TIME, 0)
        val incoming = try {
            ReminderAuthority.Entry(ownerKey, reminderKey, epoch, revision, triggerAtMillis)
        } catch (_: RuntimeException) {
            return@synchronized false
        }
        if (intent.dataString != incoming.identity()) return@synchronized false
        val entry = try {
            registry(context).consume(ownerKey, epoch, reminderKey, revision, triggerAtMillis, System.currentTimeMillis())
        } catch (_: RuntimeException) {
            return@synchronized false
        } ?: return@synchronized false
        if (!notificationsEnabled(context)) return@synchronized false
        try {
            // Do not release the lock between admission and notify: an old
            // owner cannot post after a newer owner finished revoking it.
            notify(entry.notificationTag())
        } catch (_: RuntimeException) {
            false
        }
    }

    private fun alarmIntent(context: Context, entry: ReminderAuthority.Entry) =
        Intent(context, NimmyAlarmReceiver::class.java).apply {
            action = ACTION
            data = Uri.parse(entry.identity())
        }

    private fun cancelArtifacts(context: Context, entries: List<ReminderAuthority.Entry>): Boolean {
        var complete = true
        for (entry in entries) {
            var pending: PendingIntent? = null
            try {
                pending = PendingIntent.getBroadcast(
                    context, 0, alarmIntent(context, entry), PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
                )
                if (pending != null) {
                    (context.getSystemService(Context.ALARM_SERVICE) as AlarmManager).cancel(pending)
                }
            } catch (_: RuntimeException) {
                complete = false
            }
            try {
                pending?.cancel()
            } catch (_: RuntimeException) {
                complete = false
            }
            try {
                (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                    .cancel(entry.notificationTag(), 0)
            } catch (_: RuntimeException) {
                complete = false
            }
        }
        return complete
    }

    private fun clearDisplayedReminders(
        context: Context,
        ownerKey: String? = null,
        epoch: String? = null,
        reminderKey: String? = null,
        includeLegacy: Boolean = true
    ): Boolean = try {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        var complete = true
        for (notice in manager.activeNotifications) {
            val parts = notice.tag?.split(':')
            val owned = parts != null && parts.size == 5 && parts[0] == NOTIFICATION_PREFIX.dropLast(1) &&
                (ownerKey == null || parts[1] == ownerKey) &&
                (reminderKey == null || parts[2] == reminderKey) &&
                (epoch == null || parts[3] == epoch)
            val legacy = includeLegacy && if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                notice.notification.channelId == NimmyAlarmReceiver.ALARM_CHANNEL_ID
            } else {
                notice.tag == null && notice.notification.extras
                    ?.getString(Notification.EXTRA_TITLE)?.equals("Nimmy reminder", ignoreCase = true) == true
            }
            if (owned || legacy) {
                try {
                    manager.cancel(notice.tag, notice.id)
                } catch (_: RuntimeException) {
                    complete = false
                }
            }
        }
        complete
    } catch (_: RuntimeException) {
        false
    }

    private fun notificationsEnabled(context: Context): Boolean {
        return try {
            if (!context.getSharedPreferences("nimmy_notification_preferences", Context.MODE_PRIVATE)
                    .getBoolean("alerts_enabled", true)) false
            else if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED) false
            else {
                val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                manager.areNotificationsEnabled() &&
                    (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                        manager.getNotificationChannel(NimmyAlarmReceiver.ALARM_CHANNEL_ID)?.importance != NotificationManager.IMPORTANCE_NONE)
            }
        } catch (_: RuntimeException) {
            false
        }
    }

    private class PreferenceStore(context: Context) : ReminderAuthority.Store {
        private val preferences = context.getSharedPreferences("nimmy_reminder_registry_v2", Context.MODE_PRIVATE)

        override fun read(): ReminderAuthority.State {
            val encoded = preferences.getString("snapshot", null) ?: return ReminderAuthority.State.empty()
            return try {
                val document = JSONObject(encoded)
                if (document.getInt("version") != 2) return ReminderAuthority.State.empty()
                val accepted = linkedMapOf<String, ReminderAuthority.Entry>()
                val entries = document.getJSONArray("accepted")
                for (index in 0 until entries.length()) {
                    val item = entries.getJSONObject(index)
                    val entry = ReminderAuthority.Entry(
                        item.getString("owner"), item.getString("reminder"), item.getString("epoch"),
                        item.getString("revision"), item.getLong("time")
                    )
                    if (accepted.put(entry.key(), entry) != null) return ReminderAuthority.State.empty()
                }
                ReminderAuthority.State(document.getString("owner"), document.getString("epoch"), accepted)
            } catch (_: Exception) {
                // This is a derived native admission cache, not the owner vault.
                // Missing/corrupt/unknown data grants no delivery authority.
                ReminderAuthority.State.empty()
            }
        }

        override fun write(state: ReminderAuthority.State): Boolean {
            val entries = JSONArray()
            for (entry in state.accepted.values) {
                entries.put(JSONObject().put("owner", entry.ownerKey).put("reminder", entry.reminderKey)
                    .put("epoch", entry.epoch).put("revision", entry.revision).put("time", entry.triggerAtMillis))
            }
            val document = JSONObject().put("version", 2).put("owner", state.ownerKey)
                .put("epoch", state.epoch).put("accepted", entries)
            return preferences.edit().putString("snapshot", document.toString()).commit()
        }
    }
}
