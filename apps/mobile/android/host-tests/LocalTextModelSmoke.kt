package ai.nimmy.nimmy

import java.io.File

/** Run against the real packaged model with the matching LiteRT-LM JVM runtime. */
fun main(args: Array<String>) {
    val model = File(args.single()).canonicalFile
    LocalTextModel(model.path, model.parent).use { chat ->
        check(runCatching { chat.reply("Already cancelled", null, null) { false } }.isFailure)
        check(runCatching { chat.reply("a".repeat(769), null, null) { true } }.isFailure)
        val question = "What planet is known as the red planet?"
        val answer = chat.reply(question, null, null) { true }
        println(answer)
        check("Mars" in answer)
        val followUp = chat.reply("What color is it?", question, answer) { true }
        println(followUp)
        check("red" in followUp.lowercase())
        val sum = chat.reply("What is 6 plus 3?", null, null) { true }
        println(sum)
        check("9" in sum || "nine" in sum.lowercase())
        println("PASS local model inference, one-turn context, cancellation and limits")
    }
}
