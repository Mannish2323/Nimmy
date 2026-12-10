from datetime import datetime
import json
from pathlib import Path
import sqlite3
import zipfile
from typing import Optional, Union

BASE_DIR = Path(__file__).resolve().parent
DATA_DIR = BASE_DIR / "data"
EXPORT_DIR = DATA_DIR / "exports"
DB_PATH = DATA_DIR / "nimmy.db"
RULES_FILE = BASE_DIR / "rules.json"


class NimmyCore:

    def __init__(self, db_path: Path = DB_PATH):
        DATA_DIR.mkdir(parents=True, exist_ok=True)
        EXPORT_DIR.mkdir(parents=True, exist_ok=True)
        self.db_path = db_path
        self.conn = sqlite3.connect(self.db_path, check_same_thread=False)
        self.conn.row_factory = sqlite3.Row
        # Enable WAL mode for safe concurrent access across worker and web threads
        self.conn.execute("PRAGMA journal_mode=WAL;")
        self.conn.execute("PRAGMA synchronous=NORMAL;")
        self._init_db()
        self._init_rules_file()
        self._sync_rules_json()

    def _now(self) -> str:
        return datetime.now().isoformat(timespec="seconds")

    def _init_db(self):
        with self.conn:
            # 1. Knowledge & structured data items
            self.conn.execute("""
                CREATE TABLE IF NOT EXISTS knowledge (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    category TEXT NOT NULL,
                    title TEXT NOT NULL,
                    content TEXT NOT NULL,
                    tags TEXT DEFAULT '',
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                )
            """)

            # 2. Tasks & scheduled actions
            self.conn.execute("""
                CREATE TABLE IF NOT EXISTS tasks (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    title TEXT NOT NULL,
                    action_type TEXT NOT NULL,
                    payload_json TEXT NOT NULL,
                    run_at TEXT,
                    status TEXT NOT NULL DEFAULT 'pending',
                    created_at TEXT NOT NULL,
                    completed_at TEXT
                )
            """)

            # 3. Galtiyon ki list (Error Ledger)
            self.conn.execute("""
                CREATE TABLE IF NOT EXISTS errors (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    context TEXT NOT NULL,
                    mistake TEXT NOT NULL,
                    root_cause TEXT NOT NULL,
                    fix_rule TEXT NOT NULL,
                    hit_count INTEGER NOT NULL DEFAULT 1,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                )
            """)

            # 4. Learned Rules / Self-reprogram config
            self.conn.execute("""
                CREATE TABLE IF NOT EXISTS rules (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    scope TEXT NOT NULL,
                    rule_text TEXT NOT NULL,
                    active INTEGER NOT NULL DEFAULT 1,
                    source_error_id INTEGER,
                    created_at TEXT NOT NULL
                )
            """)

    def _init_rules_file(self):
        if not RULES_FILE.exists():
            default_rules = {
                "owner": "Manish",
                "mode": "full_access_local_first",
                "require_confirmation_for": [
                    "delete_data",
                    "system_shutdown",
                    "external_payment",
                ],
                "updated_at": self._now(),
                "learned_rules": [],
            }
            RULES_FILE.write_text(
                json.dumps(default_rules, indent=2, ensure_ascii=False),
                encoding="utf-8",
            )

    def _sync_rules_json(self):
        active_rules = [
            dict(r)
            for r in self.conn.execute(
                "SELECT id, scope, rule_text, source_error_id, created_at FROM rules WHERE active = 1 ORDER BY id"
            ).fetchall()
        ]
        current = {}
        if RULES_FILE.exists():
            try:
                current = json.loads(RULES_FILE.read_text(encoding="utf-8"))
            except Exception:
                current = {}
        current["learned_rules"] = active_rules
        current["updated_at"] = self._now()
        RULES_FILE.write_text(
            json.dumps(current, indent=2, ensure_ascii=False), encoding="utf-8"
        )

    # --- Data Save & Reorganization ---
    def save_knowledge(
        self, category: str, title: str, content: str, tags: str = ""
    ) -> int:
        now = self._now()
        with self.conn:
            cur = self.conn.execute(
                """
                INSERT INTO knowledge (category, title, content, tags, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (category.strip(), title.strip(), content.strip(), tags.strip(), now, now),
            )
        return cur.lastrowid

    def reorganize_item(
        self, item_id: int, new_category: str, new_tags: str = ""
    ):
        now = self._now()
        with self.conn:
            self.conn.execute(
                """
                UPDATE knowledge
                SET category = ?, tags = ?, updated_at = ?
                WHERE id = ?
                """,
                (new_category.strip(), new_tags.strip(), now, item_id),
            )

    def search_knowledge(self, query: str) -> list[dict]:
        like = f"%{query.strip()}%"
        rows = self.conn.execute(
            """
            SELECT * FROM knowledge
            WHERE title LIKE ? OR content LIKE ? OR tags LIKE ? OR category LIKE ?
            ORDER BY updated_at DESC
            """,
            (like, like, like, like),
        ).fetchall()
        return [dict(r) for r in rows]

    def delete_knowledge(self, item_id: int) -> bool:
        with self.conn:
            cur = self.conn.execute("DELETE FROM knowledge WHERE id = ?", (item_id,))
            return cur.rowcount > 0

    # --- Tasks ---
    def add_task(
        self,
        title: str,
        action_type: str,
        payload: Union[dict, str],
        run_at: Optional[str] = None,
    ) -> int:
        now = self._now()
        if isinstance(payload, str):
            try:
                payload_json = json.dumps(json.loads(payload), ensure_ascii=False)
            except Exception:
                payload_json = json.dumps({"note": payload}, ensure_ascii=False)
        else:
            payload_json = json.dumps(payload, ensure_ascii=False)

        with self.conn:
            cur = self.conn.execute(
                """
                INSERT INTO tasks (title, action_type, payload_json, run_at, status, created_at)
                VALUES (?, ?, ?, ?, 'pending', ?)
                """,
                (
                    title.strip(),
                    action_type.strip(),
                    payload_json,
                    run_at,
                    now,
                ),
            )
        return cur.lastrowid

    def mark_task_done(self, task_id: int, status: str = "completed"):
        now = self._now()
        with self.conn:
            self.conn.execute(
                """
                UPDATE tasks SET status = ?, completed_at = ? WHERE id = ?
                """,
                (status, now, task_id),
            )

    def list_tasks(self, status: Optional[str] = None, limit: int = 50) -> list[dict]:
        if status:
            rows = self.conn.execute(
                "SELECT * FROM tasks WHERE status = ? ORDER BY id DESC LIMIT ?",
                (status, limit),
            ).fetchall()
        else:
            rows = self.conn.execute(
                "SELECT * FROM tasks ORDER BY id DESC LIMIT ?",
                (limit,),
            ).fetchall()
        return [dict(r) for r in rows]

    # --- Galti List & Self-Improvement ---
    def log_mistake_and_learn(
        self, context: str, mistake: str, root_cause: str, fix_rule: str, scope: str = "general"
    ) -> dict:
        now = self._now()
        existing = self.conn.execute(
            "SELECT * FROM errors WHERE mistake = ? AND context = ?",
            (mistake.strip(), context.strip()),
        ).fetchone()

        with self.conn:
            if existing:
                new_count = existing["hit_count"] + 1
                error_id = existing["id"]
                self.conn.execute(
                    """
                    UPDATE errors
                    SET hit_count = ?, root_cause = ?, fix_rule = ?, updated_at = ?
                    WHERE id = ?
                    """,
                    (new_count, root_cause.strip(), fix_rule.strip(), now, error_id),
                )
            else:
                cur = self.conn.execute(
                    """
                    INSERT INTO errors (context, mistake, root_cause, fix_rule, hit_count, created_at, updated_at)
                    VALUES (?, ?, ?, ?, 1, ?, ?)
                    """,
                    (
                        context.strip(),
                        mistake.strip(),
                        root_cause.strip(),
                        fix_rule.strip(),
                        now,
                        now,
                    ),
                )
                error_id = cur.lastrowid

            # Rule update karo agar same rule pehle se active nahi hai
            existing_rule = self.conn.execute(
                "SELECT id FROM rules WHERE rule_text = ? AND active = 1",
                (fix_rule.strip(),),
            ).fetchone()
            rule_id = existing_rule["id"] if existing_rule else None

            if not existing_rule:
                r_cur = self.conn.execute(
                    """
                    INSERT INTO rules (scope, rule_text, active, source_error_id, created_at)
                    VALUES (?, ?, 1, ?, ?)
                    """,
                    (scope.strip(), fix_rule.strip(), error_id, now),
                )
                rule_id = r_cur.lastrowid

        self._sync_rules_json()
        return {"error_id": error_id, "rule_id": rule_id}

    def list_mistakes(self) -> list[dict]:
        rows = self.conn.execute(
            "SELECT * FROM errors ORDER BY hit_count DESC, updated_at DESC"
        ).fetchall()
        return [dict(r) for r in rows]

    def list_rules(self, active_only: bool = True) -> list[dict]:
        query = "SELECT * FROM rules"
        if active_only:
            query += " WHERE active = 1"
        query += " ORDER BY id ASC"
        rows = self.conn.execute(query).fetchall()
        return [dict(r) for r in rows]

    def get_learned_rules_summary(self) -> str:
        """Returns a formatted summary of active learned rules for injection into prompts."""
        rules = self.list_rules(active_only=True)
        if not rules:
            return "No learned rules yet."
        lines = [f"- [{r['scope']}] {r['rule_text']}" for r in rules]
        return "\n".join(lines)

    # --- Basic Stats ---
    def get_stats(self) -> dict:
        k_count = self.conn.execute("SELECT COUNT(*) FROM knowledge").fetchone()[0]
        t_total = self.conn.execute("SELECT COUNT(*) FROM tasks").fetchone()[0]
        t_done = self.conn.execute(
            "SELECT COUNT(*) FROM tasks WHERE status = 'completed'"
        ).fetchone()[0]
        e_count = self.conn.execute("SELECT COUNT(*) FROM errors").fetchone()[0]
        r_count = self.conn.execute(
            "SELECT COUNT(*) FROM rules WHERE active = 1"
        ).fetchone()[0]
        success_rate = round((t_done / t_total) * 100, 1) if t_total else 100.0

        return {
            "knowledge_items": k_count,
            "tasks_total": t_total,
            "tasks_completed": t_done,
            "task_success_rate_pct": success_rate,
            "logged_mistakes": e_count,
            "active_learned_rules": r_count,
            "db_size_bytes": self.db_path.stat().st_size if self.db_path.exists() else 0,
        }

    # --- Data Download / Export ---
    def export_all_data(self) -> Path:
        stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
        json_path = EXPORT_DIR / f"nimmy_backup_{stamp}.json"
        zip_path = EXPORT_DIR / f"nimmy_backup_{stamp}.zip"

        dump = {
            "exported_at": self._now(),
            "stats": self.get_stats(),
            "knowledge": [
                dict(r)
                for r in self.conn.execute("SELECT * FROM knowledge").fetchall()
            ],
            "tasks": [
                dict(r) for r in self.conn.execute("SELECT * FROM tasks").fetchall()
            ],
            "errors": [
                dict(r) for r in self.conn.execute("SELECT * FROM errors").fetchall()
            ],
            "rules": [
                dict(r) for r in self.conn.execute("SELECT * FROM rules").fetchall()
            ],
        }
        json_path.write_text(
            json.dumps(dump, indent=2, ensure_ascii=False), encoding="utf-8"
        )

        with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as zf:
            zf.write(json_path, arcname=json_path.name)
            if RULES_FILE.exists():
                zf.write(RULES_FILE, arcname="rules.json")

        return zip_path

    def close(self):
        self.conn.close()


_default_core: Optional[NimmyCore] = None


def get_nimmy_core() -> NimmyCore:
    """Returns a shared NimmyCore instance."""
    global _default_core
    if _default_core is None:
        _default_core = NimmyCore()
    return _default_core


if __name__ == "__main__":
    nimmy = NimmyCore()

    # Sample data save & reorganize
    kid = nimmy.save_knowledge(
        category="ideas",
        title="Nimmy Assistant",
        content="Android + PC voice control, task scheduler, and self-improving rules.",
        tags="nimmy,voice,pc",
    )
    nimmy.reorganize_item(kid, new_category="projects/nimmy", new_tags="nimmy,core,active")

    # Sample mistake log -> auto rule update
    nimmy.log_mistake_and_learn(
        context="scheduled_message",
        mistake="Wrong recipient matched",
        root_cause="Partial first-name match without checking full name",
        fix_rule="Always confirm full contact name before scheduling an outbound message.",
        scope="messaging",
    )

    # Sample task
    tid = nimmy.add_task(
        title="Evening reminder test",
        action_type="reminder",
        payload={"note": "Check Nimmy build"},
        run_at="2026-11-19T18:00:00",
    )
    nimmy.mark_task_done(tid, "completed")

    print("Stats:", json.dumps(nimmy.get_stats(), indent=2))
    print("Mistakes:", json.dumps(nimmy.list_mistakes(), indent=2, ensure_ascii=False))
    zip_file = nimmy.export_all_data()
    print("Exported ZIP:", zip_file)
    nimmy.close()
