package ai.nimmy.nimmy

import android.app.Activity
import android.content.Intent
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.net.Uri
import android.provider.AlarmClock
import android.provider.CalendarContract
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID

/** Audio capture is foreground-only. The activity finalizes it when paused. */
class PersonalTools(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private var recorder: MediaRecorder? = null
    private var output: File? = null
    private var player: MediaPlayer? = null
    private var playbackResult: MethodChannel.Result? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "sms" -> {
                    val intent = Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:"))
                    intent.putExtra("sms_body", call.argument<String>("text").orEmpty())
                    activity.startActivity(intent)
                    result.success(null)
                }
                "launch" -> {
                    val intent = when (call.argument<String>("app")) {
                        "Calendar" -> Intent(Intent.ACTION_VIEW, CalendarContract.CONTENT_URI.buildUpon()
                            .appendPath("time").appendPath(System.currentTimeMillis().toString()).build())
                        "Clock" -> Intent(AlarmClock.ACTION_SHOW_ALARMS)
                        "Settings" -> Intent(Settings.ACTION_SETTINGS)
                        else -> error("Unsupported app")
                    }
                    activity.startActivity(intent)
                    result.success(null)
                }
                "closeAudio" -> result.success(stopAudio())
                "list", "record", "play", "delete" -> {
                    val owner = requireNotNull(call.argument<String>("owner"))
                    val folder = File(activity.filesDir, "voice-notes/" +
                        UUID.nameUUIDFromBytes(owner.toByteArray()).toString())
                    check(folder.isDirectory || folder.mkdirs())
                    when (call.method) {
                        "list" -> result.success(folder.listFiles().orEmpty()
                            .filter { it.extension == "m4a" && it != output }.map { it.name }.sortedDescending())
                        "record" -> {
                            stopAudio()
                            val file = File(folder, "${System.currentTimeMillis()}.m4a")
                            @Suppress("DEPRECATION")
                            val mic = MediaRecorder()
                            try {
                                mic.setAudioSource(MediaRecorder.AudioSource.MIC)
                                mic.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                                mic.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                                mic.setOutputFile(file.absolutePath)
                                mic.prepare()
                                mic.start()
                            } catch (e: Exception) { mic.release(); file.delete(); throw e }
                            recorder = mic
                            output = file
                            result.success(null)
                        }
                        else -> {
                            val name = requireNotNull(call.argument<String>("name"))
                            require(Regex("[0-9]+\\.m4a").matches(name))
                            stopAudio()
                            if (call.method == "delete") {
                                check(File(folder, name).delete()) { "Could not delete recording" }
                                result.success(null)
                                return
                            }
                            val audio = MediaPlayer()
                            player = audio
                            playbackResult = result
                            try {
                                audio.setDataSource(File(folder, name).absolutePath)
                                audio.setOnCompletionListener { stopAudio() }
                                audio.prepare()
                                audio.start()
                            } catch (e: Exception) {
                                playbackResult = null
                                stopAudio()
                                throw e
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) { result.error("TOOL_FAILED", e.localizedMessage ?: "Unable to open tool", null) }
    }

    fun stopAudio(): Boolean {
        player?.release()
        player = null
        val completedPlayback = playbackResult
        playbackResult = null
        completedPlayback?.success(null)
        var saved = true
        recorder?.let {
            try { it.stop() } catch (_: RuntimeException) { output?.delete(); saved = false }
            finally { it.release() }
        }
        recorder = null
        output = null
        return saved
    }
}
