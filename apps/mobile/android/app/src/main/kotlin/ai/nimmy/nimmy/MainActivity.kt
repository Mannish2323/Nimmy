package ai.nimmy.nimmy

import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * 🟣 NIMMY — Flutter Android Main Activity (Kotlin)
 * ==================================================
 * Supports lockscreen activation and wake-up via voice or alarms,
 * and registers the native Nimmy platform bridge channel on startup.
 */
class MainActivity : FlutterActivity() {

    private val personalTools by lazy { PersonalTools(this) }

    override fun onPause() {
        personalTools.stopAudio()
        super.onPause()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableLockScreenDisplay()
    }

    private fun enableLockScreenDisplay() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
            )
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        io.flutter.plugin.common.MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "ai.nimmy.nimmy/personal_tools").setMethodCallHandler(personalTools)

        // Register Nimmy native bridge channel
        NimmyBridgeChannel.register(
            flutterEngine.dartExecutor.binaryMessenger,
            applicationContext
        )
    }
}
