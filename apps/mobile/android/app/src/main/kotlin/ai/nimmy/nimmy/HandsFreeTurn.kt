package ai.nimmy.nimmy

import ai.nimmy.nimmy.wake.PublicVoiceIntent
import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.ToneGenerator
import android.os.BatteryManager
import android.os.PowerManager
import android.os.SystemClock
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import kotlinx.coroutines.*
import org.json.JSONObject
import org.vosk.Model
import org.vosk.Recognizer
import java.io.File
import java.security.MessageDigest
import java.text.DateFormat
import java.util.Date
import java.util.Locale

/** Owns one local speech pack. No activity, owner storage, command bridge or conversation history. */
internal class HandsFreeTurn(private val context: Context, language: String) : AutoCloseable {
    private val hindi = language == "hi-IN"
    private val locale = Locale.forLanguageTag(language)
    private val pack = if (hindi) "hi-0.22" else "en-in-0.4"
    private val model = Model(stage().path)
    @Volatile private var inference: LocalTextModel? = null
    @Volatile private var recorder: AudioRecord? = null

    private fun stage(): File {
        val root = File(context.noBackupFilesDir, "speech/$pack")
        context.assets.open("speech/$pack.sha256").bufferedReader().useLines { lines ->
            lines.forEach { line ->
                val (expected, name) = line.split(" ", limit = 2)
                val file = File(root, name)
                require(file.canonicalPath.startsWith(root.canonicalPath + File.separator))
                fun matches(f: File): Boolean {
                    if (!f.isFile) return false
                    val hash = MessageDigest.getInstance("SHA-256")
                    f.inputStream().buffered().use { input ->
                        val data = ByteArray(131072)
                        while (true) {
                            val count = input.read(data)
                            if (count < 0) break
                            hash.update(data, 0, count)
                        }
                    }
                    return hash.digest().joinToString("") { "%02x".format(it) } == expected
                }
                if (!matches(file)) {
                    file.parentFile!!.mkdirs()
                    val temp = File.createTempFile("speech-", ".part", file.parentFile)
                    try {
                        context.assets.open("speech/$pack/$name").use { input ->
                            temp.outputStream().use { output -> input.copyTo(output) }
                        }
                        check(matches(temp) && temp.renameTo(file))
                    } finally { temp.delete() }
                }
            }
        }
        return root
    }

    fun interrupt() {
        runCatching { recorder?.stop() }
        runCatching { inference?.cancel() }
    }

    override fun close() = model.close()

    suspend fun run(allowed: () -> Boolean, status: (String) -> Unit) = coroutineScope {
        val lease = context.getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Nimmy:VoiceTurn")
        lease.acquire(55000)
        try {
            check(allowed())
            status("Listening for a question")
            val question = listen(allowed)
            ensureActive()
            if (!allowed()) return@coroutineScope
            status("Answering on this phone")
            val answer = answer(question, allowed)
            ensureActive()
            if (allowed()) speak(answer)
        } finally {
            if (lease.isHeld) runCatching { lease.release() }
        }
    }

    @SuppressLint("MissingPermission") // Checked by the service before every capture.
    suspend fun listen(
        allowed: () -> Boolean,
        onReady: () -> Unit = {},
        onLevel: ((Double) -> Unit)? = null
    ): String {
        val mono = AudioFormat.CHANNEL_IN_MONO
        val format = AudioFormat.ENCODING_PCM_16BIT
        val minimum = AudioRecord.getMinBufferSize(16000, mono, format)
        check(minimum > 0)
        return Recognizer(model, 16000f).use { decoder ->
            val mic = AudioRecord(MediaRecorder.AudioSource.MIC, 16000, mono, format, maxOf(16384, minimum * 2))
            recorder = mic
            try {
                check(allowed() && mic.state == AudioRecord.STATE_INITIALIZED)
                val tone = runCatching { ToneGenerator(AudioManager.STREAM_MUSIC, 60) }.getOrNull()
                try {
                    tone?.startTone(ToneGenerator.TONE_PROP_BEEP, 105)
                    delay(155)
                } finally { tone?.release() }
                check(allowed())
                mic.startRecording()
                check(mic.recordingState == AudioRecord.RECORDSTATE_RECORDING)
                onReady()
                var lastMeter = 0L
                val samples = ShortArray(1280)
                val deadline = SystemClock.elapsedRealtime() + 9000
                var result = ""
                while (allowed() && SystemClock.elapsedRealtime() < deadline) {
                    currentCoroutineContext().ensureActive()
                    val n = mic.read(samples, 0, samples.size, AudioRecord.READ_NON_BLOCKING)
                    check(n >= 0)
                    if (n == 0) { delay(20); continue }
                    if (onLevel != null && SystemClock.elapsedRealtime() - lastMeter >= 65) {
                        lastMeter = SystemClock.elapsedRealtime()
                        var sum = 0.0
                        for (i in 0 until n) sum += samples[i].toDouble() * samples[i]
                        onLevel(kotlin.math.sqrt(sum / n))
                    }
                    if (decoder.acceptWaveForm(samples, n)) {
                        result = JSONObject(decoder.result).optString("text").trim()
                        if (result.isNotEmpty()) break
                    }
                }
                result.ifEmpty { JSONObject(decoder.finalResult).optString("text").trim() }
            } finally {
                runCatching { mic.stop() }
                mic.release()
                recorder = null
            }
        }
    }

    private suspend fun answer(question: String, allowed: () -> Boolean): String {
        val unlock = if (hindi) "इस काम के लिए निमी खोलकर अनलॉक करें।" else "Please open and unlock Nimmy for that."
        return when (PublicVoiceIntent.classify(question)) {
            PublicVoiceIntent.TIME, PublicVoiceIntent.DATE, PublicVoiceIntent.BATTERY ->
                checkNotNull(phoneFact(context, question, hindi))
            PublicVoiceIntent.PRIVATE -> unlock
            PublicVoiceIntent.UNKNOWN -> if (question.isNotBlank()) unlock
                else if (hindi) "सुनाई नहीं दिया। फिर से हे निमी बोलें।" else "I missed that. Say Hey Nimmy to try again."
            PublicVoiceIntent.QUESTION -> {
                val job = currentCoroutineContext().job
                try {
                    val weights = ChatWeights.verifiedModelFile(context)
                    check(job.isActive && allowed())
                    LocalTextModel(weights.path, context.cacheDir.path).use { model ->
                        inference = model
                        try {
                            val prompt = if (hindi) "हिंदी में छोटा जवाब दें। $question" else question
                            model.reply(prompt, null, null) { job.isActive && allowed() }.take(320)
                        } finally { inference = null }
                    }
                } catch (e: CancellationException) { throw e }
                catch (_: Exception) { unlock }
                catch (_: LinkageError) { unlock }
            }
        }
    }

    private suspend fun speak(text: String) = withContext(Dispatchers.Main.immediate) {
        val ready = CompletableDeferred<Boolean>()
        val done = CompletableDeferred<Unit>()
        val engine = TextToSpeech(context) { ready.complete(it == TextToSpeech.SUCCESS) }
        try {
            check(withTimeoutOrNull(4000) { ready.await() } == true)
            val voice = engine.voices.orEmpty().filter {
                !it.isNetworkConnectionRequired && it.locale.language == locale.language &&
                    TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features.orEmpty()
            }.maxByOrNull { it.quality + if (it.locale.country == "IN") 1000 else 0 }
            check(voice != null && engine.setVoice(voice) == TextToSpeech.SUCCESS)
            engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(id: String?) = Unit
                override fun onDone(id: String?) { done.complete(Unit) }
                @Deprecated("Android compatibility")
                override fun onError(id: String?) { done.completeExceptionally(IllegalStateException()) }
            })
            check(engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "public-turn") == TextToSpeech.SUCCESS)
            withTimeoutOrNull(20000) { done.await() }
        } finally {
            engine.stop()
            engine.shutdown()
        }
    }
}


internal fun phoneFact(context: Context, question: String, hindi: Boolean): String? {
    val locale = Locale.forLanguageTag(if (hindi) "hi-IN" else "en-IN")
    val time = DateFormat.getTimeInstance(DateFormat.SHORT, locale)
    val date = DateFormat.getDateInstance(DateFormat.FULL, locale)
    return when (PublicVoiceIntent.classify(question)) {
        PublicVoiceIntent.TIME -> if (hindi) "अभी ${time.format(Date())} बजे हैं।" else "It's ${time.format(Date())}."
        PublicVoiceIntent.DATE -> date.format(Date())
        PublicVoiceIntent.BATTERY -> {
            val charge = context.getSystemService(BatteryManager::class.java)
                .getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
            if (charge !in 0..100) return if (hindi) "बैटरी की जानकारी नहीं मिली।" else "Battery level unavailable."
            if (hindi) "बैटरी $charge प्रतिशत है।" else "Battery is at $charge percent."
        }
        else -> null
    }
}
