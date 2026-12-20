package ai.nimmy.nimmy

import android.content.Context
import android.graphics.Color
import android.net.Uri
import android.net.http.SslError
import android.os.Handler
import android.os.Looper
import android.webkit.GeolocationPermissions
import android.webkit.JavascriptInterface
import android.webkit.PermissionRequest
import android.webkit.RenderProcessGoneDetail
import android.webkit.SslErrorHandler
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.view.View
import android.widget.FrameLayout
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.json.JSONObject
import java.io.ByteArrayInputStream
import ai.nimmy.nimmy.companion.CompanionAssetPolicy

/** A fixed local scene. This is not a browser or an assistant-action bridge. */
class NimmyCompanionViewFactory(private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    private val views = mutableSetOf<NimmyCompanionPlatformView>()
    private var hostActive = false

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val view = NimmyCompanionPlatformView(context, messenger, viewId, args) {
            views.remove(it)
        }
        views.add(view)
        view.setHostActive(hostActive)
        return view
    }

    fun setHostActive(active: Boolean) {
        hostActive = active
        views.toList().forEach { it.setHostActive(active) }
    }

    fun dispose() {
        views.toList().forEach { it.dispose() }
        views.clear()
    }
}

private class NimmyCompanionPlatformView(
    private val context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
    initialState: Any?,
    private val onDisposed: (NimmyCompanionPlatformView) -> Unit
) : PlatformView {
    companion object {
        private val STATES = setOf("idle", "listening", "thinking", "speaking")
        private val STATE_KEYS = setOf("state", "audioLevel", "motionEnabled", "active", "powerSave")
        private val HEADERS = mapOf(
            "Cache-Control" to "no-store",
            "X-Content-Type-Options" to "nosniff",
            "Content-Security-Policy" to
                "default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; " +
                "img-src 'self' blob: data:; connect-src 'self' blob:; frame-src 'none'; " +
                "worker-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'"
        )
    }

    private val root = FrameLayout(context)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "ai.nimmy.nimmy/companion/$viewId")
    private var webView: WebView? = null
    private val jelly = (initialState as? Map<*, *>)?.get("jelly") == true
    private val startUrl = if (jelly) CompanionAssetPolicy.JELLY_URL else CompanionAssetPolicy.START_URL
    private var desired = boundedState((initialState as? Map<*, *>)?.filterKeys { it != "jelly" }) ?: JSONObject()
        .put("state", "idle").put("audioLevel", 0.0).put("motionEnabled", false)
        .put("active", false).put("powerSave", true)
    private var disposed = false
    private var failed = false
    private var ready = false
    private var pageLoaded = false
    private var hostActive = false

    init {
        root.setBackgroundColor(if (jelly) Color.TRANSPARENT else Color.rgb(16, 9, 27))
        channel.setMethodCallHandler { call, result ->
            if (disposed) {
                result.success(false)
                return@setMethodCallHandler
            }
            when (call.method) {
                "update" -> {
                    val next = boundedState(call.arguments)
                    if (next == null) {
                        result.error("INVALID_RENDER_STATE", "Unsupported companion state.", null)
                    } else {
                        desired = next
                        syncState()
                        result.success(!failed)
                        // The GLB can finish before Dart installs its handler.
                        // Replaying an immutable ready event closes that race;
                        // Dart accepts it only once per platform-view instance.
                        if (ready && !failed) {
                            channel.invokeMethod("event", mapOf("type" to "ready"))
                        }
                    }
                }
                "rotate", "zoom" -> {
                    val value = (call.arguments as? Number)?.toDouble()
                    if (value == null || !value.isFinite()) {
                        result.error("INVALID_CAMERA_VALUE", "Unsupported camera value.", null)
                    } else if (!ready || !effectiveActive() || failed) {
                        result.success(false)
                    } else {
                        val bound = if (call.method == "rotate") 90.0 else 1.0
                        result.success(evaluate("window.NimmyCompanion?.${call.method}(${value.coerceIn(-bound, bound)});"))
                    }
                }
                "resetView" -> {
                    if (!ready || !effectiveActive() || failed) result.success(false)
                    else {
                        result.success(evaluate("window.NimmyCompanion?.resetView();"))
                    }
                }
                "dispose" -> {
                    dispose()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        try {
            val view = WebView(context)
            webView = view
            view.setBackgroundColor(Color.TRANSPARENT)
            view.isHorizontalScrollBarEnabled = false
            view.isVerticalScrollBarEnabled = false
            view.contentDescription = "Interactive Nimmy companion"
            view.settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = false
                allowFileAccess = false
                allowContentAccess = false
                javaScriptCanOpenWindowsAutomatically = false
                setSupportMultipleWindows(false)
                mediaPlaybackRequiresUserGesture = true
                mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
                cacheMode = WebSettings.LOAD_NO_CACHE
            }
            view.addJavascriptInterface(StatusBridge(), "NimmyCompanionBridge")
            view.webChromeClient = object : WebChromeClient() {
                override fun onPermissionRequest(request: PermissionRequest) = request.deny()
                override fun onGeolocationPermissionsShowPrompt(
                    origin: String?, callback: GeolocationPermissions.Callback?
                ) { callback?.invoke(origin, false, false) }

                override fun onShowFileChooser(
                    webView: WebView?, callback: ValueCallback<Array<Uri>>?,
                    params: WebChromeClient.FileChooserParams?
                ): Boolean {
                    callback?.onReceiveValue(null)
                    return true
                }
            }
            view.webViewClient = object : WebViewClient() {
                override fun shouldInterceptRequest(
                    view: WebView?, request: WebResourceRequest
                ): WebResourceResponse = localResource(request.url.toString(), request.method)

                override fun shouldOverrideUrlLoading(
                    view: WebView?, request: WebResourceRequest?
                ): Boolean = true

                override fun onPageFinished(view: WebView?, url: String?) {
                    if (disposed || url != startUrl) return
                    pageLoaded = true
                    syncState()
                }

                override fun onReceivedError(
                    view: WebView?, request: WebResourceRequest?, error: WebResourceError?
                ) {
                    if (request?.isForMainFrame == true) fail()
                }

                override fun onReceivedSslError(
                    view: WebView?, handler: SslErrorHandler?, error: SslError?
                ) {
                    handler?.cancel()
                    fail()
                }

                override fun onRenderProcessGone(
                    view: WebView?, detail: RenderProcessGoneDetail?
                ): Boolean {
                    fail(stopRenderer = false)
                    destroyWebView()
                    return true
                }
            }
            root.addView(view, FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT
            ))
            view.loadUrl(startUrl)
        } catch (_: RuntimeException) {
            // Missing/disabled System WebView is a usable portrait fallback.
            fail()
            destroyWebView()
        } catch (_: LinkageError) {
            fail()
            destroyWebView()
        }
    }

    override fun getView(): View = root

    fun setHostActive(active: Boolean) {
        if (disposed) return
        hostActive = active
        syncState()
    }

    private fun effectiveActive(): Boolean = hostActive && desired.optBoolean("active", false)

    private fun syncState() {
        if (disposed || failed) return
        val next = JSONObject(desired.toString()).put("active", effectiveActive())
        if ((pageLoaded || ready) && !evaluate("window.NimmyCompanion?.update($next);")) return
        try {
            if (effectiveActive()) webView?.onResume() else webView?.onPause()
        } catch (_: RuntimeException) {
            fail(stopRenderer = false)
        }
    }

    private fun evaluate(script: String): Boolean {
        val view = webView ?: return false
        if (disposed || failed) return false
        return try {
            view.evaluateJavascript(script, null)
            true
        } catch (_: RuntimeException) {
            fail(stopRenderer = false)
            false
        } catch (_: LinkageError) {
            fail(stopRenderer = false)
            false
        }
    }

    private fun localResource(url: String, method: String): WebResourceResponse {
        val asset = CompanionAssetPolicy.resolve(url, method) ?: return denied()
        if (asset.assetPath.startsWith("jelly/") != jelly) return denied()
        val mime = asset.mimeType
        return try {
            WebResourceResponse(mime, if (mime.startsWith("text/") || mime == "application/javascript") "UTF-8" else null,
                200, "OK", HEADERS, context.assets.open(asset.assetPath))
        } catch (_: Exception) {
            denied()
        }
    }

    private fun denied() = WebResourceResponse("text/plain", "UTF-8", 403,
        "Forbidden", HEADERS, ByteArrayInputStream(ByteArray(0)))

    private fun boundedState(value: Any?): JSONObject? {
        val data = value as? Map<*, *> ?: return null
        if (data.keys != STATE_KEYS) return null
        val state = data["state"] as? String ?: return null
        val level = (data["audioLevel"] as? Number)?.toDouble() ?: return null
        val motion = data["motionEnabled"] as? Boolean ?: return null
        val active = data["active"] as? Boolean ?: return null
        val powerSave = data["powerSave"] as? Boolean ?: return null
        if (state !in STATES || !level.isFinite()) return null
        return JSONObject().put("state", state).put("audioLevel", level.coerceIn(0.0, 1.0))
            .put("motionEnabled", motion).put("active", active).put("powerSave", powerSave)
    }

    private inner class StatusBridge {
        @JavascriptInterface
        fun postMessage(raw: String) {
            if (raw.length > 256 || raw.toByteArray(Charsets.UTF_8).size > 256) return
            val status = runCatching { JSONObject(raw) }.getOrNull() ?: return
            val type = status.optString("type")
            if (type !in setOf("loading", "ready", "error")) return
            if (status.keys().asSequence().any { it != "type" && it != "message" }) return
            if (status.has("message") && status.optString("message") != "viewer_unavailable") return
            mainHandler.post {
                if (disposed || failed) return@post
                when (type) {
                    "ready" -> if (!ready) {
                        ready = true
                        syncState()
                        if (ready && !failed) channel.invokeMethod("event", mapOf("type" to "ready"))
                    }
                    "error" -> fail()
                    else -> Unit
                }
            }
        }
    }

    private fun fail(stopRenderer: Boolean = true) {
        if (disposed || failed) return
        failed = true
        ready = false
        if (stopRenderer) runCatching {
            webView?.evaluateJavascript("window.NimmyCompanion?.update({active:false});", null)
        }
        runCatching { webView?.onPause() }
        channel.invokeMethod("event", mapOf("type" to "error", "message" to "viewer_unavailable"))
    }

    private fun destroyWebView() {
        webView?.let { view ->
            runCatching { root.removeView(view) }
            runCatching { view.removeJavascriptInterface("NimmyCompanionBridge") }
            runCatching { view.stopLoading() }
            runCatching { view.onPause() }
            runCatching { view.destroy() }
        }
        webView = null
    }

    override fun dispose() {
        if (disposed) return
        runCatching { webView?.evaluateJavascript("window.NimmyCompanion?.dispose();", null) }
        disposed = true
        mainHandler.removeCallbacksAndMessages(null)
        channel.setMethodCallHandler(null)
        destroyWebView()
        onDisposed(this)
    }
}
