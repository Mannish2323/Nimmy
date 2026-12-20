package ai.nimmy.nimmy

import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.net.Uri

/** Android owns final dial/send UI; no CALL_PHONE, SEND_SMS or capture permission. */
internal class DeviceVoiceIntentLauncher(private val context: Context) {
    fun handle(raw: String, factOnly: Boolean = false): Map<String, String>? {
        val keyguard = context.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        val unlocked = OwnerAccessRuntime.unlocked && keyguard?.isDeviceLocked == false
        if (unlocked && factOnly) {
            phoneFact(context, raw, raw.any { it in '\u0900'..'\u097f' })?.let {
                return mapOf("status" to "answered", "message" to it)
            }
        }
        if (factOnly) return null
        return DeviceVoiceCommands.dispatch(raw, unlocked) { plan ->
            // Recheck at dispatch. MainActivity locks the owner boundary on pause.
            check(OwnerAccessRuntime.unlocked && keyguard?.isDeviceLocked == false)
            val intent = when (plan.kind) {
                DeviceVoiceCommands.Kind.DIAL -> Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", plan.target, null))
                DeviceVoiceCommands.Kind.SMS_DRAFT -> Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto", plan.target, null))
                    .putExtra("sms_body", plan.body)
                DeviceVoiceCommands.Kind.WEB_SEARCH -> Intent(Intent.ACTION_VIEW, Uri.Builder()
                    .scheme("https").authority("www.google.com").path("/search")
                    .appendQueryParameter("q", plan.target).build()).addCategory(Intent.CATEGORY_BROWSABLE)
                DeviceVoiceCommands.Kind.APP_LAUNCH -> Intent(Intent.ACTION_MAIN)
                    .addCategory(Intent.CATEGORY_LAUNCHER).setPackage(plan.target)
            }
            context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }?.asMap()
    }
}
