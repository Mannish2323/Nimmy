package ai.nimmy.nimmy

import ai.nimmy.nimmy.wake.PersonalWakeProfile

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.SystemClock
import androidx.core.content.ContextCompat
import ai.nimmy.nimmy.wake.WakeModelManifest
import ai.nimmy.nimmy.wake.WakeOnnxPipeline
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/** One recorder, three cached sessions, no network/storage/tool authority. */
internal class NimmyWakeWordEngine(
    private val context: Context,
    private val scope: CoroutineScope,
) {
    sealed interface Event {
        val generation: Long
        data class Ready(override val generation: Long) : Event
        data class Detection(val phrase: String, val score: Float, override val generation: Long) : Event
        data class Failure(val code: String, override val generation: Long) : Event
    }

    private val personal = if (context.assets.list("wakeword")?.contains("personal.bin") == true) {
        context.assets.open("wakeword/personal.bin").use { PersonalWakeProfile(it.readBytes()) }
    } else null
    private val pipeline = createPipeline(context)
    val manifest: WakeModelManifest get() = pipeline.manifest
    private val eventChannel = Channel<Event>(Channel.BUFFERED)
    val events = eventChannel.receiveAsFlow()
    private var recordingJob: Job? = null
    @Volatile private var activeRecorder: AudioRecord? = null
    private var lastDetection = Long.MIN_VALUE
    private var released = false
    @Volatile var audioReleased = true
        private set

    init { WakeWordAssets.validated(manifest) }

    /** Caller owns the generation fence and joins stop() before reuse/release(). */
    fun start(generation: Long, mayCapture: () -> Boolean) {
        check(!released) { "Wake engine was released" }
        check(recordingJob?.isActive != true) { "Previous wake recorder is still active" }
        check(ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED)
        pipeline.reset()
        recordingJob = scope.launch {
            var recorder: AudioRecord? = null
            var failure: String? = null
            try {
                if (!mayCapture()) return@launch
                val minimum = AudioRecord.getMinBufferSize(WakeModelManifest.SAMPLE_RATE,
                    AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
                check(minimum > 0) { "Unsupported microphone format" }
                recorder = AudioRecord(MediaRecorder.AudioSource.MIC, WakeModelManifest.SAMPLE_RATE,
                    AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
                    maxOf(minimum, WakeModelManifest.FRAME_SAMPLES * 4))
                audioReleased = false
                activeRecorder = recorder
                check(recorder.state == AudioRecord.STATE_INITIALIZED) { "Microphone initialization failed" }
                if (!currentCoroutineContext().isActive || !mayCapture()) return@launch
                recorder.startRecording()
                check(recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING) { "Microphone did not start" }
                val pcm = ShortArray(WakeModelManifest.FRAME_SAMPLES)
                var filled = 0
                var announcedReady = false
                while (currentCoroutineContext().isActive && mayCapture()) {
                    // Blocking reads are at most one 80-ms frame; finally owns release.
                    val count = recorder.read(pcm, filled, pcm.size - filled, AudioRecord.READ_BLOCKING)
                    check(count > 0) { "Microphone read failed" }
                    filled += count
                    if (filled != pcm.size) continue
                    filled = 0
                    if (!currentCoroutineContext().isActive || !mayCapture()) break
                    val score = pipeline.process(pcm)
                    if (!currentCoroutineContext().isActive || !mayCapture()) break
                    if (pipeline.isReady && !announcedReady) {
                        announcedReady = true
                        eventChannel.send(Event.Ready(generation))
                    }
                    val now = SystemClock.elapsedRealtime()
                    val match = personal?.let { pipeline.profileSimilarity(it) } ?: 0f
                    if (pipeline.isReady && (score > manifest.threshold || match >= PersonalWakeProfile.MIN_SIMILARITY) &&
                        (lastDetection == Long.MIN_VALUE || now - lastDetection >= manifest.cooldownMs)) {
                        lastDetection = now
                        eventChannel.send(Event.Detection(manifest.phraseLabel, maxOf(score, match), generation))
                        // Yield the microphone before the service delivers a command event.
                        break
                    }
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: SecurityException) {
                failure = "MIC_PERMISSION_DENIED"
            } catch (_: Throwable) {
                failure = "WAKE_INFERENCE_FAILED"
            } finally {
                // An event never certifies release: the service joins this whole job.
                recorder?.let {
                    runCatching { if (it.recordingState == AudioRecord.RECORDSTATE_RECORDING) it.stop() }
                    try { it.release(); audioReleased = true }
                    catch (_: Throwable) { failure = "WAKE_AUDIO_RELEASE_FAILED" }
                    if (activeRecorder === it) activeRecorder = null
                }
                if (failure != null) eventChannel.trySend(Event.Failure(failure, generation))
            }
        }
    }

    fun stop() {
        recordingJob?.cancel()
        // Unblock an AudioRecord read as well as cancelling its coroutine.
        // Only the recorder job's finally path may release/acknowledge audio.
        runCatching { activeRecorder?.stop() }
    }

    fun release() {
        if (released) return
        check(recordingJob?.isActive != true) { "Join microphone cleanup before releasing models" }
        check(audioReleased) { "Microphone release was not confirmed" }
        released = true
        pipeline.close()
        eventChannel.close()
    }

    companion object {
        private fun createPipeline(context: Context): WakeOnnxPipeline {
            // Set before OrtEnvironment initialization, then the pipeline also
            // calls setTelemetry(false) before creating any session.
            android.system.Os.setenv("ORT_DISABLE_TELEMETRY", "1", true)
            val source = WakeModelManifest.Source { path -> context.assets.open(path).use { it.readBytes() } }
            WakeModelManifest(source.read(WakeModelManifest.MANIFEST)).requireActivationApproved()
            return WakeOnnxPipeline(source)
        }
    }
}
