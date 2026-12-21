package ai.nimmy.nimmy

import android.content.Context
import android.util.Base64
import android.view.View
import android.webkit.WebView
import android.webkit.WebViewClient
import android.webkit.WebResourceRequest
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/** Bundled motion study. No native bridge, network, file access or microphone. */
class MotionStudioFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    private val previews = mutableSetOf<WebView>()

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val page = context.assets.open("nimmy-motion.html").use { it.readBytes() }
        val web = WebView(context).apply {
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.blockNetworkLoads = true
            settings.mediaPlaybackRequiresUserGesture = true
            settings.javaScriptEnabled = true
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) = true
            }
            loadData(Base64.encodeToString(page, Base64.NO_WRAP), "text/html", "base64")
        }
        previews.add(web)
        return object : PlatformView {
            override fun getView(): View = web
            override fun dispose() {
                if (previews.remove(web)) {
                    web.stopLoading()
                    web.destroy()
                }
            }
        }
    }

    fun pause() {
        previews.forEach {
            it.evaluateJavascript("document.querySelector('audio')?.pause()", null)
            it.onPause()
        }
    }

    fun resume() = previews.forEach { it.onResume() }
}
