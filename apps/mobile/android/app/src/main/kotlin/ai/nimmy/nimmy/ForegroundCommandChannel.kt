package ai.nimmy.nimmy

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.Job

/** Separate from the public status stream. Nothing is cached for future listeners. */
internal class ForegroundCommandChannel(messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "ai.nimmy.nimmy/offline_command")
    private var active: Job? = null
    private var token = 0L
    private var startup: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "listen" -> {
                    val id = call.argument<Int>("id")
                    if (id == null || active?.isCompleted == false || !OwnerAccessRuntime.unlocked) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    val ticket = WakeWordRuntime.generation
                    val run = ++token
                    fun valid() = run == token && OwnerAccessRuntime.unlocked &&
                        WakeWordRuntime.captureAllowed && WakeWordRuntime.isCurrent(ticket)
                    startup = result
                    active = WakeWordRuntime.activeService()?.command(ticket,
                        ready = { main.post {
                            if (run == token) {
                                startup?.success(valid())
                                startup = null
                            }
                        } },
                        level = { rms -> main.post {
                            if (valid()) channel.invokeMethod("level", mapOf("id" to id, "rms" to rms))
                        } },
                        completed = { text -> main.post {
                            if (run == token) {
                                if (startup != null) startup?.success(false)
                                else channel.invokeMethod("final", mapOf("id" to id, "text" to if (valid()) text else null))
                                startup = null
                                active = null
                            }
                        } })
                    if (active == null) {
                        startup = null
                        result.success(false)
                    }
                }
                "cancel" -> {
                    val job = active
                    cancel()
                    if (job == null) result.success(true)
                    else job.invokeOnCompletion { main.post { result.success(true) } }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun cancel() {
        ++token
        startup?.success(false)
        startup = null
        active?.cancel()
    }

    fun dispose() {
        cancel()
        channel.setMethodCallHandler(null)
    }
}
