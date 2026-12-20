package ai.nimmy.nimmy

import android.Manifest
import android.app.Notification
import android.app.KeyguardManager
import android.os.PowerManager
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeoutOrNull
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
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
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
    private val audioOwner = this
    private var captureGeneration = -1L
    @Volatile
    private var wakeWordEngine: NimmyWakeWordEngine? = null
    private var detectionJob: Job? = null
    private var startJob: Job? = null
    @Volatile private var speech: HandsFreeTurn? = null
    @Volatile private var turn: Job? = null
    private var permissionMonitor: Job? = null

    private fun privateRouteAvailable() = WakeWordRuntime.captureAllowed &&
        OwnerAccessRuntime.unlocked && getSystemService(PowerManager::class.java).isInteractive &&
        !getSystemService(KeyguardManager::class.java).isDeviceLocked

    // A private transcript is delivered only to the original visible owner.
    // The service's detector must already have acknowledged microphone release.
    internal fun command(
        ticket: Long,
        ready: () -> Unit,
        level: (Double) -> Unit,
        completed: (String?) -> Unit
    ): Job? {
        val pack = speech ?: return null
        val owner = Any()
        fun allowed() = privateRouteAvailable() && WakeWordRuntime.isCurrent(ticket) &&
            WakeWordRuntime.handsFree && WakeWordRuntime.status == WakeWordRuntime.STATUS_PAUSED
        if (!allowed() || !hasMicrophonePermission() || !hasVisibleNotificationPermission() ||
            !WakeWordRuntime.holdPrivateCommand(owner, ticket)) return null
        return captureScope.launch(start = CoroutineStart.UNDISPATCHED) {
            var result: String? = null
            try {
                kotlinx.coroutines.yield()
                result = pack.listen(::allowed, ready, level)
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { /* the caller gets no transcript */ }
            finally {
                WakeWordRuntime.releaseAudio(owner)
                completed(if (isActive && allowed()) result else null)
            }
        }
    }

    private fun monitorAccess() {
        if (permissionMonitor?.isActive == true) return
        permissionMonitor = scope.launch {
            while (isActive) {
                delay(3000)
                val ticket = WakeWordRuntime.generation
                if (!hasMicrophonePermission() || !hasVisibleNotificationPermission()) {
                    failAndStop("WAKE_ACCESS_REVOKED", "Microphone or notification access was removed.",
                        "Allow microphone and notifications in Settings.", ticket)
                    return@launch
                }
            }
        }
    }

    // Run after the detector's AudioRecord has actually been joined. The command
    // recording, transcript and response are never delivered to a Flutter route.
    private fun publicTurn(ticket: Long) {
        val pack = checkNotNull(speech)
        val owner = Any()
        check(WakeWordRuntime.holdAudio(owner, ticket))
        WakeWordRuntime.updateStatus(WakeWordRuntime.STATUS_PAUSED, reason = "hands_free_turn")
        turn = captureScope.launch(start = CoroutineStart.UNDISPATCHED) {
            val watchdog = scope.launch {
                delay(45000)
                if (WakeWordRuntime.isCurrent(ticket)) pack.interrupt()
            }
            try {
                kotlinx.coroutines.yield()
                val completed = withTimeoutOrNull(46000) {
                    pack.run({ WakeWordRuntime.mayCapture(ticket) && WakeWordRuntime.handsFree }) { label ->
                        WakeWordRuntime.runCurrent(ticket) { updateNotification(label) }
                    }
                    true
                }
                if (completed == null) throw IllegalStateException()
            } catch (cancel: CancellationException) { throw cancel }
            catch (_: Throwable) {
                WakeWordRuntime.runCurrent(ticket) {
                    updateNotification("Check your installed offline voice and microphone")
                }
                delay(2000)
            } finally {
                watchdog.cancel()
                WakeWordRuntime.releaseAudio(owner)
            }
            delay(420)
            if (isActive && WakeWordRuntime.mayCapture(ticket)) resumeWakeDetection(ticket)
        }
    }

    private fun onWake(event: NimmyWakeWordEngine.Event.Detection, ticket: Long) {
        if (WakeWordRuntime.handsFree && !privateRouteAvailable()) {
            publicTurn(ticket)
            return
        }
        WakeWordRuntime.publishDetection(phrase = event.phrase, score = event.score)
        updateNotification("Wake detected • Opening Voice Center")
        if (WakeWordRuntime.handsFree) scope.launch {
            // If Android backgrounds the activity while the event is in transit,
            // never replay the private activation on the next unlock.
            delay(1800)
            WakeWordRuntime.runCurrent(ticket) {
                if (!privateRouteAvailable() && WakeWordRuntime.status == WakeWordRuntime.STATUS_WAKE_DETECTED) {
                    WakeWordRuntime.continueIdleRun()?.let { resumeWakeDetection(it) }
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        WakeWordRuntime.foregroundStarted(audioOwner)
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val generation = intent?.getLongExtra(EXTRA_GENERATION, -1L) ?: -1L
        when (intent?.action) {
            ACTION_STOP -> {
                val stoppedGeneration = WakeWordRuntime.requestPause(stopping = true)
                // Publish the stop intent immediately, but no fabricated audio
                // release: the final stopped state still waits for recorder join.
                WakeWordRuntime.updateStatus(WakeWordRuntime.STATUS_PAUSED, reason = "notification_stopped")
                stopWakeDetection("notification_stopped", stoppedGeneration)
            }
            ACTION_PAUSE -> {
                @Suppress("DEPRECATION")
                val receiver = intent?.getParcelableExtra<ResultReceiver>(EXTRA_PAUSE_RECEIVER)
                pauseWakeDetection(intent?.getStringExtra(EXTRA_REASON) ?: "voice_pipeline", receiver, generation)
            }
            ACTION_RESUME -> resumeWakeDetection(generation)
            ACTION_START -> {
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
        if (!WakeWordRuntime.mayCapture(generation)) {
            if (!WakeWordRuntime.captureRequested) stopSelf()
            return
        }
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
        monitorAccess()
        startJob?.cancel()
        startJob = scope.launch {
            engineMutex.withLock {
                if (!isActive || !WakeWordRuntime.mayCapture(generation)) return@withLock
                try {
                    if (WakeWordRuntime.handsFree && speech == null) {
                        val pack = HandsFreeTurn(applicationContext, WakeWordRuntime.speechLocale)
                        if (!isActive || !WakeWordRuntime.mayCapture(generation)) {
                            pack.close()
                            return@withLock
                        }
                        speech = pack
                    }
                    if (wakeWordEngine != null) { resumeWakeDetection(generation); return@withLock }
                    val engine = try {
                        NimmyWakeWordEngine(context = applicationContext, scope = captureScope)
                    } catch (error: Throwable) {
                        WakeWordAssets.invalid()
                        throw error
                    }
                    if (!isActive || !WakeWordRuntime.mayCapture(generation)) { engine.release(); return@withLock }
                    wakeWordEngine = engine
                    detectionJob = scope.launch(start = CoroutineStart.UNDISPATCHED) {
                        engine.events.collect { event ->
                            try {
                                engineMutex.withLock {
                                    if (wakeWordEngine !== engine) return@withLock
                                    val detectedGeneration = event.generation
                                    if (detectedGeneration != captureGeneration) return@withLock
                                    when (event) {
                                        is NimmyWakeWordEngine.Event.Ready -> WakeWordRuntime.runCurrent(detectedGeneration) {
                                            if (WakeWordRuntime.mayCapture(detectedGeneration)) {
                                                WakeWordRuntime.updateStatus(WakeWordRuntime.STATUS_ACTIVE, running = true)
                                                updateNotification("Wake detection active • Say “Hey Nimmy”")
                                            }
                                        }
                                        is NimmyWakeWordEngine.Event.Detection -> {
                                            releaseCapture()
                                            WakeWordRuntime.runCurrent(detectedGeneration) {
                                                if (WakeWordRuntime.mayCapture(detectedGeneration)) {
                                                    onWake(event, detectedGeneration)
                                                }
                                            }
                                        }
                                        is NimmyWakeWordEngine.Event.Failure -> {
                                            releaseCapture()
                                            failAndStop(event.code, "Local wake detection stopped because the microphone or model failed.",
                                                "Return to Nimmy and retry, or use the microphone button.", detectedGeneration)
                                        }
                                    }
                                }
                            } catch (cancelled: CancellationException) { throw cancelled }
                            catch (_: Throwable) {
                                failAndStop("WAKE_AUDIO_RELEASE_FAILED", "Wake microphone cleanup could not be confirmed.",
                                    "Close and reopen Nimmy before using voice.", event.generation)
                            }
                        }
                    }
                    val started = WakeWordRuntime.runCurrent(generation) {
                        captureGeneration = generation
                        check(WakeWordRuntime.holdAudio(audioOwner, generation)) { "Wake audio ownership was revoked" }
                        engine.start(generation) { WakeWordRuntime.mayCapture(generation) }
                        // Ready comes only after actual recording + successful
                        // full-context inference, not after launching a coroutine.
                        WakeWordRuntime.updateStatus(WakeWordRuntime.STATUS_STARTING, running = true)
                        updateNotification("Preparing local wake detection…")
                    }
                    if (!started) {
                        detectionJob?.cancel(); detectionJob = null
                        engine.release(); wakeWordEngine = null
                    }
                } catch (error: CancellationException) { throw error }
                catch (_: Throwable) {
                    if (WakeWordAssets.validationError != null) {
                        failAndStop("WAKE_MODEL_INVALID", "The bundled wake model could not be validated.",
                            "Use the microphone button or install a verified Nimmy build.", generation)
                    } else {
                        failAndStop("WAKE_ENGINE_UNAVAILABLE", "Local wake detection could not start on this device.",
                            "Return to Nimmy and retry or use the microphone button.", generation)
                    }
                }
            }
        }
    }

    // stop() requests cancellation only. Await owned recording jobs
    // before acknowledging the AudioRecord close/finally path.
    private suspend fun releaseCapture() {
        turn?.cancel()
        speech?.interrupt()
        val jobs = captureJob.children.toList()
        wakeWordEngine?.stop()
        jobs.forEach { it.cancelAndJoin() }
        turn = null
        check(wakeWordEngine?.audioReleased != false) { "Wake microphone release was not confirmed" }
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
        if (!hasVisibleNotificationPermission()) {
            failAndStop("NOTIFICATION_PERMISSION_DENIED", "Wake detection needs a visible microphone notification.",
                "Enable Nimmy notifications and retry.", generation); return
        }
        scope.launch {
            engineMutex.withLock {
                if (!isActive || !WakeWordRuntime.mayCapture(generation)) return@withLock
                try {
                    releaseCapture()
                    WakeWordRuntime.runCurrent(generation) {
                        captureGeneration = generation
                        check(WakeWordRuntime.holdAudio(audioOwner, generation)) { "Wake audio ownership was revoked" }
                        wakeWordEngine?.start(generation) { WakeWordRuntime.mayCapture(generation) }
                        WakeWordRuntime.updateStatus(WakeWordRuntime.STATUS_STARTING, running = true)
                        updateNotification("Preparing local wake detection…")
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
        permissionMonitor?.cancel()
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

    private fun hasVisibleNotificationPermission(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return false
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && !manager.areNotificationsEnabled()) return false
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            manager.getNotificationChannel(NOTIFICATION_CHANNEL_ID)?.importance != NotificationManager.IMPORTANCE_NONE
    }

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
            .setContentTitle("Nimmy wake detection")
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
        speech?.interrupt()
        WakeWordRuntime.foregroundDestroying(audioOwner)
        captureJob.invokeOnCompletion {
            runCatching { speech?.close() }
            speech = null
            if (engine?.audioReleased != false) {
                runCatching { engine?.release() }
                WakeWordRuntime.releaseAudio(audioOwner)
                WakeWordRuntime.foregroundStopped(audioOwner, "service_destroyed")
            } else {
                WakeWordRuntime.publishError("WAKE_AUDIO_RELEASE_FAILED", "Microphone cleanup could not be confirmed.",
                    "Close and reopen Nimmy before using voice.")
            }
        }
        engine?.stop() // Also unblock any in-flight AudioRecord.read before joining.
        captureJob.cancel(); detectionJob?.cancel(); wakeWordEngine = null; scope.cancel()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        private const val TAG = "NimmyWakeService"
        private const val NOTIFICATION_CHANNEL_ID = "nimmy_wake_detection"
        private const val NOTIFICATION_ID = 41021

        const val ACTION_START = "ai.nimmy.nimmy.action.START_WAKE_DETECTION"
        const val ACTION_STOP = "ai.nimmy.nimmy.action.STOP_WAKE_DETECTION"
        const val ACTION_PAUSE = "ai.nimmy.nimmy.action.PAUSE_WAKE_DETECTION"
        const val ACTION_RESUME = "ai.nimmy.nimmy.action.RESUME_WAKE_DETECTION"
        const val EXTRA_GENERATION = "request_generation"
        const val EXTRA_REASON = "reason"
        const val EXTRA_PAUSE_RECEIVER = "pause_receiver"
    }
}
