package ai.nimmy.nimmy

import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.Canvas
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.RectF
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import kotlin.math.abs

/**
 * User-enabled Android SYSTEM_ALERT_WINDOW floating Hydro Slime bubble.
 * Never started silently without explicit user action and granted overlay permission.
 */
class NimmyFloatingBubbleService : Service() {

    companion object {
        const val ACTION_START = "ai.nimmy.nimmy.FLOATING_START"
        const val ACTION_STOP = "ai.nimmy.nimmy.FLOATING_STOP"
        const val EXTRA_THEME = "theme"
        const val EXTRA_HAT = "hat"
        const val EXTRA_STYLE = "style"

        @Volatile
        var isRunning: Boolean = false
            private set
    }

    private var windowManager: WindowManager? = null
    private var bubbleView: HydroSlimeOverlayView? = null
    private var layoutParams: WindowManager.LayoutParams? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            removeBubble()
            stopSelf()
            return START_NOT_STICKY
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
            removeBubble()
            stopSelf()
            return START_NOT_STICKY
        }

        val themeName = intent?.getStringExtra(EXTRA_THEME) ?: "magicBlue"
        val hatName = intent?.getStringExtra(EXTRA_HAT) ?: "auto"
        val styleName = intent?.getStringExtra(EXTRA_STYLE) ?: "purpleModel"

        if (bubbleView == null) {
            attachBubble(themeName, hatName, styleName)
        } else {
            bubbleView?.updateAppearance(themeName, hatName, styleName)
        }

        isRunning = true
        return START_STICKY
    }

    private fun attachBubble(themeName: String, hatName: String, styleName: String) {
        val wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        windowManager = wm

        val density = resources.displayMetrics.density
        val sizePx = (70 * density).toInt()
        val overlayType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        val params = WindowManager.LayoutParams(
            sizePx,
            sizePx,
            overlayType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = (resources.displayMetrics.widthPixels - sizePx - (16 * density).toInt())
            y = (resources.displayMetrics.heightPixels * 0.62).toInt()
        }
        layoutParams = params

        val view = HydroSlimeOverlayView(this, themeName, hatName, styleName)
        var initialX = 0
        var initialY = 0
        var touchX = 0f
        var touchY = 0f
        var moved = false

        view.setOnTouchListener { _, event ->
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    initialX = params.x
                    initialY = params.y
                    touchX = event.rawX
                    touchY = event.rawY
                    moved = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (event.rawX - touchX).toInt()
                    val dy = (event.rawY - touchY).toInt()
                    if (abs(dx) > 8 || abs(dy) > 8) {
                        moved = true
                    }
                    params.x = initialX + dx
                    params.y = initialY + dy
                    wm.updateViewLayout(view, params)
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (!moved) {
                        val launchIntent = Intent(this, MainActivity::class.java).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                        }
                        startActivity(launchIntent)
                    }
                    true
                }
                else -> false
            }
        }

        wm.addView(view, params)
        bubbleView = view
    }

    private fun removeBubble() {
        bubbleView?.let { view ->
            runCatching { windowManager?.removeView(view) }
        }
        bubbleView = null
        isRunning = false
    }

    override fun onDestroy() {
        removeBubble()
        super.onDestroy()
    }
}

private class HydroSlimeOverlayView(
    context: Context,
    private var themeName: String,
    private var hatName: String,
    private var styleName: String
) : View(context) {

    private val bodyPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val portraitPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private var portrait: Bitmap? = null
    private var portraitAttempted = false
    private val rimPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 4f
        color = Color.argb(225, 224, 242, 254)
    }
    private val eyePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.rgb(15, 23, 42)
    }
    private val glintPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
    }
    private val hatPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.rgb(49, 46, 129)
    }

    fun updateAppearance(theme: String, hat: String, style: String) {
        themeName = theme
        hatName = hat
        styleName = style
        if (style != "purpleModel") {
            portrait?.recycle()
            portrait = null
            portraitAttempted = false
        }
        invalidate()
    }

    private fun loadPortrait(): Bitmap? {
        if (portraitAttempted) return portrait
        portraitAttempted = true
        portrait = runCatching {
            val path = "companion/nimmy-purple-ai-avatar.webp"
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            context.assets.open(path).use { BitmapFactory.decodeStream(it, null, options) }
            var sample = 1
            while (maxOf(options.outWidth, options.outHeight) / sample > 320) sample *= 2
            options.inJustDecodeBounds = false
            options.inSampleSize = sample
            context.assets.open(path).use { BitmapFactory.decodeStream(it, null, options) }
        }.getOrNull()
        return portrait
    }

    override fun onDetachedFromWindow() {
        portrait?.recycle()
        portrait = null
        portraitAttempted = false
        super.onDetachedFromWindow()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        if (styleName == "purpleModel") {
            loadPortrait()?.let { bitmap ->
                val size = minOf(width, height).toFloat()
                val left = (width - size) / 2f
                val top = (height - size) / 2f
                canvas.drawBitmap(bitmap, null, RectF(left, top, left + size, top + size), portraitPaint)
                return
            }
        }
        val cx = width / 2f
        val cy = height / 2f
        val r = (minOf(width, height) * 0.41f)

        bodyPaint.color = when (themeName) {
            "purpleMagic" -> Color.argb(235, 168, 85, 247)
            "aquaGreen" -> Color.argb(235, 45, 212, 191)
            "darkNeon" -> Color.argb(235, 99, 102, 241)
            else -> Color.argb(235, 56, 189, 248)
        }

        val bodyRect = RectF(cx - r, cy - r * 0.85f, cx + r, cy + r * 0.95f)
        canvas.drawOval(bodyRect, bodyPaint)
        canvas.drawOval(bodyRect, rimPaint)

        // Eyes & glints
        val eyeY = cy + r * 0.02f
        val eyeRx = r * 0.16f
        val eyeRy = r * 0.21f
        for (side in listOf(-1f, 1f)) {
            val ex = cx + side * r * 0.30f
            canvas.drawOval(RectF(ex - eyeRx, eyeY - eyeRy, ex + eyeRx, eyeY + eyeRy), eyePaint)
            canvas.drawCircle(ex - eyeRx * 0.25f, eyeY - eyeRy * 0.25f, r * 0.06f, glintPaint)
        }

        // Specular sheen
        canvas.drawCircle(cx - r * 0.42f, cy - r * 0.38f, r * 0.10f, glintPaint)

        // Optional Wizard Hat
        if (hatName == "wizardHat") {
            canvas.drawOval(RectF(cx - r * 0.55f, cy - r * 0.95f, cx + r * 0.55f, cy - r * 0.65f), hatPaint)
        }
    }
}
