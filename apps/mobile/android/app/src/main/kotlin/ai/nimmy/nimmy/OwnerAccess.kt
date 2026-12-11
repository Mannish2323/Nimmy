package ai.nimmy.nimmy

import android.app.Activity
import android.app.KeyguardManager
import android.content.Intent
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

object OwnerAccessRuntime {
    @Volatile var unlocked = false
        set(value) { field = value; WakeWordRuntime.setOwnerUnlocked(value) }
}

class OwnerAccess(private val activity: Activity, private val onLocked: () -> Unit = {}) : MethodChannel.MethodCallHandler {
    private data class Attempt(val generation: Long, val reply: MethodChannel.Result, var requestCode: Int? = null)
    private var generation = 0L
    private var pending: Attempt? = null
    private var signal: CancellationSignal? = null
    private var nextRequestCode = REQUEST_CODE
    private val issuedRequestCodes = mutableSetOf<Int>()
    private var foreground = false
    val authenticating: Boolean get() = pending != null

    // This is device-session admission, not biometric identity verification.
    fun setForeground(value: Boolean) { foreground = value }

    private fun openDeviceSession(result: MethodChannel.Result) {
        val keyguard = activity.getSystemService(KeyguardManager::class.java)
        val admitted = foreground && !activity.isFinishing && !activity.isDestroyed &&
            keyguard != null && !keyguard.isDeviceLocked && !keyguard.isKeyguardLocked && pending == null
        if (admitted) OwnerAccessRuntime.unlocked = true
        result.success(admitted)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "authenticate" -> authenticate(result)
            "openDeviceSession" -> openDeviceSession(result)
            "lock" -> { lock(); result.success(null) }
            "openSecuritySettings" -> { activity.startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS)); result.success(null) }
            else -> result.notImplemented()
        }
    }

    fun lock() {
        ++generation
        OwnerAccessRuntime.unlocked = false
        val previous = pending
        pending = null
        val previousSignal = signal
        signal = null
        previousSignal?.cancel()
        previous?.reply?.success(false)
        onLocked()
    }

    private fun authenticate(result: MethodChannel.Result) {
        if (pending != null) { result.error("AUTH_BUSY", "Verification already in progress.", null); return }
        val keyguard = activity.getSystemService(KeyguardManager::class.java)
        if (!keyguard.isDeviceSecure) { result.error("DEVICE_NOT_SECURE", "Set a device PIN, pattern or password first.", null); return }
        OwnerAccessRuntime.unlocked = false
        val attempt = Attempt(++generation, result)
        pending = attempt
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val cancellation = CancellationSignal()
                signal = cancellation
                BiometricPrompt.Builder(activity).setTitle("Unlock Nimmy")
                    .setSubtitle("Verify the device owner to open private data")
                    .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.DEVICE_CREDENTIAL)
                    .build().authenticate(cancellation, activity.mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult?) { finish(attempt.generation, true) }
                        override fun onAuthenticationError(code: Int, message: CharSequence?) { finish(attempt.generation, false) }
                    })
            } else {
                @Suppress("DEPRECATION")
                val intent = keyguard.createConfirmDeviceCredentialIntent("Unlock Nimmy", "Verify the device owner")
                if (intent == null || nextRequestCode > 0xffff) { finish(attempt.generation, false); return }
                // Never reuse a request code during this Activity's lifetime: a
                // cancelled credential Activity may return after a new attempt.
                val requestCode = nextRequestCode++
                attempt.requestCode = requestCode
                issuedRequestCodes.add(requestCode)
                @Suppress("DEPRECATION")
                activity.startActivityForResult(intent, requestCode)
            }
        } catch (_: Exception) { finish(attempt.generation, false) }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (!issuedRequestCodes.remove(requestCode)) return false
        val attempt = pending
        if (attempt?.requestCode == requestCode) finish(attempt.generation, resultCode == Activity.RESULT_OK)
        return true
    }

    private fun finish(attemptGeneration: Long, success: Boolean) {
        val attempt = pending ?: return
        if (generation != attemptGeneration || attempt.generation != attemptGeneration) return
        pending = null
        signal = null
        OwnerAccessRuntime.unlocked = success
        attempt.reply.success(success)
    }

    companion object { const val REQUEST_CODE = 7812 }
}
