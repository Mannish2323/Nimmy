package ai.nimmy.nimmy
import android.os.Build
import android.os.Bundle
import android.content.Intent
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
    override fun onResume() {
        super.onResume()
        motionStudio.resume()
        ownerAccess.setForeground(true)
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
    override fun onDestroy() { companionViews?.dispose(); companionViews = null; ownerAccess.dispose(); nimmyBridge?.dispose(); nimmyBridge = null; super.onDestroy() }
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
