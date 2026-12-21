package ai.nimmy.nimmy

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.Bundle
import android.os.ResultReceiver
import android.os.Looper
import android.provider.Settings
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import java.util.UUID

/**
 * Allow-listed Flutter-to-Android bridge. Wake detection can control only its
 * microphone foreground service and emit events; it receives no database,
 * network, repository, or tool-execution authority.
 */
class NimmyBridgeChannel(private val context: Context) :
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {

    private val mainHandler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private var textToSpeech: TextToSpeech? = null
    private var pendingSpeechResult: MethodChannel.Result? = null
    private var pendingSpeechId: String? = null
    private var speechGeneration: Long = 0
    private val wakeEventListener: (Map<String, Any?>) -> Unit = { event ->
        mainHandler.post { eventSink?.success(event) }
    }

    companion object {
        const val CHANNEL_NAME = "ai.nimmy.nimmy/bridge"
        const val EVENT_CHANNEL_NAME = "ai.nimmy.nimmy/wake_events"

        fun register(messenger: BinaryMessenger, context: Context): NimmyBridgeChannel {
            val handler = NimmyBridgeChannel(context.applicationContext)
            MethodChannel(messenger, CHANNEL_NAME).setMethodCallHandler(handler)
            EventChannel(messenger, EVENT_CHANNEL_NAME).setStreamHandler(handler)
            return handler
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        WakeWordRuntime.subscribe(wakeEventListener)
    }

    override fun onCancel(arguments: Any?) {
        WakeWordRuntime.unsubscribe(wakeEventListener)
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method in setOf("launchApp", "playNaturalVoice", "speak", "scheduleAlarm", "cancelAlarm", "startWakeWordDetection", "resumeWakeWordDetection") && !OwnerAccessRuntime.unlocked) {
            result.error("OWNER_LOCKED", "Unlock Nimmy before this action.", null); return
        }
        if (call.method in setOf("startWakeWordDetection", "resumeWakeWordDetection") && !WakeWordRuntime.captureAllowed) {
            result.success(operationFailure("FOREGROUND_REQUIRED", "Open and unlock Nimmy to enable wake detection.", "Return to Nimmy and retry.")); return
        }
        when (call.method) {
            "getDeviceInfo" -> getDeviceInfo(result)
            "launchApp" -> launchApp(call, result)
            "deviceVoiceCommand" -> {
                if (!WakeWordRuntime.captureAllowed || !OwnerAccessRuntime.unlocked) {
                    result.success(mapOf("status" to "blocked", "message" to "Open and unlock Nimmy to use phone controls."))
                } else {
                    val text = (call.arguments as? Map<*, *>)?.get("text") as? String
                    if (text == null) result.error("INVALID_ARGUMENT", "A phone command is required.", null)
                    else result.success(DeviceVoiceIntentLauncher(context).handle(text))
                }
            }
            "checkPermissions" -> checkPermissions(result)
            "playNaturalVoice" -> playNaturalVoice(call, result)
            "naturalVoicePosition" -> {
                // No microphone access: report only the active owner's playback clock.
                val position = try {
                    val player = naturalPlayer
                    if (OwnerAccessRuntime.unlocked && player?.isPlaying == true)
                        player.currentPosition else null
                } catch (_: Exception) { null }
                result.success(position)
            }
            "speak" -> speak(call, result)
            "stopSpeaking" -> stopSpeaking(result)
            "activateReminderOwner" -> activateReminderOwner(call, result)
            "deactivateReminderOwner" -> deactivateReminderOwner(call, result)
            "scheduleAlarm" -> scheduleAlarm(call, result, false)
            "restoreReminderAlarm" -> scheduleAlarm(call, result, true)
            "cancelAlarm" -> cancelAlarm(call, result)
            "setReminderAlertsEnabled" -> {
                val enabled = call.argument<Boolean>("enabled")
                if (enabled == null) result.error("INVALID_ARGUMENT", "enabled is required", null)
                else result.success(context.getSharedPreferences("nimmy_notification_preferences", Context.MODE_PRIVATE).edit().putBoolean("alerts_enabled", enabled).commit())
            }
            "getWakeWordCapabilities", "getWakeWordStatus" ->
                result.success(wakeWordCapabilities())
            "startWakeWordDetection" -> startWakeWordDetection(call, result)
            "stopWakeWordDetection" -> stopWakeWordDetection(result)
            "pauseWakeWordDetection" -> pauseWakeWordDetection(call, result)
            "resumeWakeWordDetection" -> resumeWakeWordDetection(result)
            "isServiceRunning" -> result.success(WakeWordRuntime.serviceRunning)
            "canDrawOverlays" -> result.success(canDrawOverlays())
            "requestOverlayPermission" -> requestOverlayPermission(result)
            "startFloatingBubbleOverlay" -> startFloatingBubbleOverlay(call, result)
            "stopFloatingBubbleOverlay" -> stopFloatingBubbleOverlay(result)
            "isFloatingBubbleRunning" -> result.success(NimmyFloatingBubbleService.isRunning)
            "startBackgroundService",
            "stopBackgroundService",
            "startVoiceRecording",
            "stopVoiceRecording" -> result.error(
                "NOT_AVAILABLE_IN_MVP",
                "Background recording is not available. Wake detection uses a separate visible service.",
                null
            )
            else -> result.notImplemented()
        }
    }

    private fun wakeWordCapabilities(): Map<String, Any?> {
        val missingAssets = WakeWordAssets.missing(context)
        val validated = WakeWordAssets.validatedManifest
        return mapOf(
            "supported" to true,
            "local" to true,
            "serviceRunning" to WakeWordRuntime.serviceRunning,
            "status" to WakeWordRuntime.status,
            "generation" to WakeWordRuntime.generation,
            "microphonePermission" to hasPermission(Manifest.permission.RECORD_AUDIO),
            "notificationPermission" to hasNotificationPermission(),
            "modelInstalled" to listOf(WakeWordAssets.NIMMY_MODEL, WakeWordAssets.MANIFEST, WakeWordAssets.GOLDEN).none { it in missingAssets },
            "featureModelsInstalled" to
                (!missingAssets.contains(WakeWordAssets.MEL_MODEL) &&
                 !missingAssets.contains(WakeWordAssets.EMBEDDING_MODEL)),
            "missingAssets" to missingAssets,
            "modelValidated" to (validated != null),
            "modelVersion" to validated?.version,
            "modelStatus" to (if (validated != null) "validated" else if (WakeWordAssets.validationError != null) "invalid" else "unverified"),
            "validationError" to WakeWordAssets.validationError,
            "experimental" to (validated?.experimental ?: true),
            "recommendedThreshold" to validated?.threshold,
            "activationScope" to "foreground_owner_unlocked",
            "phrases" to listOf("Hey Nimmy", "Nimmy"),
            "requiresVisibleNotification" to true,
            "canAutoStartAfterBoot" to false,
            "minimumAndroidSdk" to 23
        )
    }

    private fun startWakeWordDetection(call: MethodCall, result: MethodChannel.Result) {
        val capabilities = wakeWordCapabilities()
        val missing = capabilities["missingAssets"] as List<*>
        if (missing.isNotEmpty()) {
            result.success(
                operationFailure(
                    "WAKE_ENGINE_UNAVAILABLE",
                    "The trained Nimmy wake-word model is not installed.",
                    "Install wakeword/nimmy.onnx and retry.",
                    extras = mapOf("missingAssets" to missing)
                )
            )
            return
        }
        if (!hasPermission(Manifest.permission.RECORD_AUDIO)) {
            result.success(
                operationFailure(
                    "MIC_PERMISSION_DENIED",
                    "Microphone permission is required for wake detection.",
                    "Enable microphone access in Nimmy permissions."
                )
            )
            return
        }
        if (!hasNotificationPermission()) {
            result.success(
                operationFailure(
                    "NOTIFICATION_PERMISSION_DENIED",
                    "A visible notification is required while the microphone is active.",
                    "Enable Nimmy notifications and retry."
                )
            )
            return
        }

        // The calibrated bundled manifest owns threshold. An arbitrary channel
        // argument must not silently turn a tested model into a different detector.
        val generation = WakeWordRuntime.requestStart()
        val serviceIntent = Intent(context, NimmyForegroundService::class.java).apply {
            action = NimmyForegroundService.ACTION_START
            putExtra(NimmyForegroundService.EXTRA_GENERATION, generation)
        }
        try {
            ContextCompat.startForegroundService(context, serviceIntent)
            result.success(
                mapOf(
                    "success" to true,
                    "status" to WakeWordRuntime.STATUS_STARTING,
                    "generation" to generation,
                    "local" to true
                )
            )
        } catch (error: Throwable) {
            WakeWordRuntime.startDispatchFailed(generation)
            WakeWordRuntime.publishError(
                "BACKGROUND_RESTRICTION",
                "Android prevented the microphone service from starting.",
                "Open Nimmy and enable wake detection while the app is visible."
            )
            result.success(
                operationFailure(
                    "BACKGROUND_RESTRICTION",
                    "Android prevented the microphone service from starting.",
                    "Open Nimmy and retry while the app is visible."
                )
            )
        }
    }

    private fun stopWakeWordDetection(result: MethodChannel.Result) {
        requestWakePause("user_stopped", result, stopping = true) {
            val stopped = context.stopService(Intent(context, NimmyForegroundService::class.java))
            WakeWordRuntime.updateStatus(WakeWordRuntime.STATUS_STOPPED, running = false, reason = "user_stopped")
            mapOf("success" to true, "wasRunning" to stopped, "status" to "stopped", "audioReleased" to true)
        }
    }

    private fun pauseWakeWordDetection(call: MethodCall, result: MethodChannel.Result) {
        requestWakePause(call.argument<String>("reason") ?: "voice_pipeline", result)
    }

    private fun requestWakePause(
        reason: String,
        result: MethodChannel.Result,
        stopping: Boolean = false,
        afterRelease: (() -> Map<String, Any?>)? = null
    ) {
        // Revoke queued starts/resumes before observing runtime state. A service
        // dispatch is pending even before Android calls onStartCommand().
        val generation = WakeWordRuntime.requestPause(stopping)
        var completed = false
        fun finish(value: Map<String, Any?>) {
            if (!completed) { completed = true; result.success(value + mapOf("generation" to generation)) }
        }
        fun released() {
            if (completed) return
            val current = WakeWordRuntime.runCurrent(generation) {
                if (!WakeWordRuntime.audioReleased) {
                    finish(operationFailure("AUDIO_NOT_RELEASED", "Audio release has not completed.", "Retry after wake detection stops."))
                } else {
                    finish(afterRelease?.invoke() ?: mapOf("success" to true, "status" to "paused", "audioReleased" to true))
                }
            }
            if (!current) finish(operationFailure("WAKE_OPERATION_SUPERSEDED", "A newer wake operation replaced this pause.", "Retry the audio handoff."))
        }
        if (!WakeWordRuntime.serviceRunning && !WakeWordRuntime.startPending) {
            released()
            return
        }
        val timeout = Runnable {
            finish(operationFailure("AUDIO_RELEASE_TIMEOUT", "Wake audio release was not acknowledged.", "Retry or turn off wake detection."))
        }
        val receiver = object : ResultReceiver(mainHandler) {
            override fun onReceiveResult(code: Int, data: Bundle?) {
                if (completed) return
                mainHandler.removeCallbacks(timeout)
                if (code == 0 && data?.getBoolean("audioReleased") == true) released()
                else finish(operationFailure("AUDIO_NOT_RELEASED", "Wake audio cleanup did not finish.", "Retry when audio is released."))
            }
        }
        mainHandler.postDelayed(timeout, 3000)
        try {
            context.startService(Intent(context, NimmyForegroundService::class.java).apply {
                action = NimmyForegroundService.ACTION_PAUSE
                putExtra(NimmyForegroundService.EXTRA_REASON, reason)
                putExtra(NimmyForegroundService.EXTRA_GENERATION, generation)
                putExtra(NimmyForegroundService.EXTRA_PAUSE_RECEIVER, receiver)
            })
        } catch (_: Exception) {
            mainHandler.removeCallbacks(timeout)
            finish(operationFailure("AUDIO_PAUSE_FAILED", "Wake audio pause failed.", "Retry from the app."))
        }
    }

    private fun resumeWakeWordDetection(result: MethodChannel.Result) {
        if (!WakeWordRuntime.serviceRunning) {
            result.success(operationFailure("SERVICE_NOT_RUNNING", "Wake detection is not active.", "Enable wake detection first."))
            return
        }
        val generation = WakeWordRuntime.requestResume()
        try {
            context.startService(Intent(context, NimmyForegroundService::class.java).apply {
                action = NimmyForegroundService.ACTION_RESUME
                putExtra(NimmyForegroundService.EXTRA_GENERATION, generation)
            })
            result.success(mapOf("success" to true, "status" to "starting", "generation" to generation))
        } catch (_: Exception) {
            result.success(operationFailure("WAKE_RESUME_FAILED", "Wake detection could not resume.", "Retry from the app."))
        }
    }

    private fun operationFailure(
        code: String,
        message: String,
        recovery: String,
        extras: Map<String, Any?> = emptyMap()
    ): Map<String, Any?> = mapOf(
        "success" to false,
        "errorCode" to code,
        "message" to message,
        "recovery" to recovery
    ) + extras

    private var naturalPlayer: android.media.MediaPlayer? = null
    private var naturalReply: MethodChannel.Result? = null

    private fun finishNatural(ok: Boolean) {
        val player = naturalPlayer
        naturalPlayer = null
        val reply = naturalReply
        naturalReply = null
        player?.release()
        reply?.success(ok)
    }

    private fun playNaturalVoice(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("wav")
        val volume = call.argument<Number>("volume")?.toFloat() ?: 0.85f
        if (Build.VERSION.SDK_INT < 23 || bytes == null || bytes.size !in 45..6000000 ||
            !volume.isFinite() || volume !in 0f..1f || !OwnerAccessRuntime.unlocked) {
            result.success(false)
            return
        }
        finishNatural(false)
        naturalReply = result
        try {
            val player = android.media.MediaPlayer()
            naturalPlayer = player
            player.setAudioAttributes(android.media.AudioAttributes.Builder()
                .setUsage(android.media.AudioAttributes.USAGE_MEDIA)
                .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SPEECH).build())
            player.setDataSource(object : android.media.MediaDataSource() {
                override fun getSize() = bytes.size.toLong()
                override fun close() {}
                override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
                    if (position < 0 || position >= bytes.size) return -1
                    val count = minOf(size, bytes.size - position.toInt())
                    bytes.copyInto(buffer, offset, position.toInt(), position.toInt() + count)
                    return count
                }
            })
            player.setVolume(volume, volume)
            player.setOnPreparedListener {
                if (naturalPlayer === it) {
                    if (!OwnerAccessRuntime.unlocked) finishNatural(false)
                    else try { it.start() } catch (_: Exception) { finishNatural(false) }
                }
            }
            player.setOnCompletionListener { if (naturalPlayer === it) finishNatural(true) }
            player.setOnErrorListener { failed, _, _ ->
                if (naturalPlayer === failed) finishNatural(false)
                true
            }
            player.prepareAsync()
        } catch (_: Exception) {
            finishNatural(false)
        }
    }

    private fun speak(call: MethodCall, result: MethodChannel.Result) {
        val text = call.argument<String>("text")?.trim()
        val locale = call.argument<String>("localeId") ?: "en-IN"
        val volume = call.argument<Number>("volume")?.toFloat() ?: 1f
        if (text.isNullOrEmpty() || locale !in setOf("en-IN", "hi-IN") || !volume.isFinite() || volume !in 0f..1f) {
            result.error("INVALID_ARGUMENT", "Valid text, localeId and volume are required.", null); return
        }
        val generation = ++speechGeneration
        val existing = textToSpeech
        if (existing != null) { speakWith(existing, text, result, locale, volume, generation); return }
        textToSpeech = TextToSpeech(context) { status ->
            mainHandler.post {
                if (generation != speechGeneration || !OwnerAccessRuntime.unlocked) { result.success(false); return@post }
                val ready = textToSpeech
                if (status == TextToSpeech.SUCCESS && ready != null) speakWith(ready, text, result, locale, volume, generation)
                else { textToSpeech = null; result.error("TTS_UNAVAILABLE", "Text-to-speech engine failed to initialize.", null) }
            }
        }
    }
    private fun speakWith(engine: TextToSpeech, text: String, result: MethodChannel.Result, locale: String, volume: Float, generation: Long) {
        if (generation != speechGeneration || !OwnerAccessRuntime.unlocked) { result.success(false); return }
        finishPendingSpeech(false); engine.stop()
        val languageStatus = engine.setLanguage(Locale.forLanguageTag(locale))
        if (languageStatus == TextToSpeech.LANG_MISSING_DATA || languageStatus == TextToSpeech.LANG_NOT_SUPPORTED) {
            result.error("TTS_LANGUAGE_UNAVAILABLE", "The configured speech language is unavailable.", null); return
        }
        val utteranceId = "nimmy-${UUID.randomUUID()}"
        pendingSpeechResult = result; pendingSpeechId = utteranceId; engine.setSpeechRate(0.92f)
        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(id: String?) = Unit
            override fun onDone(id: String?) { mainHandler.post { if (id == pendingSpeechId && id == utteranceId) finishPendingSpeech(true) } }
            @Deprecated("Deprecated in Java")
            override fun onError(id: String?) { mainHandler.post { if (id == pendingSpeechId && id == utteranceId) finishPendingSpeech(false, "TTS_FAILED") } }
            override fun onError(id: String?, errorCode: Int) { onError(id) }
        })
        val params = Bundle().apply { putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, volume) }
        if (engine.speak(text, TextToSpeech.QUEUE_FLUSH, params, utteranceId) == TextToSpeech.ERROR) finishPendingSpeech(false, "TTS_FAILED")
    }
    private fun finishPendingSpeech(success: Boolean, errorCode: String? = null) {
        val pending = pendingSpeechResult ?: return
        pendingSpeechResult = null; pendingSpeechId = null
        mainHandler.post {
            if (errorCode == null) pending.success(success) else pending.error(errorCode, "Text-to-speech did not complete.", null)
        }
    }
    private fun stopSpeaking(result: MethodChannel.Result) {
        finishNatural(false)
        ++speechGeneration
        val status = textToSpeech?.stop() ?: TextToSpeech.SUCCESS
        // On ERROR the original utterance may still be playing. Keep its
        // completion pending so Dart cannot free the audio lease prematurely.
        if (status != TextToSpeech.ERROR) finishPendingSpeech(false)
        result.success(status != TextToSpeech.ERROR)
    }
    fun stopPrivateAudio() {
        finishNatural(false)
        ++speechGeneration; textToSpeech?.stop(); textToSpeech?.shutdown(); textToSpeech = null; finishPendingSpeech(false)
        stopWakeForOwnerBoundary("owner_locked")
    }
    fun stopWakeForOwnerBoundary(reason: String) {
        // Revocation is synchronous. onDestroy publishes stopped only after
        // owned AudioRecord jobs join; this call never fabricates an audio ACK.
        WakeWordRuntime.requestPause(stopping = true)
        if (WakeWordRuntime.serviceRunning || !WakeWordRuntime.audioReleased) {
            WakeWordRuntime.updateStatus(WakeWordRuntime.STATUS_PAUSED, reason = reason)
        }
        context.stopService(Intent(context, NimmyForegroundService::class.java))
    }
    fun dispose() { stopPrivateAudio(); WakeWordRuntime.unsubscribe(wakeEventListener); eventSink = null }

    private fun activateReminderOwner(call: MethodCall, result: MethodChannel.Result) {
        val ownerId = call.argument<String>("ownerId")
        if (ownerId.isNullOrBlank()) {
            result.error("INVALID_ARGUMENT", "ownerId is required", null); return
        }
        try {
            result.success(ReminderAlarms.activate(context, ownerId))
        } catch (_: RuntimeException) {
            result.error("REMINDER_OWNER_UNAVAILABLE", "Previous reminder ownership could not be closed safely.", null)
        }
    }

    private fun deactivateReminderOwner(call: MethodCall, result: MethodChannel.Result) {
        val ownerId = call.argument<String>("ownerId")
        val epoch = call.argument<String>("epoch")
        if (ownerId.isNullOrBlank() || epoch.isNullOrBlank()) {
            result.error("INVALID_ARGUMENT", "ownerId and epoch are required", null); return
        }
        try {
            result.success(ReminderAlarms.deactivate(context, ownerId, epoch))
        } catch (_: RuntimeException) {
            result.success(false)
        }
    }

    private fun scheduleAlarm(call: MethodCall, result: MethodChannel.Result, restoreOnly: Boolean) {
        val ownerId = call.argument<String>("ownerId")
        val epoch = call.argument<String>("epoch")
        val reminderId = call.argument<String>("reminderId")
        val title = call.argument<String>("title")?.trim()
        val body = call.argument<String>("body")?.trim()
        val triggerAtMillis = call.argument<Number>("triggerAtMillis")?.toLong()
        if (ownerId.isNullOrBlank() || epoch.isNullOrBlank() || reminderId.isNullOrBlank() ||
            title.isNullOrEmpty() || body.isNullOrEmpty() || triggerAtMillis == null) {
            result.error("INVALID_ARGUMENT", "Owner lease, reminder identity, text and time are required", null)
            return
        }
        try {
            result.success(ReminderAlarms.schedule(context, ownerId, epoch, reminderId, title, body, triggerAtMillis, restoreOnly))
        } catch (_: RuntimeException) {
            result.success(mapOf("scheduled" to false, "reason" to "registry_unavailable"))
        }
    }

    private fun cancelAlarm(call: MethodCall, result: MethodChannel.Result) {
        val ownerId = call.argument<String>("ownerId")
        val epoch = call.argument<String>("epoch")
        val reminderId = call.argument<String>("reminderId")
        if (ownerId.isNullOrBlank() || epoch.isNullOrBlank() || reminderId.isNullOrBlank()) {
            result.error("INVALID_ARGUMENT", "Owner lease and reminder identity are required", null)
            return
        }
        try {
            result.success(ReminderAlarms.cancel(context, ownerId, epoch, reminderId))
        } catch (_: RuntimeException) {
            result.success(false)
        }
    }

    private fun getDeviceInfo(result: MethodChannel.Result) {
        val battery = context.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
        result.success(
            mapOf(
                "manufacturer" to Build.MANUFACTURER,
                "model" to Build.MODEL,
                "osVersion" to Build.VERSION.RELEASE,
                "sdkInt" to Build.VERSION.SDK_INT,
                "batteryLevel" to (battery?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1),
                "backgroundServiceAvailable" to false,
                "wakeWordForegroundServiceSupported" to (Build.VERSION.SDK_INT >= 23)
            )
        )
    }

    private fun launchApp(call: MethodCall, result: MethodChannel.Result) {
        val packageName = call.argument<String>("packageName")
        if (packageName.isNullOrBlank()) {
            result.error("INVALID_ARGUMENT", "packageName is required", null)
            return
        }
        val launchIntent = context.packageManager.getLaunchIntentForPackage(packageName)
        if (launchIntent == null) {
            result.error("APP_NOT_FOUND", "The requested app is not installed.", null)
            return
        }
        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(launchIntent)
        result.success(true)
    }

    private fun checkPermissions(result: MethodChannel.Result) {
        result.success(
            mapOf(
                "recordAudio" to hasPermission(Manifest.permission.RECORD_AUDIO),
                "notifications" to hasNotificationPermission()
            )
        )
    }

    private fun canDrawOverlays(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(context)

    private fun requestOverlayPermission(result: MethodChannel.Result) {
        if (canDrawOverlays()) {
            result.success(true)
            return
        }
        val intent = Intent(
            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
            Uri.parse("package:${context.packageName}")
        ).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(intent)
        result.success(false)
    }

    private fun startFloatingBubbleOverlay(call: MethodCall, result: MethodChannel.Result) {
        if (!canDrawOverlays()) {
            result.error(
                "OVERLAY_PERMISSION_DENIED",
                "Display over other apps permission is required.",
                null
            )
            return
        }
        val intent = Intent(context, NimmyFloatingBubbleService::class.java).apply {
            action = NimmyFloatingBubbleService.ACTION_START
            putExtra(NimmyFloatingBubbleService.EXTRA_THEME, call.argument<String>("theme") ?: "magicBlue")
            putExtra(NimmyFloatingBubbleService.EXTRA_HAT, call.argument<String>("hat") ?: "auto")
            putExtra(NimmyFloatingBubbleService.EXTRA_STYLE, call.argument<String>("style") ?: "purpleModel")
        }
        context.startService(intent)
        result.success(true)
    }

    private fun stopFloatingBubbleOverlay(result: MethodChannel.Result) {
        val intent = Intent(context, NimmyFloatingBubbleService::class.java).apply {
            action = NimmyFloatingBubbleService.ACTION_STOP
        }
        context.startService(intent)
        result.success(true)
    }

    private fun hasPermission(permission: String): Boolean =
        ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED

    private fun hasNotificationPermission(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            hasPermission(Manifest.permission.POST_NOTIFICATIONS)
}
