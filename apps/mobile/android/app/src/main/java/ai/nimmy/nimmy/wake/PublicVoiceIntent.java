package ai.nimmy.nimmy.wake;

import java.util.Locale;
import java.util.regex.Pattern;

/** A public utterance can read a clock or ask a fresh, tool-less model. Never dispatch it. */
public enum PublicVoiceIntent {
    TIME, DATE, BATTERY, PRIVATE, QUESTION, UNKNOWN;

    private static final Pattern PRIVATE_WORD = Pattern.compile(
        "\\b(my|our|me|messages?|calls?|phone|read|open|show|unlock|password|pin|pay|send|dial|"
        + "remember|remind|reminders?|alarms?|schedule|calendar|tasks?|notes?|contacts?|location|"
        + "mera|meri|mere|khol|bula|bhej|whatsapp|sms|email)\\b|"
        + "मेरी|मेरा|मेरे|मुझे|हमारा|मैसेज|व्हाट्स|कॉल|संपर्क|नंबर|खोल|दिखा|लॉक|याद|रिमाइंड|"
        + "पासवर्ड|अलार्म|भेज|फ़ोन|फोन|नोट्स|पेमेंट|पैसे|पढ़|करो|लगाओ|बंद कर|चालू");
    private static final Pattern QUESTION_WORD = Pattern.compile(
        "^(what|why|when|where|which|who|how|explain|tell|define|describe|translate|calculate|give|"
        + "is|are|can|do|does|kya|kaise|kaun|hello|hey|hi|नमस्ते|हेलो|हैलो)\\b|"
        + "क्या|कैसे|कितने|कौन|कहाँ|कहां|कब|बताओ|क्यों|कितना|समझाओ|सुनाओ|कैसी");

    public static PublicVoiceIntent classify(String text) {
        String q = text.trim().toLowerCase(Locale.ROOT);
        if (q.isEmpty()) return UNKNOWN;
        if (PRIVATE_WORD.matcher(q).find()) return PRIVATE;
        if (q.matches(".*(battery|बैटरी|बैट्री|चार्ज).*")) return BATTERY;
        if (q.matches(".*(तारीख|तिथि|दिन है|डेट|today.s date|what is the date|date today|what day|day is it).*")
                || q.equals("date")) return DATE;
        if (q.matches(".*(समय|टाइम|बज[ेा]|बज रह|what.s the time|what is the time|what time|current time|time now|kitne baje).*")
                || q.equals("time")) return TIME;
        return QUESTION_WORD.matcher(q).find() ? QUESTION : UNKNOWN;
    }
}
