package com.nimmy.android

import android.content.Context
import android.util.Log
import io.livekit.android.LiveKit
import io.livekit.android.events.RoomEvent
import io.livekit.android.events.collect
import io.livekit.android.room.Room
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import org.json.JSONObject

data class NimmyAndroidAction(
    val actionType: String,
    val payload: JSONObject
)

class NimmyLiveKitManager(
    private val context: Context,
    private val scope: CoroutineScope,
    private val onStatusChange: (String) -> Unit,
    private val onActionReceived: (NimmyAndroidAction) -> Unit
) {
    private var room: Room? = null
    private var eventJob: Job? = null
    private var isMicEnabled = true

    fun connect(livekitUrl: String, participantToken: String) {
        disconnect()
        onStatusChange("Nimmy room se connect ho raha hai...")

        val newRoom = LiveKit.create(appContext = context)
        room = newRoom

        eventJob = scope.launch {
            newRoom.events.collect { event ->
                when (event) {
                    is RoomEvent.Connected -> {
                        onStatusChange("Nimmy Live hai — bolna shuru karein")
                        newRoom.localParticipant.setMicrophoneEnabled(isMicEnabled)
                    }
                    is RoomEvent.Disconnected -> {
                        onStatusChange("Disconnected")
                    }
                    is RoomEvent.FailedToConnect -> {
                        onStatusChange("Connect fail: ${event.error.localizedMessage ?: "Unknown error"}")
                    }
                    is RoomEvent.DataReceived -> {
                        handleIncomingData(event.data)
                    }
                    else -> Unit
                }
            }
        }

        scope.launch {
            try {
                newRoom.connect(url = livekitUrl, token = participantToken)
            } catch (e: Exception) {
                Log.e("NimmyLiveKit", "Connection error", e)
                onStatusChange("Error: ${e.message}")
            }
        }
    }

    private fun handleIncomingData(bytes: ByteArray) {
        try {
            val raw = String(bytes, Charsets.UTF_8)
            val json = JSONObject(raw)
            if (json.optString("type") == "nimmy_android_action") {
                val actionType = json.optString("action_type")
                val payload = json.optJSONObject("payload") ?: JSONObject()
                onActionReceived(NimmyAndroidAction(actionType, payload))
            }
        } catch (e: Exception) {
            Log.e("NimmyLiveKit", "Data parse error", e)
        }
    }

    fun toggleMic(): Boolean {
        isMicEnabled = !isMicEnabled
        val currentRoom = room
        if (currentRoom != null) {
            scope.launch {
                currentRoom.localParticipant.setMicrophoneEnabled(isMicEnabled)
            }
        }
        return isMicEnabled
    }

    fun disconnect() {
        eventJob?.cancel()
        eventJob = null
        room?.disconnect()
        room?.release()
        room = null
    }
}
