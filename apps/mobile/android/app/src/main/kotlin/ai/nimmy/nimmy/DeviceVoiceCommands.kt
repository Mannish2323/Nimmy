package ai.nimmy.nimmy

/** Closed command grammar. No LLM output, shell, accessibility automation or arbitrary intents. */
internal object DeviceVoiceCommands {
    enum class Kind { DIAL, SMS_DRAFT, WEB_SEARCH, APP_LAUNCH }
    sealed interface Plan {
        data class Open(val kind: Kind, val target: String, val body: String = "") : Plan
        data class Explain(val message: String, val status: String = "needs_input") : Plan
    }
    data class Outcome(val status: String, val message: String) {
        fun asMap(): Map<String, String> = mapOf("status" to status, "message" to message)
    }
    private val wake = Regex("^(?:hey\\s+)?nimmy(?:[,:]\\s*|\\s+|$)", RegexOption.IGNORE_CASE)
    private val dial = Regex("^(?:dial|phone call|call karo|call)(?:\\s+(.*))?$", RegexOption.IGNORE_CASE)
    private val dialHindi = Regex("^(\\+?[0-9][0-9 -]{1,29})\\s+ko\\s+call\\s+karo$", RegexOption.IGNORE_CASE)
    private val sms = Regex("^(?:draft sms to|draft message to|send sms to|send message to|message to|text to|sms to)(?:\\s+(.*))?$", RegexOption.IGNORE_CASE)
    private val search = Regex("^(?:search web for|search the web for|google search|browse|internet par search karo)(?:\\s+(.*))?$", RegexOption.IGNORE_CASE)
    private val launch = Regex("^(?:play game|launch game|open game|open package)(?:\\s+(.*))?$", RegexOption.IGNORE_CASE)
    private val phonePattern = Regex("\\+?[0-9][0-9 -]{1,29}")
    private val packagePattern = Regex("[A-Za-z][A-Za-z0-9_]*(?:\\.[A-Za-z][A-Za-z0-9_]*)+")
    private fun number(raw: String): String? {
        if (!phonePattern.matches(raw.trim())) return null
        val normalized = raw.filter { it != ' ' && it != '-' }
        return normalized.takeIf { it.removePrefix("+").length in 3..15 }
    }
    fun parse(raw: String): Plan? {
        // Keep payload case and punctuation, including the exact SMS text.
        val text = raw.trim().replaceFirst(wake, "").trim()
        if (text.isEmpty()) return null
        if (text.length > 1000) return Plan.Explain("Keep phone commands under 1000 characters.")
        val command = text.lowercase(java.util.Locale.ROOT)
        if (command in setOf("end call", "hang up", "disconnect call", "call kaat do", "call band karo")) {
            return Plan.Explain("Call ending needs a supported calling integration. Nimmy cannot disconnect this call.", "unsupported")
        }
        if (command in setOf("screenshot", "take screenshot", "take a screenshot", "screenshot lo", "screen capture", "capture screen")) {
            return Plan.Explain("System screenshot capture is not connected. Use Android's screenshot controls when safe.", "unsupported")
        }
        if (command in setOf("screen record", "record screen", "start screen recording", "stop screen recording", "screen recording", "screen recorder", "screen record karo")) {
            return Plan.Explain("Screen recording is not connected. Android screen-capture consent is required.", "unsupported")
        }
        if (command in setOf("analyze screen", "analyse screen", "screen analysis", "screen analyze karo")) {
            return Plan.Explain("Screen analysis is not connected. No screen content was captured or uploaded.", "unsupported")
        }
        val match = dialHindi.matchEntire(text) ?: dial.matchEntire(text)
        if (match != null) {
            val target = number(match.groupValues[1])
                ?: return Plan.Explain("Say the exact phone number to dial. Contact-name calling is not connected.")
            return Plan.Open(Kind.DIAL, target)
        }
        sms.matchEntire(text)?.let {
            val payload = it.groupValues[1]
            val separator = Regex(":|\\s+(?:saying|likho)\\s+", RegexOption.IGNORE_CASE).find(payload)
            if (separator == null || separator.range.first < 1) {
                return Plan.Explain("Say: draft SMS to the phone number, saying, then the message.")
            }
            val recipient = number(payload.substring(0, separator.range.first))
                ?: return Plan.Explain("Use one exact phone number for the SMS draft.")
            val body = payload.substring(separator.range.last + 1).trim()
            if (body.isEmpty() || body.length > 500 || body.any(Char::isISOControl)) {
                return Plan.Explain("Use a single message of 1 to 500 characters.")
            }
            return Plan.Open(Kind.SMS_DRAFT, recipient, body)
        }
        search.matchEntire(text)?.let {
            val query = it.groupValues[1].trim()
            if (query.isEmpty() || query.length > 300 || query.any(Char::isISOControl)) {
                return Plan.Explain("Say a short search query of 1 to 300 characters.")
            }
            return Plan.Open(Kind.WEB_SEARCH, query)
        }
        launch.matchEntire(text)?.let {
            val pkg = it.groupValues[1].trim()
            if (pkg.length > 200 || !packagePattern.matches(pkg)) {
                return Plan.Explain("Use the exact installed app package name, or use Nimmy's existing open-app command.")
            }
            return Plan.Open(Kind.APP_LAUNCH, pkg)
        }
        return null
    }

    /** Only opening a system UI is authorized, not calling, sending or game automation. */
    fun dispatch(raw: String, ownerUnlocked: Boolean, open: (Plan.Open) -> Unit): Outcome? {
        val plan = parse(raw) ?: return null
        if (!ownerUnlocked) return Outcome("blocked", "Unlock Nimmy before opening phone controls.")
        if (plan is Plan.Explain) return Outcome(plan.status, plan.message)
        plan as Plan.Open
        try { open(plan) } catch (_: Exception) {
            return Outcome("unavailable", "Android could not open that control. Check the app and try again when safe.")
        }
        return Outcome("opened", when (plan.kind) {
            Kind.DIAL -> "Dialer opened. No call has been placed by Nimmy."
            Kind.SMS_DRAFT -> "SMS draft opened. No message has been sent by Nimmy."
            Kind.WEB_SEARCH -> "Browser search opened. Nimmy has not read the search results."
            Kind.APP_LAUNCH -> "App launch requested. Gameplay and in-app actions are not controlled."
        })
    }
}
