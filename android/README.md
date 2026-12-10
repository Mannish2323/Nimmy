# Nimmy LiveKit Android Client (Real-Time Multimodal Voice & Actions)

Native Android client for Nimmy powered by **LiveKit Android SDK** and **WebRTC**. It streams microphone audio in real time, plays Nimmy's spoken responses with sub-second latency, and listens for LiveKit data channel events (`nimmy_android_action`) to execute native Android actions like WhatsApp sharing, phone dialing, and web opening.

---

## Architecture Flow

```
[User Speaks] 🎙️
      │ (Ultra-low latency WebRTC Audio Track)
      ▼
[LiveKit Cloud / Local Room]
      ▲
      │ (Audio stream + Camera vision)
[Nimmy Voice Worker (src.agent)]
      │
      ├─► Responds in natural spoken voice (AssemblyAI STT + Gemini 3.8 Flash + Fish Audio TTS)
      │
      └─► When WhatsApp/Call/Link action needed:
          publishes data packet:
          {
            "type": "nimmy_android_action",
            "action_type": "whatsapp_share" | "dial_number" | "open_url",
            "payload": { ... }
          }
      ▼
[Android NimmyLiveKitManager.kt]
      │
      ▼
[MainActivity.kt (Native Android Intents)]
      ├─► "whatsapp_share" → Pre-fills & launches WhatsApp chat
      ├─► "dial_number"   → Opens native Android phone dialer (tel:...)
      └─► "open_url"      → Launches default mobile browser
```

---

## Dynamic Token Dispatch (Zero Hardcoding)

You do **not** need to hardcode static LiveKit JWT tokens into the Android app. 

When you tap **Connect Nimmy**:
1. The app makes a quick HTTP call to `GET http://<YOUR_PC_IP>:8081/livekit/token` (with header `X-Nimmy-Token`).
2. `nimmy_server.py` creates a fresh, short-lived LiveKit participant token.
3. It automatically issues a LiveKit agent dispatch call to spin up Nimmy inside that exact room.
4. Android receives the room token and connects instantly.

---

## Setup & Running

### 1. Start Nimmy PC Services
On your PC:
```bash
python run.py
```
This runs:
- LiveKit Agent Worker (`src.agent dev`)
- Nimmy Web Playground (`http://localhost:8080`)
- PC Task Watcher (`pc_agent.py watch`)
- Nimmy Core Server (`http://localhost:8081` with `/livekit/token` endpoint)

### 2. Open in Android Studio
1. Open Android Studio -> **Open...** -> Select `/home/manish/Downloads/Nimmy/android`.
2. Sync Gradle dependencies.
3. Connect your Android phone via USB debugging.
4. Click **Run 'app'** (`Shift + F10`).

### 3. Connect from Phone
1. Enter your PC's IP address (e.g. `http://192.168.1.50:8081`).
2. Enter token `nimmy-local-secret-change-me`.
3. Tap **Connect Nimmy** and grant microphone permission when prompted.
4. Start talking naturally to Nimmy!

---

## Spoken Command Triggers for Android Actions

- *"Nimmy, Papa ko call lagao / dial 9876543210"*
  - Nimmy calls tool `dial_phone_call` -> Android dialer opens immediately with the number.
- *"Nimmy, WhatsApp par message bhejo: 'Main 5 minute mein aa raha hoon'"*
  - Nimmy calls tool `share_on_whatsapp` -> WhatsApp opens with message pre-filled.
- *"Nimmy, example.com website open karo mere phone pe"*
  - Nimmy calls tool `open_mobile_url` -> Phone browser launches the link.
