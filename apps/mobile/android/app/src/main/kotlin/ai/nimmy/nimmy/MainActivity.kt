package ai.nimmy.nimmy
import android.os.Build
import android.os.Bundle
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.PowerManager
import io.flutter.plugin.common.EventChannel
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
class MainActivity : FlutterActivity() {
    private val motionStudio = MotionStudioFactory()
    private val personalTools by lazy { PersonalTools(this) }
    private var nimmyBridge: NimmyBridgeChannel? = null
    private var companionViews: NimmyCompanionViewFactory? = null
    private var companionHostActive = false
    private val ownerAccess by lazy { OwnerAccess(this) { nimmyBridge?.stopPrivateAudio(); personalTools.stopAudio() } }
    private var powerEvents: EventChannel.EventSink? = null
    private val powerReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == PowerManager.ACTION_POWER_SAVE_MODE_CHANGED) emitPowerMode()
        }
    }
    private fun emitPowerMode() {
        powerEvents?.success((getSystemService(Context.POWER_SERVICE) as PowerManager).isPowerSaveMode)
    }
    private fun stopPowerEvents() {
        if (powerEvents == null) return
        powerEvents = null
        unregisterReceiver(powerReceiver)
    }
    private val powerHandler = object : EventChannel.StreamHandler {
        override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
            stopPowerEvents()
            val filter = IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
            if (Build.VERSION.SDK_INT >= 33) {
                registerReceiver(powerReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(powerReceiver, filter)
            }
            powerEvents = events
            emitPowerMode()
        }
        override fun onCancel(arguments: Any?) = stopPowerEvents()
    }

    override fun onResume() {
        // Flutter can ask for a fresh owner snapshot during super.onResume().
        ownerAccess.setForeground(true)
        super.onResume()
        emitPowerMode()
        motionStudio.resume()
        companionHostActive = true
        companionViews?.setHostActive(true)
        WakeWordRuntime.setForeground(true)
    }
    override fun onPause() {
        motionStudio.pause()
        companionHostActive = false
        companionViews?.setHostActive(false)
        WakeWordRuntime.setForeground(false)
        nimmyBridge?.stopWakeForOwnerBoundary("app_backgrounded")
        personalTools.stopAudio()
        ownerAccess.setForeground(false)
        super.onPause()
    }
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) { setShowWhenLocked(false); setTurnScreenOn(false) }
    }
    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!ownerAccess.onActivityResult(requestCode, resultCode)) super.onActivityResult(requestCode, resultCode, data)
    }
    override fun onDestroy() { stopPowerEvents(); companionViews?.dispose(); companionViews = null; ownerAccess.dispose(); nimmyBridge?.dispose(); nimmyBridge = null; super.onDestroy() }
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "ai.nimmy.nimmy/power")
            .setStreamHandler(powerHandler)
        flutterEngine.platformViewsController.registry.registerViewFactory("ai.nimmy.nimmy/motion", motionStudio)
        val companionFactory = NimmyCompanionViewFactory(flutterEngine.dartExecutor.binaryMessenger)
        companionViews = companionFactory
        companionFactory.setHostActive(companionHostActive)
        flutterEngine.platformViewsController.registry.registerViewFactory("ai.nimmy.nimmy/companion", companionFactory)
        io.flutter.plugin.common.MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ai.nimmy.nimmy/personal_tools")
            .setMethodCallHandler { call, result ->
                if (call.method != "closeAudio" && !OwnerAccessRuntime.unlocked) result.error("OWNER_LOCKED", "Unlock Nimmy before using private tools.", null)
                else personalTools.onMethodCall(call, result)
            }
        io.flutter.plugin.common.MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ai.nimmy.nimmy/owner_access").setMethodCallHandler(ownerAccess)
        nimmyBridge = NimmyBridgeChannel.register(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
    }
}
