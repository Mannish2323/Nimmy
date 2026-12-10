"""
Nimmy All-in-One Launcher
Runs both the LiveKit Agent Worker and the Local Web Playground simultaneously.
"""

import asyncio
import os
import subprocess
import sys
from pathlib import Path

def main():
    root = Path(__file__).parent.resolve()
    python_bin = root / ".venv" / "bin" / "python"
    if not python_bin.exists():
        python_bin = Path(sys.executable)

    print("=" * 60)
    print("🌟 STARTING NIMMY OMNISCIENT INTELLIGENCE SYSTEM")
    print("=" * 60)
    print("1. LiveKit Voice & Multimodal Agent Worker")
    print("2. Nimmy Web Playground & Token Server (http://localhost:8080)")
    print("3. Nimmy PC Background Task Watcher (Scheduler & Desktop Actions)")
    print("4. Nimmy Core REST API (http://localhost:8081)")
    print("=" * 60)

    # Environment check
    env_file = root / ".env.local"
    if not env_file.exists():
        print("⚠️ Warning: .env.local not found. LiveKit Cloud credentials are required.")

    # Start Agent Worker
    agent_proc = subprocess.Popen(
        [str(python_bin), "-m", "src.agent", "dev"],
        cwd=str(root),
    )

    # Start Web Server
    web_proc = subprocess.Popen(
        [str(python_bin), "src/web.py"],
        cwd=str(root),
    )

    # Start Nimmy PC Task Watcher
    pc_proc = subprocess.Popen(
        [str(python_bin), "pc_agent.py", "watch"],
        cwd=str(root),
    )

    # Start Nimmy Core REST API
    api_proc = subprocess.Popen(
        [str(python_bin), "nimmy_server.py"],
        cwd=str(root),
    )

    try:
        agent_proc.wait()
        web_proc.wait()
        pc_proc.wait()
        api_proc.wait()
    except KeyboardInterrupt:
        print("\n🛑 Shutting down Nimmy services...")
        agent_proc.terminate()
        web_proc.terminate()
        pc_proc.terminate()
        api_proc.terminate()
        agent_proc.wait()
        web_proc.wait()
        pc_proc.wait()
        api_proc.wait()
        print("Done.")

if __name__ == "__main__":
    main()
