package com.nimmy.android

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.util.concurrent.TimeUnit

/**
 * NimmyTaskWorker
 * Background sync worker that polls Nimmy Server `/tasks/due`
 * and reports execution status back to `/tasks/{task_id}/complete`.
 */
class NimmyTaskWorker(
    private val context: Context,
    params: WorkerParameters,
) : CoroutineWorker(context, params) {

    private val client = OkHttpClient.Builder()
        .connectTimeout(10, TimeUnit.SECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        .build()

    companion object {
        const val CHANNEL_ID = "nimmy_task_reminders"
        const val WORK_NAME = "nimmy_periodic_task_sync"

        fun schedulePeriodic(context: Context) {
            val constraints = Constraints.Builder()
                .setRequiredNetworkType(NetworkType.CONNECTED)
                .build()

            val workRequest = PeriodicWorkRequestBuilder<NimmyTaskWorker>(15, TimeUnit.MINUTES)
                .setConstraints(constraints)
                .build()

            WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                WORK_NAME,
                ExistingPeriodicWorkPolicy.KEEP,
                workRequest,
            )
        }
    }

    override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
        val prefs = context.getSharedPreferences("nimmy_android_prefs", Context.MODE_PRIVATE)
        val baseUrl = prefs.getString("server_url", "http://192.168.1.50:8081")?.trim()?.removeSuffix("/") ?: return@withContext Result.failure()
        val token = prefs.getString("api_token", "nimmy-local-secret-change-me")?.trim() ?: ""

        val dueUrl = "$baseUrl/tasks/due"

        try {
            val request = Request.Builder()
                .url(dueUrl)
                .addHeader("X-Nimmy-Token", token)
                .get()
                .build()

            client.newCall(request).execute().use { resp ->
                if (!resp.isSuccessful) return@withContext Result.retry()

                val bodyStr = resp.body?.string().orEmpty()
                val json = JSONObject(bodyStr)
                val tasksArray = json.optJSONArray("tasks") ?: return@withContext Result.success()

                for (i in 0 until tasksArray.length()) {
                    val task = tasksArray.getJSONObject(i)
                    val taskId = task.getInt("id")
                    val title = task.optString("title", "Nimmy Reminder")
                    val actionType = task.optString("action_type", "reminder")
                    val payload = task.optJSONObject("payload") ?: JSONObject()

                    try {
                        executeSingleTask(taskId, title, actionType, payload)
                        reportTaskOutcome(baseUrl, token, taskId, "completed", null)
                    } catch (e: Exception) {
                        reportTaskOutcome(baseUrl, token, taskId, "failed", e.message ?: "Task error")
                    }
                }
            }
            Result.success()
        } catch (e: Exception) {
            Result.retry()
        }
    }

    private fun executeSingleTask(taskId: Int, title: String, actionType: String, payload: JSONObject) {
        when (actionType) {
            "reminder" -> {
                val note = payload.optString("note", title)
                showNotification(taskId, title, note)
            }
            "open_url" -> {
                val url = payload.optString("url", "")
                if (url.startsWith("http://") || url.startsWith("https://")) {
                    val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK
                    }
                    context.startActivity(intent)
                }
            }
            else -> {
                showNotification(taskId, "Task: $title", "Action '$actionType' received.")
            }
        }
    }

    private fun reportTaskOutcome(
        baseUrl: String,
        token: String,
        taskId: Int,
        status: String,
        errorReason: String?,
    ) {
        try {
            val completeUrl = "$baseUrl/tasks/$taskId/complete"
            val bodyJson = JSONObject().apply {
                put("status", status)
                if (errorReason != null) {
                    put("error_reason", errorReason)
                }
            }

            val req = Request.Builder()
                .url(completeUrl)
                .addHeader("X-Nimmy-Token", token)
                .addHeader("Content-Type", "application/json")
                .post(bodyJson.toString().toRequestBody("application/json".toMediaType()))
                .build()

            client.newCall(req).execute().close()
        } catch (_: Exception) {}
    }

    private fun showNotification(id: Int, title: String, message: String) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Nimmy Scheduled Reminders",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Alerts and reminders scheduled by Nimmy Assistant"
                enableVibration(true)
            }
            manager.createNotificationChannel(channel)
        }

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle("🌟 Nimmy: $title")
            .setContentText(message)
            .setStyle(NotificationCompat.BigTextStyle().bigText(message))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .build()

        manager.notify(id, notification)
    }
}
