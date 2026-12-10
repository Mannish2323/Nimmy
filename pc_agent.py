from datetime import datetime
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time
import webbrowser
from typing import Optional

from nimmy_core import NimmyCore, get_nimmy_core

LOG_DIR = Path(__file__).resolve().parent / "logs"
ACTION_LOG = LOG_DIR / "actions.log"

IS_WINDOWS = sys.platform == "win32"

# Sirf approved apps & safe actions allow rahenge (security ke liye)
# Cross-platform support for Windows and Linux environments
if IS_WINDOWS:
    ALLOWED_APPS = {
        "notepad": "notepad.exe",
        "calc": "calc.exe",
        "explorer": "explorer.exe",
        "vscode": "code",
    }

    ALLOWED_COMMANDS = {
        "list_dir": ["cmd", "/c", "dir"],
        "ip_config": ["ipconfig"],
    }
else:
    # Linux Mint / Ubuntu / Debian detection with clean fallbacks
    ALLOWED_APPS = {
        "notepad": shutil.which("xed") or shutil.which("gedit") or shutil.which("nano") or "notepad.exe",
        "calc": shutil.which("gnome-calculator") or shutil.which("kcalc") or shutil.which("calc") or "calc.exe",
        "explorer": shutil.which("nemo") or shutil.which("nautilus") or shutil.which("xdg-open") or "explorer.exe",
        "vscode": shutil.which("code") or shutil.which("code-oss") or "code",
    }

    ALLOWED_COMMANDS = {
        "list_dir": ["ls", "-la"],
        "ip_config": ["ip", "addr"] if shutil.which("ip") else ["hostname", "-I"],
    }


class PCAgent:

    def __init__(self, core: NimmyCore):
        LOG_DIR.mkdir(parents=True, exist_ok=True)
        self.core = core
        self.paused = False  # Kill-switch / safe mode

    def _log_action(self, action_type: str, details: str, status: str):
        ts = datetime.now().isoformat(timespec="seconds")
        line = f"[{ts}] [{status.upper()}] {action_type}: {details}\n"
        with ACTION_LOG.open("a", encoding="utf-8") as f:
            f.write(line)

    def set_paused(self, paused: bool):
        self.paused = paused
        self._log_action("kill_switch", f"paused={paused}", "updated")

    def execute_action(self, action_type: str, payload: dict) -> dict:
        if self.paused:
            msg = "Nimmy PC execution is paused (Safe Mode ON)."
            self._log_action(action_type, json.dumps(payload), "blocked_paused")
            return {"ok": False, "error": msg}

        try:
            if action_type == "reminder":
                note = payload.get("note", "")
                self._log_action("reminder", note, "executed")
                return {"ok": True, "output": f"Reminder triggered: {note}"}

            elif action_type == "open_url":
                url = payload.get("url", "").strip()
                if not (url.startswith("https://") or url.startswith("http://")):
                    raise ValueError("Only http/https URLs are allowed.")
                webbrowser.open(url)
                self._log_action("open_url", url, "executed")
                return {"ok": True, "output": f"Opened {url}"}

            elif action_type == "open_app":
                app_key = payload.get("app", "").strip().lower()
                if app_key not in ALLOWED_APPS:
                    raise PermissionError(f"App '{app_key}' is not in ALLOWED_APPS.")
                cmd_target = ALLOWED_APPS[app_key]
                resolved = shutil.which(cmd_target) or cmd_target
                subprocess.Popen([resolved])
                self._log_action("open_app", app_key, "executed")
                return {"ok": True, "output": f"Launched {app_key} ({resolved})"}

            elif action_type == "run_safe_cmd":
                cmd_key = payload.get("cmd", "").strip().lower()
                if cmd_key not in ALLOWED_COMMANDS:
                    raise PermissionError(f"Command '{cmd_key}' is not allowed.")
                res = subprocess.run(
                    ALLOWED_COMMANDS[cmd_key],
                    capture_output=True,
                    text=True,
                    timeout=10,
                )
                output = (res.stdout or res.stderr).strip()[:500]
                self._log_action("run_safe_cmd", cmd_key, "executed")
                return {"ok": True, "output": output}

            else:
                raise ValueError(f"Unknown action_type: {action_type}")

        except Exception as exc:
            err_msg = str(exc)
            self._log_action(action_type, json.dumps(payload), f"failed: {err_msg}")
            # Galti khud record aur rule learn karo
            self.core.log_mistake_and_learn(
                context=f"pc_action:{action_type}",
                mistake=f"Failed to execute {action_type}",
                root_cause=err_msg,
                fix_rule=f"Validate payload and allowlist before running '{action_type}'.",
                scope="pc_executor",
            )
            return {"ok": False, "error": err_msg}

    def run_due_tasks(self) -> int:
        now_iso = datetime.now().isoformat(timespec="seconds")
        rows = self.core.conn.execute(
            """
            SELECT * FROM tasks
            WHERE status = 'pending' AND run_at IS NOT NULL AND run_at <= ?
            ORDER BY run_at ASC
            """,
            (now_iso,),
        ).fetchall()

        count = 0
        for row in rows:
            try:
                payload = json.loads(row["payload_json"])
            except Exception:
                payload = {"note": row["payload_json"]}
            result = self.execute_action(row["action_type"], payload)
            status = "completed" if result.get("ok") else "failed"
            self.core.mark_task_done(row["id"], status=status)
            count += 1
        return count

    def watch_loop(self, poll_seconds: int = 5):
        print("Nimmy PC Agent running... Press Ctrl+C to stop.")
        while True:
            self.run_due_tasks()
            time.sleep(poll_seconds)


_default_pc_agent: Optional[PCAgent] = None


def get_pc_agent() -> PCAgent:
    """Returns a shared PCAgent instance."""
    global _default_pc_agent
    if _default_pc_agent is None:
        _default_pc_agent = PCAgent(get_nimmy_core())
    return _default_pc_agent


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "watch":
        agent = get_pc_agent()
        agent.watch_loop(poll_seconds=5)
    else:
        core = NimmyCore()
        agent = PCAgent(core)

        # Test: turant browser kholna + ek blocked app test (jo galti log karega)
        print("URL Action:", agent.execute_action("open_url", {"url": "https://example.com"}))
        print("Unknown App Action (Expected to fail & log mistake):", agent.execute_action("open_app", {"app": "unknown_app"}))

        # Test: abhi ke time ka scheduled reminder task daal kar run karna
        now_str = datetime.now().isoformat(timespec="seconds")
        core.add_task(
            title="Immediate test reminder",
            action_type="reminder",
            payload={"note": "Nimmy PC scheduler is live!"},
            run_at=now_str,
        )
        due_count = agent.run_due_tasks()
        print(f"Processed {due_count} due tasks.")
        print("Latest stats:", json.dumps(core.get_stats(), indent=2))
        print("Action log path:", ACTION_LOG)
        core.close()
