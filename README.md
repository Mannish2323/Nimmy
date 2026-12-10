# Nimmy

**Nimmy** is an omniscient, real-time multimodal AI assistant powered by LiveKit, Gemini, Playwright, and a persistent SQLite self-improving memory core — spanning PC automation, a Web Playground, and a native Android voice/action client.

## Architecture

- **`core.py` / `nimmy_core.py` / `src/core.py`** — `NimmyCore` SQLite engine (`data/nimmy.db`) managing persistent knowledge, scheduled tasks, error ledger, dynamic learned rules (`rules.json`), and ZIP/JSON exports.
- **`nimmy_llm_brain.py`** — `NimmyBrain` structured Gemini command planner with regex fallback.
- **`nimmy_server.py` / `api.py`** — REST API (`http://localhost:8081`) secured via `X-Nimmy-Token` (`NIMMY_API_TOKEN`), providing `/health`, `/livekit/token`, `/command`, `/tasks/due`, `/tasks/{id}/complete`, `/mistake`, `/pause`, and `/export/latest`.
- **`pc_agent.py`** — Safe desktop automation executor and background due-task watcher (`open_app`, `open_url`, `run_safe_cmd`, `reminder`) with a Safe Mode kill-switch.
- **`src/agent.py`** — LiveKit voice & vision agent worker (`agent_name="nimmy"`) with web verification, math/code execution, Playwright browser control, PC tools, and Android data-channel dispatch (`nimmy_android_action`).
- **`src/web.py`** — Lightweight web playground & LiveKit token server (`http://localhost:8080`).
- **`android/`** — Native Kotlin Android LiveKit client (`com.nimmy.android`) supporting voice dialogue, WorkManager task reminders (`NimmyTaskWorker`), WhatsApp sharing, phone dialing, and mobile URL opening.

## Quick Start

1. Configure credentials in `.env.local` (`LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`, `GEMINI_API_KEY`, and optionally `NIMMY_API_TOKEN`).
2. Install dependencies with `uv sync` and start all services:
   ```bash
   python run.py
   ```
3. Run the FastAPI integration tests:
   ```bash
   .venv/bin/python test_api.py
   ```

See [android/README.md](android/README.md) for Android client setup.
