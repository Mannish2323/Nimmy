package ai.nimmy.nimmy

import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.Conversation
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.LogSeverity
import com.google.ai.edge.litertlm.Message
import com.google.ai.edge.litertlm.SamplerConfig
import java.io.Closeable

/** Single worker owns engine lifetime. Only cancel() may run concurrently. */
internal class LocalTextModel(path: String, cacheDir: String) : Closeable {
    private val engine: Engine
    private val lock = Any()
    private var active: Conversation? = null

    init {
        Engine.setNativeMinLogSeverity(LogSeverity.ERROR)
        engine = Engine(EngineConfig(
            modelPath = path, backend = Backend.CPU(threadCount = 3),
            maxNumTokens = 1536, cacheDir = cacheDir
        ))
        try {
            engine.initialize()
        } catch (failure: Throwable) {
            runCatching { engine.close() }
            throw failure
        }
    }

    fun reply(
        question: String,
        previousQuestion: String?,
        previousReply: String?,
        current: () -> Boolean
    ): String {
        require(question.isNotBlank() && question.toByteArray().size <= 768)
        val history = if (!previousQuestion.isNullOrBlank() && !previousReply.isNullOrBlank() &&
            previousQuestion.toByteArray().size + previousReply.toByteArray().size <= 384
        ) listOf(Message.user(previousQuestion), Message.model(previousReply)) else emptyList()
        val config = ConversationConfig(
            systemInstruction = Contents.of(
                "You are Nimmy, a helpful assistant. Answer in one or two sentences. You can only reply in text."
            ),
            initialMessages = history,
            automaticToolCalling = false,
            extraContext = mapOf("enable_thinking" to false),
            samplerConfig = SamplerConfig(topK = 20, topP = 0.8, temperature = 0.7, seed = 42),
            maxOutputToken = 160
        )
        check(current())
        return engine.createConversation(config).use { conversation ->
            synchronized(lock) {
                check(current())
                active = conversation
            }
            try {
                check(current())
                // Read the final text channel only. Never execute, parse or forward model output.
                val text = conversation.sendMessage(question).contents.toString().trim()
                check(current() && text.isNotBlank() && !text.contains("<think", ignoreCase = true))
                text
            } finally {
                synchronized(lock) { active = null }
            }
        }
    }

    fun cancel() = synchronized(lock) { active?.cancelProcess() }
    override fun close() = engine.close()
}
