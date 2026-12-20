package ai.nimmy.nimmy

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong

/** Only a foreground owner can start an inference or receive its answer. */
internal class LocalChatChannel(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "ai.nimmy.nimmy/local_chat")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val generation = AtomicLong()
    @Volatile private var model: LocalTextModel? = null
    @Volatile private var disposed = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "cancel" -> {
                    cancel()
                    result.success(null)
                }
                "answer" -> {
                    val question = call.argument<String>("question")?.trim().orEmpty()
                    val previous = call.argument<String>("previousQuestion")
                    val reply = call.argument<String>("previousReply")
                    if (!OwnerAccessRuntime.unlocked || disposed) {
                        result.error("locked", "Unlock Nimmy to chat.", null)
                    } else if (question.isBlank() || question.toByteArray().size > 768) {
                        result.error("size", "Please use a shorter question.", null)
                    } else {
                        val ticket = generation.incrementAndGet()
                        worker.execute { answer(ticket, question, previous, reply, result) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun current(ticket: Long) =
        !disposed && generation.get() == ticket && OwnerAccessRuntime.unlocked

    private fun answer(
        ticket: Long,
        question: String,
        previous: String?,
        reply: String?,
        result: MethodChannel.Result
    ) {
        val text = try {
            check(current(ticket))
            val chat = model ?: run {
                val file = ChatWeights.verifiedModelFile(context)
                check(current(ticket))
                LocalTextModel(file.path, context.cacheDir.path).also { model = it }
            }
            chat.reply(question, previous, reply) { current(ticket) }
        } catch (_: Exception) {
            null
        } catch (_: LinkageError) {
            null
        } catch (_: OutOfMemoryError) {
            releaseModel()
            null
        }
        main.post {
            when {
                !current(ticket) -> result.error("cancelled", "Interaction stopped.", null)
                text == null -> result.error("unavailable", "On-device chat could not answer.", null)
                else -> result.success(text)
            }
        }
    }

    private fun cancel() {
        generation.incrementAndGet()
        runCatching { model?.cancel() }
    }

    private fun releaseModel() {
        val old = model
        model = null
        runCatching { old?.close() }
    }

    fun lock() {
        if (disposed) return
        cancel()
        worker.execute { releaseModel() }
    }

    fun dispose() {
        if (disposed) return
        channel.setMethodCallHandler(null)
        lock()
        disposed = true
        worker.shutdown()
    }
}

internal object ChatWeights {
    // LiteRT-LM needs a path. Stage it atomically in app-private, non-backed-up
    // storage and check both cached and freshly extracted bytes before loading.
    @Synchronized
    fun verifiedModelFile(context: Context): File {
        val expected = context.assets.open("nimmy.sha256").bufferedReader().use { it.readText() }
        fun matches(file: File): Boolean {
            if (!file.isFile) return false
            val sha = MessageDigest.getInstance("SHA-256")
            file.inputStream().buffered().use { input ->
                val buffer = ByteArray(131072)
                while (true) {
                    val n = input.read(buffer)
                    if (n < 0) break
                    sha.update(buffer, 0, n)
                }
            }
            return sha.digest().joinToString("") { "%02x".format(it) } == expected
        }
        val folder = context.noBackupFilesDir
        val target = File(folder, "nimmy.litertlm")
        if (matches(target)) return target
        val temp = File.createTempFile("chat-", ".part", folder)
        try {
            context.assets.open(target.name).use { input ->
                temp.outputStream().use { output -> input.copyTo(output, 131072) }
            }
            check(matches(temp) && temp.renameTo(target))
            return target
        } finally {
            temp.delete()
        }
    }
}
