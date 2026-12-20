package ai.nimmy.nimmy

import android.content.Context
import ai.nimmy.nimmy.wake.WakeCaptureGate
import ai.nimmy.nimmy.wake.WakeModelManifest
import java.util.concurrent.CopyOnWriteArraySet

/**
 * Process-local status/event boundary between the microphone foreground
 * service and Flutter. Events contain state and scores only; raw audio is
 * never retained or forwarded across the bridge.
 */
object WakeWordRuntime {
    private val gate = WakeCaptureGate()
    val audioReleased: Boolean get() = gate.isAudioReleased
    @Volatile var startPending = false
        private set
    private var serviceOwner: Any? = null
    private var detectionSequence = 0L

    val handsFree: Boolean get() = gate.isHandsFree
    @Volatile var speechLocale = "hi-IN"
        private set
    val captureAllowed: Boolean get() = gate.isAllowed
    val captureRequested: Boolean get() = gate.isRequested
    val generation: Long get() = gate.generation()

    @Synchronized
    fun setForeground(value: Boolean) { gate.setForeground(value) }

    @Synchronized
    fun setOwnerUnlocked(value: Boolean) { gate.setOwnerUnlocked(value) }

    @Synchronized
    fun requestStart(continued: Boolean, locale: String?): Long {
        val generation = gate.start(continued)
        speechLocale = if (locale == "en-IN") "en-IN" else "hi-IN"
        startPending = true
        updateStatus(STATUS_STARTING)
        return generation
    }

    @Synchronized
    fun requestPause(stopping: Boolean = false): Long {
        if (stopping) startPending = false
        return if (stopping) gate.revoke() else gate.pause()
    }

    @Synchronized
    fun continueIdleRun(): Long? {
        if (!serviceRunning || !handsFree || !audioReleased ||
            status !in setOf(STATUS_PAUSED, STATUS_WAKE_DETECTED)) return null
        val ticket = gate.continueHandsFree()
        updateStatus(STATUS_STARTING)
        return ticket
    }

    @Synchronized
    fun requestResume(): Long {
        return gate.requestCapture()
    }

    @Synchronized
    fun isCurrent(generation: Long): Boolean = gate.isCurrent(generation)

    @Synchronized
    fun mayCapture(generation: Long): Boolean =
        gate.mayCapture(generation)

    // Check and start are one short critical section. A pause cannot revoke a
    // generation between its check and engine.start(); it then joins that work.
    @Synchronized
    fun runCurrent(generation: Long, action: () -> Unit): Boolean {
        return gate.runCurrent(generation) { action() }
    }

    @Synchronized
    fun foregroundStarted(owner: Any) {
        serviceOwner = owner
        serviceRunning = true
        startPending = false
    }

    @Synchronized
    fun foregroundStopped(owner: Any, reason: String) {
        if (serviceOwner !== owner) return
        if (!startPending && handsFree) gate.revoke()
        serviceOwner = null
        updateStatus(if (startPending) STATUS_STARTING else STATUS_STOPPED, running = false, reason = reason)
    }

    @Synchronized
    fun foregroundDestroying(owner: Any) {
        if (serviceOwner !== owner) return
        // A stopped event would let Dart assume there is no wake microphone.
        // Publish stopped only after this instance's recording children joined.
        updateStatus(STATUS_PAUSED, running = false, reason = "service_destroying")
    }

    @Synchronized
    fun startDispatchFailed(generation: Long) {
        if (gate.isCurrent(generation)) { startPending = false; gate.revoke() }
    }

    @Synchronized
    fun holdAudio(owner: Any, generation: Long): Boolean = gate.holdAudio(owner, generation)

    @Synchronized
    fun holdPrivateCommand(owner: Any, ticket: Long) =
        gate.holdPrivateCommand(owner, ticket)

    @Synchronized
    fun activeService() = serviceOwner as? NimmyForegroundService

    @Synchronized
    fun releaseAudio(owner: Any) {
        gate.releaseAudio(owner)
    }

    @Volatile
    var status: String = STATUS_STOPPED
        private set

    @Volatile
    var serviceRunning: Boolean = false
        private set

    private val listeners = CopyOnWriteArraySet<(Map<String, Any?>) -> Unit>()

    @Volatile
    private var latestEvent: Map<String, Any?> = statusEvent(STATUS_STOPPED)

    fun subscribe(listener: (Map<String, Any?>) -> Unit) {
        listeners.add(listener)
        listener(latestEvent)
    }

    fun unsubscribe(listener: (Map<String, Any?>) -> Unit) {
        listeners.remove(listener)
    }

    fun updateStatus(
        value: String,
        running: Boolean = serviceRunning,
        reason: String? = null
    ) {
        status = value
        serviceRunning = running
        publish(statusEvent(value, reason))
    }

    @Synchronized
    fun publishDetection(phrase: String, score: Float) {
        status = STATUS_WAKE_DETECTED
        publish(
            mapOf(
                "type" to "wake_detected",
                "status" to STATUS_WAKE_DETECTED,
                "phrase" to phrase,
                "score" to score.toDouble(),
                "eventId" to "${gate.generation()}:${++detectionSequence}",
                "generation" to gate.generation(),
                "audioReleased" to audioReleased,
                "timestamp" to System.currentTimeMillis(),
                "local" to true
            )
        )
    }

    fun publishError(code: String, message: String, recovery: String) {
        status = STATUS_ERROR
        publish(
            mapOf(
                "type" to "error",
                "status" to STATUS_ERROR,
                "errorCode" to code,
                "generation" to gate.generation(),
                "message" to message,
                "recovery" to recovery,
                "timestamp" to System.currentTimeMillis(),
                "local" to true
            )
        )
    }

    private fun publish(event: Map<String, Any?>) {
        // New listeners receive status, never an old command activation.
        latestEvent = if (event["type"] == "wake_detected") statusEvent(STATUS_WAKE_DETECTED) else event
        listeners.forEach { listener -> listener(event) }
    }

    private fun statusEvent(value: String, reason: String? = null): Map<String, Any?> =
        mapOf(
            "type" to "status",
            "status" to value,
            "reason" to reason,
            "generation" to gate.generation(),
            "audioReleased" to audioReleased,
            "timestamp" to System.currentTimeMillis(),
            "local" to true
        )

    const val STATUS_STOPPED = "stopped"
    const val STATUS_STARTING = "starting"
    const val STATUS_ACTIVE = "active"
    const val STATUS_PAUSED = "paused"
    const val STATUS_WAKE_DETECTED = "wake_detected"
    const val STATUS_ERROR = "error"
}

/** Required on-device feature models plus the app-specific Nimmy classifier. */
object WakeWordAssets {
    const val MEL_MODEL = "melspectrogram.onnx"
    const val EMBEDDING_MODEL = "embedding_model.onnx"
    const val NIMMY_MODEL = "wakeword/nimmy.onnx"
    const val MANIFEST = "wakeword/nimmy.metadata.json"
    const val GOLDEN = "wakeword/nimmy.golden.json"

    val required = listOf(MEL_MODEL, EMBEDDING_MODEL, NIMMY_MODEL, MANIFEST, GOLDEN)
    @Volatile var validatedManifest: WakeModelManifest? = null
        private set
    @Volatile var validationError: String? = null
        private set

    fun validated(manifest: WakeModelManifest) {
        validatedManifest = manifest
        validationError = null
    }

    fun invalid() {
        validatedManifest = null
        validationError = "WAKE_MODEL_INVALID"
    }

    fun missing(context: Context): List<String> = required.filterNot { path ->
        try {
            context.assets.open(path).use { input -> input.read() != -1 }
        } catch (_: Exception) {
            false
        }
    }
}
