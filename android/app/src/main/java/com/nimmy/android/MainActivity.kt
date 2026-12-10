package com.nimmy.android

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.Button
import android.widget.EditText
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import androidx.lifecycle.lifecycleScope
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

class MainActivity : AppCompatActivity() {

    private lateinit var tvStatus: TextView
    private lateinit var tvLastAction: TextView
    private lateinit var btnConnect: Button
    private lateinit var btnMic: Button
    private lateinit var etServerUrl: EditText
    private lateinit var etToken: EditText
    private lateinit var progressBar: ProgressBar
    private lateinit var prefs: SharedPreferences

    private lateinit var nimmyManager: NimmyLiveKitManager
    private var isConnected = false

    private val httpClient = OkHttpClient.Builder()
        .connectTimeout(10, TimeUnit.SECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        .build()

    private val audioPermissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        if (granted) {
            fetchTokenAndConnect()
        } else {
            tvStatus.text = "Microphone permission zaroori hai voice chat ke liye."
            Toast.makeText(this, "Mic permission denied.", Toast.LENGTH_LONG).show()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)

        prefs = getSharedPreferences("nimmy_android_prefs", Context.MODE_PRIVATE)

        tvStatus = findViewById(R.id.tvStatus)
        tvLastAction = findViewById(R.id.tvLastAction)
        btnConnect = findViewById(R.id.btnConnect)
        btnMic = findViewById(R.id.btnMic)
        etServerUrl = findViewById(R.id.etServerUrl)
        etToken = findViewById(R.id.etToken)
        progressBar = findViewById(R.id.progressBar)

        // Load saved settings
        val defaultServer = "http://192.168.1.50:8081"
        val defaultToken = "nimmy-local-secret-change-me"
        etServerUrl.setText(prefs.getString("server_url", defaultServer))
        etToken.setText(prefs.getString("api_token", defaultToken))

        nimmyManager = NimmyLiveKitManager(
            context = this,
            scope = lifecycleScope,
            onStatusChange = { status ->
                runOnUiThread {
                    tvStatus.text = status
                    if (status.contains("Live", ignoreCase = true)) {
                        progressBar.visibility = View.GONE
                        btnConnect.text = "Disconnect Nimmy"
                        btnConnect.isEnabled = true
                    } else if (status.contains("fail", ignoreCase = true) || status.contains("error", ignoreCase = true)) {
                        progressBar.visibility = View.GONE
                        btnConnect.text = "Connect Nimmy"
                        btnConnect.isEnabled = true
                    }
                }
            },
            onActionReceived = { action ->
                runOnUiThread {
                    executeAndroidAction(action)
                }
            }
        )

        btnConnect.setOnClickListener {
            saveConfig()
            if (!isConnected) {
                checkPermissionAndConnect()
            } else {
                nimmyManager.disconnect()
                isConnected = false
                btnConnect.text = "Connect Nimmy"
                tvStatus.text = "Disconnected"
                progressBar.visibility = View.GONE
            }
        }

        btnMic.setOnClickListener {
            val micOn = nimmyManager.toggleMic()
            btnMic.text = if (micOn) "🎙️ Mic: ON" else "🔇 Mic: MUTED"
        }
    }

    private fun saveConfig() {
        prefs.edit()
            .putString("server_url", etServerUrl.text.toString().trim())
            .putString("api_token", etToken.text.toString().trim())
            .apply()
    }

    private fun checkPermissionAndConnect() {
        val hasPerm = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED

        if (hasPerm) {
            fetchTokenAndConnect()
        } else {
            audioPermissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
        }
    }

    /**
     * Dynamically fetches a fresh short-lived LiveKit token from the Nimmy Server
     * (/livekit/token), which automatically dispatches Nimmy into the room!
     */
    private fun fetchTokenAndConnect() {
        val serverUrl = etServerUrl.text.toString().trim().removeSuffix("/")
        val token = etToken.text.toString().trim()
        val endpoint = "$serverUrl/livekit/token"

        tvStatus.text = "Nimmy token request bhej rahe hain..."
        progressBar.visibility = View.VISIBLE
        btnConnect.isEnabled = false

        thread {
            try {
                val request = Request.Builder()
                    .url(endpoint)
                    .addHeader("X-Nimmy-Token", token)
                    .get()
                    .build()

                httpClient.newCall(request).execute().use { resp ->
                    val bodyStr = resp.body?.string().orEmpty()
                    if (resp.code == 200) {
                        val json = JSONObject(bodyStr)
                        val lkUrl = json.getString("serverUrl")
                        val lkToken = json.getString("token")
                        val roomName = json.optString("roomName", "nimmy")

                        runOnUiThread {
                            tvStatus.text = "Connecting to room: $roomName..."
                            isConnected = true
                            nimmyManager.connect(lkUrl, lkToken)
                        }
                    } else {
                        runOnUiThread {
                            progressBar.visibility = View.GONE
                            btnConnect.isEnabled = true
                            tvStatus.text = "Token Error (${resp.code}): $bodyStr"
                            Toast.makeText(this, "Failed to get LiveKit token: ${resp.code}", Toast.LENGTH_LONG).show()
                        }
                    }
                }
            } catch (e: Exception) {
                runOnUiThread {
                    progressBar.visibility = View.GONE
                    btnConnect.isEnabled = true
                    tvStatus.text = "Connection Failed: ${e.localizedMessage}"
                    Toast.makeText(this, "PC Server unreachable: ${e.message}", Toast.LENGTH_LONG).show()
                }
            }
        }
    }

    private fun executeAndroidAction(action: NimmyAndroidAction) {
        tvLastAction.text = "Action: ${action.actionType}\nPayload: ${action.payload}"
        when (action.actionType) {
            "whatsapp_share" -> {
                val message = action.payload.optString("message", "").trim()
                if (message.isEmpty()) return
                val intent = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    setPackage("com.whatsapp")
                    putExtra(Intent.EXTRA_TEXT, message)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                try {
                    startActivity(intent)
                    Toast.makeText(this, "Opening WhatsApp...", Toast.LENGTH_SHORT).show()
                } catch (_: ActivityNotFoundException) {
                    val fallback = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, message)
                    }
                    startActivity(Intent.createChooser(fallback, "Send via"))
                }
            }

            "dial_number" -> {
                val phone = action.payload.optString("phone", "").trim()
                if (phone.isEmpty()) return
                val intent = Intent(Intent.ACTION_DIAL).apply {
                    data = Uri.parse("tel:$phone")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(intent)
                Toast.makeText(this, "Opening phone dialer for: $phone", Toast.LENGTH_SHORT).show()
            }

            "open_url" -> {
                val url = action.payload.optString("url", "").trim()
                if (!url.startsWith("http://") && !url.startsWith("https://")) {
                    Toast.makeText(this, "Invalid URL blocked", Toast.LENGTH_SHORT).show()
                    return
                }
                val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(intent)
                Toast.makeText(this, "Opening browser: $url", Toast.LENGTH_SHORT).show()
            }

            else -> {
                Toast.makeText(this, "Unsupported action: ${action.actionType}", Toast.LENGTH_SHORT).show()
            }
        }
    }

    override fun onDestroy() {
        nimmyManager.disconnect()
        super.onDestroy()
    }
}
