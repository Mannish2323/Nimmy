package ai.nimmy.nimmy

private var passed = 0
private fun verify(name: String, test: () -> Boolean) {
    check(test()) { "FAILED: $name" }
    passed++
    println("PASS: $name")
}
fun main() {
    val c = DeviceVoiceCommands
    fun open(s: String) = c.parse(s) as? DeviceVoiceCommands.Plan.Open
    fun explain(s: String) = c.parse(s) as? DeviceVoiceCommands.Plan.Explain
    val valid = listOf(
        "Hey Nimmy, dial +91 98765-43210" to "+919876543210",
        "call 112" to "112",
        "Nimmy 9876543210 ko call karo" to "9876543210",
        "call karo 9876543210" to "9876543210",
        "phone call 123456789" to "123456789"
    )
    valid.forEachIndexed { i, (text, expected) -> verify("dial $i") { open(text)?.target == expected && open(text)?.kind == DeviceVoiceCommands.Kind.DIAL } }
    listOf("call Mom", "call", "call *123#", "dial +91+12", "call 123;456", "call 12", "call 1234567890123456", "call 123,456", "call 123/456", "call 123 then send sms", "call 123?", "call + 123").forEachIndexed { i, text -> verify("invalid phone $i") { explain(text)?.status == "needs_input" } }
    verify("draft preserves exact text") { open("Hey Nimmy, draft SMS to +91 9876543210: I'll be there: 6 PM!")?.body == "I'll be there: 6 PM!" }
    verify("message never sends") { open("send message to 123456: Namaste")?.kind == DeviceVoiceCommands.Kind.SMS_DRAFT }
    verify("spoken saying separator") { open("send message to 123456 saying I am late: 6 PM")?.body == "I am late: 6 PM" }
    verify("Hinglish likho separator") { open("sms to 123 likho Ghar aa raha hoon")?.body == "Ghar aa raha hoon" }
    verify("Unicode message") { open("sms to 123: नमस्ते")?.body == "नमस्ते" }
    listOf("draft sms to Mom: Hello", "draft sms to 123: ", "draft sms to 123,456: Hello", "draft sms to 123 Hello", "draft sms to 123: " + "x".repeat(501), "draft sms to 123: a\tb").forEachIndexed { i, s -> verify("invalid draft $i") { explain(s)?.status == "needs_input" } }
    verify("web query exact") { open("search web for A&B? #test")?.target == "A&B? #test" }
    verify("Hinglish browser") { open("Nimmy internet par search karo weather")?.kind == DeviceVoiceCommands.Kind.WEB_SEARCH }
    verify("empty query") { explain("browse")?.status == "needs_input" }
    verify("oversize query") { explain("browse " + "x".repeat(301))?.status == "needs_input" }
    verify("launch package") { open("open package com.example.Game")?.target == "com.example.Game" }
    verify("launch game") { open("play game com.example.game")?.kind == DeviceVoiceCommands.Kind.APP_LAUNCH }
    listOf("play game chess", "open package com.example/.Hidden", "open package com.example;evil", "open package https://example.com", "open game com..test").forEachIndexed { i, s -> verify("reject package $i") { explain(s)?.status == "needs_input" } }
    listOf("take screenshot", "screen recorder", "screen analysis", "hang up", "call band karo", "screen record karo", "stop screen recording").forEachIndexed { i, s -> verify("unsupported $i") { explain(s)?.status == "unsupported" } }
    listOf("remember this: call 123", "create task message to 123: Hi", "open Chrome", "open app WhatsApp", "what is screen analysis", "text formatting advice", "Hey Nimmy", "dummy call 123", "tell me about games", "create task 123456 ko call karo").forEachIndexed { i, s -> verify("preserve existing parser $i") { c.parse(s) == null } }
    var count = 0
    verify("locked blocks launch") { c.dispatch("call 123", false) { count++ }?.status == "blocked" && count == 0 }
    verify("unsupported never opens") { c.dispatch("screenshot", true) { count++ }?.status == "unsupported" && count == 0 }
    verify("invalid never opens") { c.dispatch("call Mom", true) { count++ }?.status == "needs_input" && count == 0 }
    verify("valid opens once, no call claim") { val r = c.dispatch("dial 123", true) { count++ }; r?.status == "opened" && r.message.contains("No call has been placed") && count == 1 }
    verify("SMS draft truthful") { c.dispatch("sms to 123: Hi", true) { count++ }?.message?.contains("No message has been sent") == true && count == 2 }
    verify("native error sanitized") { val r = c.dispatch("browse a", true) { throw IllegalStateException("secret") }; r?.status == "unavailable" && !r.message.contains("secret") }
    verify("no match no effect") { c.dispatch("create task test", true) { count++ } == null && count == 2 }
    println("$passed checks passed")
}
