package ai.nimmy.nimmy

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.provider.Settings
import ai.nimmy.nimmy.security.OwnerAccessPolicy
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

object OwnerAccessRuntime {
    @Volatile private var keyguard: KeyguardManager? = null
    @Volatile var unlocked = false
        get() = field && runCatching {
            keyguard?.let { !it.isDeviceLocked && !it.isKeyguardLocked } == true
        }.getOrDefault(false)
        set(value) { field = value; WakeWordRuntime.setOwnerUnlocked(unlocked) }

    fun bindDevice(manager: KeyguardManager) {
        keyguard = manager
        unlocked = false
    }
}

/** Optional app lock; native admission still requires a current foreground session. */
class OwnerAccess(
    private val activity: Activity,
    private val onLocked: () -> Unit = {}
) : MethodChannel.MethodCallHandler {
    private data class Attempt(
        val sessionId: Long,
        val revision: Long,
        val reply: MethodChannel.Result,
        val requestedLock: Boolean? = null,
        var requestCode: Int? = null
    )
    private val keyguard = activity.getSystemService(KeyguardManager::class.java)
    // Personal debug APK follows Android keyguard. Preserve release preferences.
    private val phoneOnly = (activity.applicationInfo.flags and
        android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0
    private val preferences = activity.getSharedPreferences("nimmy_owner_access", Context.MODE_PRIVATE)
    private val policy = OwnerAccessPolicy(object : OwnerAccessPolicy.Store {
        override fun readLockEnabled(): Boolean = !phoneOnly && preferences.getBoolean("app_lock_enabled", false)
        override fun writeLockEnabled(enabled: Boolean): Boolean {
            val previous = preferences.getBoolean("app_lock_enabled", false)
            if (preferences.edit().putBoolean("app_lock_enabled", enabled).commit()) return true
            // SharedPreferences changes its in-process cache before disk IO.
            // Restore that cache too, so a rejected disable cannot affect a
            // later Activity/session through a cached, unacknowledged value.
            preferences.edit().putBoolean("app_lock_enabled", previous).commit()
            return false
        }
    })
    private var pending: Attempt? = null
    private var signal: CancellationSignal? = null
    private var nextRequestCode = REQUEST_CODE
    private val issuedRequestCodes = mutableSetOf<Int>()
    private var disposed = false
    val authenticating: Boolean get() = pending != null

    init { OwnerAccessRuntime.bindDevice(keyguard) }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (disposed) { result.error("OWNER_SESSION_CLOSED", "Reopen Nimmy.", null); return }
        if (call.method == "openSecuritySettings") {
            activity.startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS)); result.success(null); return
        }
        if (call.method == "openSession") {
            cancelPending()
            try {
                policy.observePhoneUnlocked(phoneUnlocked())
                policy.openSession()
                publishAccess()
                result.success(snapshot())
            } catch (_: Exception) {
                publishAccess()
                result.error("LOCK_POLICY_UNAVAILABLE", "App lock settings could not be read. Retry opening Nimmy.", null)
            }
            return
        }
        val sessionId = call.argument<Number>("sessionId")?.toLong()
        if (sessionId == null || !policy.isCurrent(sessionId)) {
            // A late cleanup from a previous owner cannot close the new owner.
            if (call.method == "closeSession") result.success(null)
            else result.error("OWNER_SESSION_CHANGED", "This workspace session has ended.", null)
            return
        }
        policy.observePhoneUnlocked(phoneUnlocked())
        publishAccess()
        when (call.method) {
            "readState" -> result.success(snapshot())
            "authenticate" -> if (phoneOnly) result.success(policy.isAdmitted()) else authenticate(sessionId, result)
            "setAppLockEnabled" -> {
                val enabled = call.argument<Boolean>("enabled")
                if (phoneOnly) result.success(snapshot())
                else if (enabled == null) result.error("INVALID_ARGUMENT", "App lock choice is required.", null)
                else if (enabled == policy.isLockEnabled()) result.success(snapshot())
                else authenticate(sessionId, result, enabled)
            }
            "lock" -> { if (!phoneOnly) lock(sessionId); result.success(null) }
            "closeSession" -> {
                if (policy.closeSession(sessionId)) { cancelPending(); publishAccess(forceStop = true) }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun setForeground(foreground: Boolean) {
        if (disposed) return
        if (foreground) policy.resume(phoneUnlocked())
        else policy.pause(pending != null)
        publishAccess(forceStop = !foreground)
    }

    private fun phoneUnlocked(): Boolean = runCatching {
        !keyguard.isDeviceLocked && !keyguard.isKeyguardLocked
    }.getOrDefault(false)

    private fun snapshot(): Map<String, Any> = mapOf(
        "sessionId" to policy.sessionId(),
        "stateVersion" to policy.stateVersion(),
        "appLockEnabled" to policy.isLockEnabled(),
        "unlocked" to policy.isAdmitted(),
        "foreground" to policy.isForeground(),
        "phoneUnlocked" to policy.isPhoneUnlocked()
    )

    private fun publishAccess(forceStop: Boolean = false) {
        val wasUnlocked = OwnerAccessRuntime.unlocked
        OwnerAccessRuntime.unlocked = policy.isAdmitted()
        if (forceStop || (wasUnlocked && !OwnerAccessRuntime.unlocked)) onLocked()
    }

    private fun lock(sessionId: Long) {
        if (!policy.lock(sessionId)) return
        cancelPending()
        publishAccess(forceStop = true)
    }

    private fun cancelPending() {
        val previous = pending
        pending = null
        val previousSignal = signal
        signal = null
        previousSignal?.cancel()
        previous?.let { decline(it, "OWNER_SESSION_CHANGED") }
    }

    private fun decline(attempt: Attempt, code: String = "OWNER_VERIFICATION_CANCELLED") {
        if (attempt.requestedLock == null) attempt.reply.success(false)
        else attempt.reply.error(code, "App lock was not changed. Phone verification was not completed.", null)
    }

    private fun authenticate(sessionId: Long, result: MethodChannel.Result, requestedLock: Boolean? = null) {
        if (pending != null) { result.error("AUTH_BUSY", "Verification already in progress.", null); return }
        if (!keyguard.isDeviceSecure) {
            result.error("DEVICE_NOT_SECURE", "Set a phone PIN, pattern or password before enabling app lock.", null); return
        }
        val revision = try { policy.beginVerification(sessionId) } catch (_: IllegalStateException) {
            result.error("FOREGROUND_REQUIRED", "Unlock your phone and return to Nimmy.", null); return
        }
        val attempt = Attempt(sessionId, revision, result, requestedLock)
        pending = attempt
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val cancellation = CancellationSignal()
                signal = cancellation
                BiometricPrompt.Builder(activity).setTitle("Verify phone owner")
                    .setSubtitle(if (requestedLock == null) "Unlock Nimmy" else "Change Nimmy app lock")
                    .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.DEVICE_CREDENTIAL)
                    .build().authenticate(cancellation, activity.mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult?) { finish(attempt, true) }
                        override fun onAuthenticationError(code: Int, message: CharSequence?) { finish(attempt, false) }
                    })
            } else {
                @Suppress("DEPRECATION")
                val intent = keyguard.createConfirmDeviceCredentialIntent("Verify phone owner", "Unlock Nimmy or change app lock")
                if (intent == null || nextRequestCode > 0xffff) { finish(attempt, false); return }
                val requestCode = nextRequestCode++
                attempt.requestCode = requestCode
                issuedRequestCodes.add(requestCode)
                @Suppress("DEPRECATION")
                activity.startActivityForResult(intent, requestCode)
            }
        } catch (_: Exception) { finish(attempt, false) }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (!issuedRequestCodes.remove(requestCode)) return false
        val attempt = pending
        if (attempt?.requestCode == requestCode) finish(attempt, resultCode == Activity.RESULT_OK)
        return true
    }

    private fun finish(attempt: Attempt, accepted: Boolean) {
        if (pending !== attempt) return
        pending = null
        signal = null
        val verified = policy.completeVerification(attempt.sessionId, attempt.revision, accepted)
        if (!verified) { publishAccess(); decline(attempt); return }
        val requested = attempt.requestedLock
        if (requested == null) {
            publishAccess()
            attempt.reply.success(true)
            return
        }
        val saved = runCatching {
            policy.changeLockEnabled(attempt.sessionId, attempt.revision, requested)
        }.getOrDefault(false)
        publishAccess()
        if (saved) attempt.reply.success(snapshot())
        else attempt.reply.error("LOCK_SAVE_FAILED", "App lock settings could not be saved. The previous choice remains active.", null)
    }

    fun dispose() {
        if (disposed) return
        disposed = true
        policy.closeSession(policy.sessionId())
        cancelPending()
        publishAccess(forceStop = true)
    }

    companion object { const val REQUEST_CODE = 7812 }
}
