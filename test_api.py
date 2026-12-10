"""
FastAPI Integration Test for nimmy_server.py (v0.4)
Spins up uvicorn test server with FastAPI app and tests all routes.
"""

from datetime import datetime
import json
import os
import threading
import time

import aiohttp
import uvicorn

os.environ.setdefault("NIMMY_API_TOKEN", "nimmy-local-secret-change-me")
TEST_TOKEN = "nimmy-local-secret-change-me"
TEST_PORT = 18083

from nimmy_core import get_nimmy_core
import nimmy_server

HEADERS = {"X-Nimmy-Token": TEST_TOKEN, "Content-Type": "application/json"}
BASE = f"http://127.0.0.1:{TEST_PORT}"

PASSED = []
FAILED = []


async def run_tests():
    timeout = aiohttp.ClientTimeout(total=5)
    core = get_nimmy_core()

    async with aiohttp.ClientSession(timeout=timeout) as s:

        async def chk(label, method, path, body=None, exp_key=None, exp_status=200):
            url = BASE + path
            try:
                resp = await getattr(s, method)(url, headers=HEADERS, json=body)
                data = await resp.json(content_type=None)
                ok = resp.status == exp_status
                if exp_key:
                    ok = ok and exp_key in data
                result = "PASS" if ok else "FAIL"
                (PASSED if ok else FAILED).append(label)
                print(f"  [{result}] {label} → {resp.status} | {list(data.keys()) if isinstance(data, dict) else data}")
                return data
            except Exception as exc:
                FAILED.append(label)
                print(f"  [FAIL] {label} → Exception: {exc}")
                return None

        # 1. Auth check
        async with s.get(BASE + "/health", headers={"X-Nimmy-Token": "wrong"}) as r:
            assert r.status == 401, "Expected 401 on wrong token"
            PASSED.append("401 reject bad token")
            print("  [PASS] 401 reject bad token")

        # 2. Health check
        await chk("GET /health", "get", "/health", exp_key="ok")

        # 2b. LiveKit Token generation check
        await chk("GET /livekit/token", "get", "/livekit/token", exp_key="token")

        # 3. Create a due task directly in SQLite
        now_str = datetime.now().isoformat(timespec="seconds")
        tid_due = core.add_task(
            title="FastAPI Due Task Test",
            action_type="reminder",
            payload={"note": "Test meeting reminder", "priority": "high"},
            run_at=now_str,
        )

        # 4. GET /tasks/due
        due_data = await chk("GET /tasks/due", "get", "/tasks/due", exp_key="tasks")
        if due_data and "tasks" in due_data:
            matching = [t for t in due_data["tasks"] if t["id"] == tid_due]
            if matching and isinstance(matching[0].get("payload"), dict) and matching[0]["payload"].get("note") == "Test meeting reminder":
                PASSED.append("GET /tasks/due parsed payload")
                print("  [PASS] GET /tasks/due parsed payload successfully into dict")
            else:
                FAILED.append("GET /tasks/due parsed payload")
                print("  [FAIL] GET /tasks/due payload is not properly parsed")

        # 5. POST /tasks/{task_id}/complete (Success)
        await chk(
            f"POST /tasks/{tid_due}/complete (success)",
            "post",
            f"/tasks/{tid_due}/complete",
            body={"status": "completed"},
            exp_key="status",
        )

        # 6. Create another task and test failure + automatic error learning
        tid_fail = core.add_task(
            title="Failing Task For Learning",
            action_type="bluetooth_sync",
            payload={"device": "Headset"},
            run_at=now_str,
        )
        fail_res = await chk(
            f"POST /tasks/{tid_fail}/complete (failed with reason)",
            "post",
            f"/tasks/{tid_fail}/complete",
            body={"status": "failed", "error_reason": "Device out of range"},
            exp_key="learned",
        )
        if fail_res and fail_res.get("learned") and fail_res["learned"].get("rule_id"):
            PASSED.append("Auto-learn rule on task failure")
            print(f"  [PASS] Auto-learn rule created: Rule #{fail_res['learned']['rule_id']}")
        else:
            FAILED.append("Auto-learn rule on task failure")
            print("  [FAIL] No rule learned on failure")

        # 7. 404 test on invalid task_id
        await chk("POST /tasks/999999/complete (404)", "post", "/tasks/999999/complete", body={"status": "completed"}, exp_status=404)

        # 8. Command through NimmyBrain
        await chk("POST /command (stats query)", "post", "/command", body={"text": "status batao"}, exp_key="reply")
        await chk("POST /command (reminder)", "post", "/command", body={"text": "5 minute baad test schedule", "execute_now": True}, exp_key="reply")

        # 9. Mistake logging
        await chk(
            "POST /mistake",
            "post",
            "/mistake",
            body={"context": "fastapi_test", "mistake": "Unchecked param", "root_cause": "Missing validator", "fix_rule": "Validate inputs before routing", "scope": "validation"},
            exp_key="learned",
        )

        # 10. Pause / Kill-switch
        await chk("POST /pause ON", "post", "/pause", body={"paused": True}, exp_key="paused")
        await chk("POST /pause OFF", "post", "/pause", body={"paused": False}, exp_key="paused")

        # 11. Export backup (binary ZIP)
        async with s.get(BASE + "/export/latest", headers=HEADERS) as r:
            ct = r.headers.get("Content-Type", "")
            ok = r.status == 200 and "zip" in ct
            lbl = "GET /export/latest (binary ZIP)"
            (PASSED if ok else FAILED).append(lbl)
            print(f"  {'[PASS]' if ok else '[FAIL]'} {lbl} → status={r.status} content-type={ct!r}")

        # 12. Swagger UI documentation check
        async with s.get(BASE + "/docs") as r:
            ok = r.status == 200
            lbl = "GET /docs (FastAPI Swagger UI)"
            (PASSED if ok else FAILED).append(lbl)
            print(f"  {'[PASS]' if ok else '[FAIL]'} {lbl} → status={r.status}")


def start_uvicorn():
    config = uvicorn.Config(
        app=nimmy_server.app,
        host="127.0.0.1",
        port=TEST_PORT,
        log_level="error",
    )
    server = uvicorn.Server(config)
    server.run()


if __name__ == "__main__":
    t = threading.Thread(target=start_uvicorn, daemon=True)
    t.start()
    time.sleep(0.5)

    import asyncio
    asyncio.run(run_tests())

    print(f"\n{'='*50}")
    print(f"RESULTS: {len(PASSED)} passed, {len(FAILED)} failed")
    if FAILED:
        print("FAILED tests:", FAILED)
    print("=" * 50)
    exit(1 if FAILED else 0)
