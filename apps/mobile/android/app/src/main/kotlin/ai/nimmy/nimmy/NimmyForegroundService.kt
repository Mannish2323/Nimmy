package ai.nimmy.nimmy

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.Bundle
import android.os.ResultReceiver
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import com.rementia.openwakeword.lib.WakeWordEngine
import com.rementia.openwakeword.lib.model.DetectionMode
import com.rementia.openwakeword.lib.model.WakeWordModel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch

/**
 * Visible, user-enabled microphone foreground service for local wake-word
 * detection. It has no repository, network, tool, or database dependency.
 * The service emits only state, phrase, timestamp, and confidence metadata.
 */
class NimmyForegroundService : Service() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val captureJob = SupervisorJob()
    private val captureScope = CoroutineScope(captureJob + Dispatchers.Default)
    private val engineMutex = Mutex()
    private val audioOwner = Any()
    private var captureGeneration = -1L
    @Volatile
    private var wakeWordEngine: WakeWordEngine? = null
    private var detectionJob: Job? = null
    private var startJob: Job? = null
    private var threshold = DEFAULT_THRESHOLD

    override fun onCreate() {
        super.onCreate()
        WakeWordRuntime.foregroundStarted(audioOwner)
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val generation = intent?.getLongExtra(EXTRA_GENERATION, -1L) ?: -1L
        when (intent?.action) {
            ACTION_STOP -> stopWakeDetection("user_stopped", WakeWordRuntime.requestPause(stopping = true))
            ACTION_PAUSE -> {
                @Suppress("DEPRECATION")
                val receiver = intent?.getParcelableExtra<ResultReceiver>(EXTRA_PAUSE_RECEIVER)
                pauseWakeDetection(intent?.getStringExtra(EXTRA_REASON) ?: "voice_pipeline", receiver, generation)
            }
            ACTION_RESUME -> resumeWakeDetection(generation)
            ACTION_START -> {
                threshold = (intent?.getFloatExtra(EXTRA_THRESHOLD, DEFAULT_THRESHOLD) ?: DEFAULT_THRESHOLD).coerceIn(MIN_THRESHOLD, MAX_THRESHOLD)
                startWakeDetection(generation)
            }
        }
        return START_NOT_STICKY
    }

    private fun startWakeDetection(generation: Long) {
        try {
            // Even a revoked startForegroundService dispatch must satisfy the
            // platform's foreground deadline. It never grants capture authority.
            ServiceCompat.startForeground(this, NOTIFICATION_ID,
                notification("Preparing local wake detection…"),
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE else 0)
            WakeWordRuntime.foregroundStarted(audioOwner)
        } catch (error: Throwable) {
            WakeWordRuntime.startDispatchFailed(generation)
            failAndStop("FOREGROUND_START_FAILED", "Android prevented the microphone service from starting.",
                "Open Nimmy and restart wake detection.", generation)
            stopSelf()
            return
        }
        if (!WakeWordRuntime.mayCapture(generation)) return
        if (!hasMicrophonePermission()) {
            failAndStop("MIC_PERMISSION_DENIED", "Microphone permission is required for wake detection.",
                "Enable microphone access before restarting wake detection.", generation); return
        }
        if (!hasVisibleNotificationPermission()) {
            failAndStop("NOTIFICATION_PERMISSION_DENIED", "A visible notification is required while wake detection uses the microphone.",
                "Enable Nimmy notifications and retry.", generation); return
        }
        if (WakeWordAssets.missing(this).isNotEmpty()) {
            failAndStop("WAKE_ENGINE_UNAVAILABLE", "The local Nimmy wake-word model is not installed.",
                "Install and validate wakeword/nimmy.onnx, then retry.", generation); return
        }
        if (wakeWordEngine != null) { resumeWakeDetection(generation); return }
        startJob?.cancel()
        startJob = scope.launch {
            engineMutex.withLock {
                if (!isActive || !WakeWordRuntime.mayCapture(generation)) return@withLock
                try {
                    if (wakeWordEngine != null) { resumeWakeDetection(generation); return@withLock }
                    val engine = WakeWordEngine(context = applicationContext,
                        models = listOf(WakeWordModel(name = WAKE_PHRASE_LABEL, modelPath = WakeWordAssets.NIMMY_MODEL, threshold = threshold)),
                        detectionMode = DetectionMode.SINGLE_BEST, detectionCooldownMs = DETECTION_COOLDOWN_MS, scope = captureScope)
                    if (!isActive || !WakeWordRuntime.mayCapture(generation)) { engine.release(); return@withLock }
                    wakeWordEngine = engine
                    detectionJob = scope.launch {
                        engine.detections.collect { detection ->
                            engineMutex.withLock {
                                if (wakeWordEngine !== engine) return@withLock
                                val detectedGeneration = captureGeneration
                                releaseCapture()
                                WakeWordRuntime.runCurrent(detectedGeneration) {
                                    if (WakeWordRuntime.mayCapture(detectedGeneration)) {
                                        WakeWordRuntime.publishDetection(phrase = detection.model.name, score = detection.score)
                                        updateNotification("Wake detected — listening for your command")
                                    }
                                }
                            }
                        }
                    }
                    val started = WakeWordRuntime.runCurrent(generation) {
                        captureGeneration = generation
                        WakeWordRuntime.holdAudio(audioOwner)
                        engine.start()
                        WakeWordRuntime.updateStatus(WakeWordRuntime.STATUS_ACTIVE, running = true)
                        updateNotification("Wake detection active • Say “Hey Nimmy”")
                    }
                    if (!started) {
                        detectionJob?.cancel(); detectionJob = null
                        engine.release(); wakeWordEngine = null
                    }
                } catch (error: CancellationException) { throw error }
                catch (_: Throwable) {
                    failAndStop("WAKE_ENGINE_UNAVAILABLE", "Local wake detection could not start on this device.",
                        "Return to Nimmy and retry or use the microphone button.", generation)
                }
            }
        }
    }

    // Dependency stop() requests cancellation only. Await owned recording jobs
    // before acknowledging the AudioRecord close/finally path.
    private suspend fun releaseCapture() {
        val jobs = captureJob.children.toList()
        wakeWordEngine?.stop()
        jobs.forEach { it.cancelAndJoin() }
        WakeWordRuntime.releaseAudio(audioOwner)
    }

    private fun pauseWakeDetection(reason: String, receiver: ResultReceiver?, generation: Long) {
        if (!WakeWordRuntime.isCurrent(generation)) {
            receiver?.send(1, Bundle().apply { putBoolean("audioReleased", false) }); return
        }
        startJob?.cancel()
        scope.launch {
            var released = false
            try {
                withTimeout(2500) {
                    engineMutex.withLock {
                        if (!WakeWordRuntime.isCurrent(generation)) return@withLock
                        releaseCapture()
                        WakeWordRuntime.runCurrent(generation) {
                            released = WakeWordRuntime.audioReleased
                            WakeWordRuntime.updateStatus(WakeWordRuntime.STATUS_PAUSED, running = WakeWordRuntime.serviceRunning, reason = reason)
                            updateNotification("Wake detection paused while Nimmy is handling audio")
                        }
                    }
                }
                receiver?.send(if (released) 0 else 1, Bundle().apply { putBoolean("audioReleased", released) })
            } catch (_: Exception) { receiver?.send(1, Bundle().apply { putBoolean("audioReleased", false) }) }
        }
    }

    private fun resumeWakeDetection(generation: Long) {
        if (!WakeWordRuntime.mayCapture(generation)) return
        if (!WakeWordRuntime.serviceRunning || wakeWordEngine == null) { startWakeDetection(generation); return }
        if (!hasMicrophonePermission()) {
            failAndStop("MIC_PERMISSION_DENIED", "Microphone permission was revoked.",
                "Enable microphone access before restarting wake detection.", generation); return
        }
        scope.launch {
            engineMutex.withLock {
                if (!isActive || !WakeWordRuntime.mayCapture(generation)) return@withLock
                try {
                    WakeWordRuntime.runCurrent(generation) {
                        captureGeneration = generation
                        WakeWordRuntime.holdAudio(audioOwner)
                        wakeWordEngine?.start()
                        WakeWordRuntime.updateStatus(WakeWordRuntime.STATUS_ACTIVE, running = true)
                        updateNotification("Wake detection active • Say “Hey Nimmy”")
                    }
                } catch (error: CancellationException) { throw error }
                catch (_: Throwable) {
                    failAndStop("MIC_UNAVAILABLE", "The microphone is unavailable to the wake detector.",
                        "Close other microphone apps and retry.", generation)
                }
            }
        }
    }

    private fun stopWakeDetection(reason: String, generation: Long) {
        if (!WakeWordRuntime.isCurrent(generation)) return
        startJob?.cancel(); startJob = null; detectionJob?.cancel(); detectionJob = null
        scope.launch {
            try {
                withTimeout(2500) {
                    engineMutex.withLock {
                        if (!WakeWordRuntime.isCurrent(generation)) return@withLock
                        releaseCapture(); wakeWordEngine?.release(); wakeWordEngine = null
                    }
                }
            } catch (_: Exception) {
                // Do not certify release on timeout. onDestroy cancels the
                // owned capture scope and publishes stopped only after join.
            } finally {
                WakeWordRuntime.runCurrent(generation) {
                    // onDestroy keeps the cleanup state if a join timed out.
                    if (WakeWordRuntime.audioReleased) WakeWordRuntime.foregroundStopped(audioOwner, reason)
                    ServiceCompat.stopForeground(this@NimmyForegroundService, ServiceCompat.STOP_FOREGROUND_REMOVE)
                    stopSelf()
                }
            }
        }
    }

    private fun failAndStop(code: String, message: String, recovery: String, generation: Long) {
        WakeWordRuntime.runCurrent(generation) {
            WakeWordRuntime.publishError(code, message, recovery)
            stopWakeDetection("error:$code", WakeWordRuntime.requestPause(stopping = true))
        }
    }

    private fun hasMicrophonePermission(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED

    private fun hasVisibleNotificationPermission(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        val channel = NotificationChannel(
            NOTIFICATION_CHANNEL_ID,
            "Nimmy wake detection",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Shows when Nimmy is listening locally for its wake phrase."
            setSound(null, null)
            enableVibration(false)
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun notification(content: String): Notification {
        val openAppIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openApp = PendingIntent.getActivity(
            this,
            0,
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val stopIntent = Intent(this, NimmyForegroundService::class.java).apply {
            action = ACTION_STOP
        }
        val stopAction = PendingIntent.getService(
            this,
            1,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return NotificationCompat.Builder(this, NOTIFICATION_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_nimmy_mic)
            .setContentTitle("Nimmy microphone active")
            .setContentText(content)
            .setContentIntent(openApp)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .addAction(0, "Turn off", stopAction)
            .build()
    }

    private fun updateNotification(content: String) {
        val manager = getSystemService(NotificationManager::class.java)
        manager.notify(NOTIFICATION_ID, notification(content))
    }

    override fun onDestroy() {
        val engine = wakeWordEngine
        WakeWordRuntime.foregroundDestroying(audioOwner)
        captureJob.invokeOnCompletion {
            runCatching { engine?.release() }
            WakeWordRuntime.releaseAudio(audioOwner)
            WakeWordRuntime.foregroundStopped(audioOwner, "service_destroyed")
        }
        captureJob.cancel(); detectionJob?.cancel(); wakeWordEngine = null; scope.cancel()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        private const val TAG = "NimmyWakeService"
        private const val NOTIFICATION_CHANNEL_ID = "nimmy_wake_detection"
        private const val NOTIFICATION_ID = 41021
        private const val WAKE_PHRASE_LABEL = "Hey Nimmy / Nimmy"
        private const val DETECTION_COOLDOWN_MS = 2_500L
        private const val DEFAULT_THRESHOLD = 0.50f
        private const val MIN_THRESHOLD = 0.05f
        private const val MAX_THRESHOLD = 0.95f

        const val ACTION_START = "ai.nimmy.nimmy.action.START_WAKE_DETECTION"
        const val ACTION_STOP = "ai.nimmy.nimmy.action.STOP_WAKE_DETECTION"
        const val ACTION_PAUSE = "ai.nimmy.nimmy.action.PAUSE_WAKE_DETECTION"
        const val ACTION_RESUME = "ai.nimmy.nimmy.action.RESUME_WAKE_DETECTION"
        const val EXTRA_GENERATION = "request_generation"
        const val EXTRA_REASON = "reason"
        const val EXTRA_THRESHOLD = "threshold"
        const val EXTRA_PAUSE_RECEIVER = "pause_receiver"
    }
}
