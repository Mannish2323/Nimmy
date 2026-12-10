"""
Nimmy Web Playground & Token Server
Lightweight, zero-bloat web frontend for interacting with Nimmy Voice & Multimodal Agent.
"""

import asyncio
import logging
import os
import uuid
from pathlib import Path

from aiohttp import web
from dotenv import load_dotenv
from livekit import api

load_dotenv(".env.local")
load_dotenv(".env")

logger = logging.getLogger("nimmy.web")
logging.basicConfig(level=logging.INFO)

LIVEKIT_URL = os.getenv("LIVEKIT_URL", "")
LIVEKIT_API_KEY = os.getenv("LIVEKIT_API_KEY", "")
LIVEKIT_API_SECRET = os.getenv("LIVEKIT_API_SECRET", "")

HTML_PAGE = """<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Nimmy — Omniscient AI Voice Assistant</title>
  <script src="https://cdn.jsdelivr.net/npm/livekit-client/dist/livekit-client.umd.min.js"></script>
  <link rel="preconnect" href="https://fonts.googleapis.com">
  <link href="https://fonts.googleapis.com/css2?family=Outfit:wght@300;400;500;600;700&family=JetBrains+Mono:wght@400;500&display=swap" rel="stylesheet">
  <style>
    :root {
      --bg: #0b0f19;
      --card: #131b2e;
      --card-border: #1f2d4d;
      --primary: #6366f1;
      --primary-hover: #4f46e5;
      --accent: #06b6d4;
      --text: #f8fafc;
      --text-muted: #94a3b8;
      --bubble-user: #1e293b;
      --bubble-agent: #1e1b4b;
      --success: #10b981;
      --danger: #ef4444;
    }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    body {
      font-family: 'Outfit', sans-serif;
      background: radial-gradient(circle at 50% 0%, #171d33 0%, var(--bg) 75%);
      color: var(--text);
      min-height: 100vh;
      display: flex;
      flex-direction: column;
    }
    header {
      padding: 1rem 2rem;
      display: flex;
      justify-content: space-between;
      align-items: center;
      border-bottom: 1px solid var(--card-border);
      backdrop-filter: blur(8px);
      background: rgba(11, 15, 25, 0.7);
    }
    .logo {
      display: flex;
      align-items: center;
      gap: 0.75rem;
      font-size: 1.35rem;
      font-weight: 700;
      letter-spacing: -0.5px;
    }
    .logo-badge {
      background: linear-gradient(135deg, var(--primary), var(--accent));
      width: 32px;
      height: 32px;
      border-radius: 8px;
      display: flex;
      align-items: center;
      justify-content: center;
      font-weight: 700;
      font-size: 1rem;
    }
    .status-badge {
      display: flex;
      align-items: center;
      gap: 0.5rem;
      padding: 0.4rem 0.9rem;
      border-radius: 9999px;
      background: var(--card);
      border: 1px solid var(--card-border);
      font-size: 0.85rem;
      color: var(--text-muted);
    }
    .status-dot {
      width: 8px;
      height: 8px;
      border-radius: 50%;
      background: var(--danger);
    }
    .status-dot.connected {
      background: var(--success);
      box-shadow: 0 0 10px var(--success);
    }

    main {
      flex: 1;
      display: flex;
      flex-direction: column;
      max-width: 900px;
      width: 100%;
      margin: 0 auto;
      padding: 1.5rem;
      gap: 1.25rem;
    }

    .hero-panel {
      background: var(--card);
      border: 1px solid var(--card-border);
      border-radius: 16px;
      padding: 1.75rem;
      text-align: center;
      position: relative;
      overflow: hidden;
    }
    .hero-panel::before {
      content: '';
      position: absolute;
      top: -50%;
      left: 50%;
      transform: translateX(-50%);
      width: 250px;
      height: 250px;
      background: radial-gradient(circle, rgba(99, 102, 241, 0.15) 0%, transparent 70%);
      pointer-events: none;
    }
    h1 { font-size: 1.75rem; font-weight: 700; margin-bottom: 0.4rem; }
    p.subtitle { color: var(--text-muted); font-size: 0.95rem; margin-bottom: 1.25rem; }

    /* Visualizer */
    .visualizer-container {
      display: flex;
      align-items: center;
      justify-content: center;
      gap: 6px;
      height: 50px;
      margin-bottom: 1.25rem;
    }
    .wave-bar {
      width: 6px;
      height: 12px;
      background: var(--primary);
      border-radius: 9999px;
      transition: height 0.1s ease;
    }
    .speaking .wave-bar {
      animation: wave 1.2s infinite ease-in-out alternate;
    }
    .speaking .wave-bar:nth-child(2) { animation-delay: 0.15s; background: var(--accent); }
    .speaking .wave-bar:nth-child(3) { animation-delay: 0.3s; }
    .speaking .wave-bar:nth-child(4) { animation-delay: 0.45s; background: var(--accent); }
    .speaking .wave-bar:nth-child(5) { animation-delay: 0.6s; }
    @keyframes wave {
      0% { height: 8px; }
      100% { height: 42px; }
    }

    /* Controls */
    .controls-row {
      display: flex;
      justify-content: center;
      align-items: center;
      gap: 1rem;
      flex-wrap: wrap;
    }
    button.btn {
      font-family: inherit;
      font-weight: 600;
      padding: 0.75rem 1.75rem;
      border-radius: 12px;
      border: none;
      cursor: pointer;
      display: inline-flex;
      align-items: center;
      gap: 0.5rem;
      transition: all 0.2s ease;
      font-size: 0.95rem;
    }
    .btn-primary {
      background: linear-gradient(135deg, var(--primary), var(--accent));
      color: white;
      box-shadow: 0 4px 14px rgba(99, 102, 241, 0.35);
    }
    .btn-primary:hover {
      opacity: 0.92;
      transform: translateY(-1px);
    }
    .btn-danger {
      background: var(--danger);
      color: white;
    }
    .btn-secondary {
      background: rgba(255, 255, 255, 0.08);
      color: var(--text);
      border: 1px solid var(--card-border);
    }
    .btn-secondary:hover {
      background: rgba(255, 255, 255, 0.14);
    }
    .btn-secondary.muted {
      color: var(--danger);
      border-color: rgba(239, 68, 68, 0.4);
    }

    /* Chat / Transcript Stream */
    .chat-box {
      flex: 1;
      min-height: 280px;
      max-height: 380px;
      background: var(--card);
      border: 1px solid var(--card-border);
      border-radius: 16px;
      padding: 1.25rem;
      overflow-y: auto;
      display: flex;
      flex-direction: column;
      gap: 0.9rem;
    }
    .message {
      max-width: 80%;
      padding: 0.85rem 1.15rem;
      border-radius: 14px;
      font-size: 0.95rem;
      line-height: 1.5;
      animation: fadeIn 0.2s ease;
    }
    @keyframes fadeIn {
      from { opacity: 0; transform: translateY(6px); }
      to { opacity: 1; transform: translateY(0); }
    }
    .message.agent {
      align-self: flex-start;
      background: var(--bubble-agent);
      border: 1px solid rgba(99, 102, 241, 0.3);
      border-bottom-left-radius: 4px;
    }
    .message.user {
      align-self: flex-end;
      background: var(--bubble-user);
      border: 1px solid var(--card-border);
      border-bottom-right-radius: 4px;
    }
    .message-author {
      font-size: 0.75rem;
      font-weight: 600;
      color: var(--accent);
      margin-bottom: 0.25rem;
      text-transform: uppercase;
      letter-spacing: 0.5px;
    }
    .message.user .message-author {
      color: var(--text-muted);
    }

    /* Text Input Bar */
    .input-bar {
      display: flex;
      gap: 0.75rem;
      background: var(--card);
      border: 1px solid var(--card-border);
      border-radius: 14px;
      padding: 0.5rem 0.75rem;
    }
    .input-bar input {
      flex: 1;
      background: transparent;
      border: none;
      color: var(--text);
      font-size: 0.95rem;
      font-family: inherit;
      padding: 0.5rem;
      outline: none;
    }
    .input-bar input::placeholder {
      color: rgba(148, 163, 184, 0.6);
    }

    /* Suggestions */
    .suggestions {
      display: flex;
      gap: 0.5rem;
      flex-wrap: wrap;
      margin-top: 0.25rem;
    }
    .chip {
      background: rgba(255, 255, 255, 0.05);
      border: 1px solid var(--card-border);
      border-radius: 9999px;
      padding: 0.35rem 0.85rem;
      font-size: 0.8rem;
      color: var(--text-muted);
      cursor: pointer;
      transition: all 0.15s;
    }
    .chip:hover {
      background: rgba(99, 102, 241, 0.2);
      color: var(--text);
      border-color: var(--primary);
    }
  </style>
</head>
<body>
  <header>
    <div class="logo">
      <div class="logo-badge">N</div>
      <span>Nimmy Intelligence</span>
    </div>
    <div class="status-badge">
      <div class="status-dot" id="statusDot"></div>
      <span id="statusText">Disconnected</span>
    </div>
  </header>

  <main>
    <div class="hero-panel">
      <h1>Omniscient Voice & Multimodal AI</h1>
      <p class="subtitle">14 autonomous tools, instant fact verification & natural voice dialogue</p>

      <div class="visualizer-container" id="visualizer">
        <div class="wave-bar"></div>
        <div class="wave-bar"></div>
        <div class="wave-bar"></div>
        <div class="wave-bar"></div>
        <div class="wave-bar"></div>
      </div>

      <div class="controls-row">
        <button class="btn btn-primary" id="connectBtn" onclick="toggleConnect()">
          <span id="connectBtnIcon">⚡</span>
          <span id="connectBtnText">Connect to Nimmy</span>
        </button>
        <button class="btn btn-secondary" id="micBtn" onclick="toggleMic()" style="display: none;">
          <span id="micIcon">🎙️</span>
          <span id="micText">Mute Mic</span>
        </button>
      </div>
    </div>

    <div class="chat-box" id="chatBox">
      <div class="message agent">
        <div class="message-author">Nimmy</div>
        Hey! Ready jab bhi aap ho. Connect button par click karke start karein!
      </div>
    </div>

    <div class="suggestions">
      <div class="chip" onclick="quickSend('Nimmy, kya Great Wall of China space se dikhti hai?')">🔍 Verify Great Wall Fact</div>
      <div class="chip" onclick="quickSend('Nimmy, calculate mean and standard deviation of [12, 18, 25, 30, 45]')">📊 Calculate Statistics</div>
      <div class="chip" onclick="quickSend('Nimmy, tell me a quick suspense audio story in Hindi')">🎙️ Tell a Story</div>
    </div>

    <div class="input-bar">
      <input type="text" id="textInput" placeholder="Type a message or question for Nimmy..." onkeydown="if(event.key==='Enter') sendText()">
      <button class="btn btn-primary" style="padding: 0.5rem 1.25rem;" onclick="sendText()">Send</button>
    </div>
  </main>

  <script>
    let room = null;
    let isConnected = false;
    let isMicMuted = false;

    async function toggleConnect() {
      if (isConnected) {
        disconnect();
      } else {
        await connect();
      }
    }

    async function connect() {
      const connectBtn = document.getElementById('connectBtn');
      const connectBtnText = document.getElementById('connectBtnText');
      const statusDot = document.getElementById('statusDot');
      const statusText = document.getElementById('statusText');
      const micBtn = document.getElementById('micBtn');

      connectBtn.disabled = true;
      connectBtnText.textContent = "Connecting...";

      try {
        // Fetch LiveKit access token from local token server
        const res = await fetch('/api/token');
        if (!res.ok) throw new Error('Token generation failed');
        const data = await res.json();

        room = new LivekitClient.Room({
          adaptiveStream: true,
          dynacast: true,
        });

        // Listen for audio track subscriptions (Nimmy speaking)
        room.on(LivekitClient.RoomEvent.TrackSubscribed, (track, publication, participant) => {
          if (track.kind === LivekitClient.Track.Kind.Audio) {
            const el = track.attach();
            el.id = 'nimmy-audio-stream';
            document.body.appendChild(el);
            document.getElementById('visualizer').classList.add('speaking');
          }
        });

        room.on(LivekitClient.RoomEvent.TrackUnsubscribed, (track) => {
          track.detach();
          document.getElementById('visualizer').classList.remove('speaking');
        });

        // Connect room
        await room.connect(data.serverUrl, data.token);

        // Try microphone; gracefully handle if no mic hardware exists
        try {
          await room.localParticipant.setMicrophoneEnabled(true);
          micBtn.style.display = 'inline-flex';
        } catch (deviceErr) {
          console.warn("Physical microphone not detected or access denied. Audio listening & text mode active.", deviceErr);
          micBtn.style.display = 'none';
          appendMessage('Nimmy', 'Connected! Physical microphone detect nahi hua, par aap text type karke baat kar sakte ho aur main audio mein jawab doongi.');
        }

        isConnected = true;
        connectBtn.disabled = false;
        connectBtn.classList.remove('btn-primary');
        connectBtn.classList.add('btn-danger');
        connectBtnText.textContent = "Disconnect";
        statusDot.classList.add('connected');
        statusText.textContent = "Connected to Nimmy";

      } catch (err) {
        console.error("Connection failed:", err);
        alert("Connection failed: " + err.message);
        disconnect();
      }
    }

    function disconnect() {
      if (room) {
        try { room.disconnect(); } catch (e) {}
        room = null;
      }
      isConnected = false;
      const connectBtn = document.getElementById('connectBtn');
      const connectBtnText = document.getElementById('connectBtnText');
      const statusDot = document.getElementById('statusDot');
      const statusText = document.getElementById('statusText');
      const micBtn = document.getElementById('micBtn');

      connectBtn.disabled = false;
      connectBtn.classList.remove('btn-danger');
      connectBtn.classList.add('btn-primary');
      connectBtnText.textContent = "Connect to Nimmy";
      statusDot.classList.remove('connected');
      statusText.textContent = "Disconnected";
      micBtn.style.display = 'none';
      document.getElementById('visualizer').classList.remove('speaking');
    }

    async function toggleMic() {
      if (!room || !room.localParticipant) return;
      isMicMuted = !isMicMuted;
      await room.localParticipant.setMicrophoneEnabled(!isMicMuted);
      const micText = document.getElementById('micText');
      const micBtn = document.getElementById('micBtn');
      if (isMicMuted) {
        micText.textContent = "Unmute Mic";
        micBtn.classList.add('muted');
      } else {
        micText.textContent = "Mute Mic";
        micBtn.classList.remove('muted');
      }
    }

    async function sendText() {
      const input = document.getElementById('textInput');
      const text = input.value.trim();
      if (!text) return;
      input.value = '';

      appendMessage('You', text);

      if (!isConnected || !room) {
        appendMessage('Nimmy', 'Please click "Connect to Nimmy" first taaki live session active ho sake.');
        return;
      }

      try {
        // Send chat message via LiveKit
        if (room.localParticipant.sendChatMessage) {
          await room.localParticipant.sendChatMessage(text);
        } else {
          const encoder = new TextEncoder();
          await room.localParticipant.publishData(encoder.encode(text), { reliable: true });
        }
      } catch (e) {
        console.error("Failed to send message:", e);
      }
    }

    function quickSend(prompt) {
      document.getElementById('textInput').value = prompt;
      sendText();
    }

    function appendMessage(sender, text) {
      const box = document.getElementById('chatBox');
      const msg = document.createElement('div');
      msg.className = 'message ' + (sender === 'You' ? 'user' : 'agent');
      msg.innerHTML = '<div class="message-author">' + sender + '</div>' + text;
      box.appendChild(msg);
      box.scrollTop = box.scrollHeight;
    }
  </script>
</body>
</html>
"""

async def index(request):
    return web.Response(text=HTML_PAGE, content_type="text/html")

async def get_token(request):
    room_name = request.query.get("room", f"nimmy-{uuid.uuid4().hex[:6]}")
    identity = f"user-{uuid.uuid4().hex[:4]}"

    # Generate LiveKit Token
    token = (
        api.AccessToken(LIVEKIT_API_KEY, LIVEKIT_API_SECRET)
        .with_identity(identity)
        .with_name("Web User")
        .with_grants(api.VideoGrants(room_join=True, room=room_name))
        .to_jwt()
    )

    # Automatically dispatch Nimmy into the room
    try:
        livekit_api = api.LiveKitAPI(LIVEKIT_URL, LIVEKIT_API_KEY, LIVEKIT_API_SECRET)
        await livekit_api.agent_dispatch.create_dispatch(
            api.CreateAgentDispatchRequest(
                room=room_name,
                agent_name="nimmy",
            )
        )
        await livekit_api.aclose()
        logger.info(f"Dispatched Nimmy to room: {room_name}")
    except Exception as e:
        logger.warning(f"Agent dispatch notice: {e}")

    return web.json_response({
        "serverUrl": LIVEKIT_URL,
        "roomName": room_name,
        "token": token,
    })

async def status(request):
    core_stats = {}
    try:
        from src.core import get_nimmy_core
        core_stats = get_nimmy_core().get_stats()
    except Exception as e:
        logger.warning(f"Could not load core stats: {e}")

    return web.json_response({
        "agent": "nimmy",
        "status": "online",
        "livekit_url": LIVEKIT_URL,
        "nimmy_core": core_stats,
    })

async def export_backup(request):
    try:
        from src.core import get_nimmy_core
        zip_path = get_nimmy_core().export_all_data()
        return web.FileResponse(
            path=zip_path,
            headers={"Content-Disposition": f'attachment; filename="{zip_path.name}"'},
        )
    except Exception as e:
        return web.json_response({"error": str(e)}, status=500)

def create_app():
    app = web.Application()
    app.router.add_get("/", index)
    app.router.add_get("/api/token", get_token)
    app.router.add_get("/api/status", status)
    app.router.add_get("/api/export", export_backup)
    return app

if __name__ == "__main__":
    port = int(os.getenv("PORT", 8080))
    print(f"🚀 Nimmy Web Playground starting at: http://localhost:{port}")
    web.run_app(create_app(), host="0.0.0.0", port=port)
