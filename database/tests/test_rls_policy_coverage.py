"""Static migration coverage guard; PostgreSQL assertions run separately in CI.

This check catches newly introduced unprotected tables, not SQL execution bugs.
Run: python3 -m unittest discover -s database/tests -p 'test_*.py'
"""

from pathlib import Path
import re
import unittest

MIGRATIONS = Path(__file__).resolve().parents[1] / "migrations"


def migration_sql():
    return "\n".join(
        re.sub(r"--[^\n]*", "", path.read_text())
        for path in sorted(MIGRATIONS.glob("*.sql"))
    )


class OwnerPolicyCoverageTests(unittest.TestCase):
    def test_all_created_tables_enable_rls(self):
        sql = migration_sql()
        tables = set(re.findall(r"CREATE TABLE(?: IF NOT EXISTS)? (\w+)", sql, re.I))
        protected = set(re.findall(r"ALTER TABLE (?:public\.)?(\w+) ENABLE ROW LEVEL SECURITY", sql, re.I))
        self.assertGreaterEqual(len(tables), 19)
        self.assertEqual(tables - protected, set(), "New product tables need owner RLS")

    def test_each_table_has_owner_policy(self):
        sql = migration_sql()
        tables = set(re.findall(r"CREATE TABLE(?: IF NOT EXISTS)? (\w+)", sql, re.I))
        policies = re.findall(r"CREATE POLICY \w+ ON (?:public\.)?(\w+)(.*?);", sql, re.I | re.S)
        owned = set()
        for table, body in policies:
            self.assertRegex(body, r"TO authenticated\b")
            if table == "users":
                self.assertIn("auth_id = auth.uid()", body)
                owned.add(table)
            elif "owns_nimmy_user(user_id)" in body:
                owned.add(table)
        self.assertEqual(tables - owned, set(), "Every table needs a verified owner predicate")

    def test_audit_history_has_no_mutating_or_all_policy(self):
        policies = re.findall(r"CREATE POLICY \w+ ON (?:public\.)?(\w+)(.*?);", migration_sql(), re.I | re.S)
        for table, body in policies:
            if table in {"audit_logs", "audit_events"}:
                self.assertNotRegex(body, r"FOR (ALL|UPDATE|DELETE)\b")

    def test_self_referencing_tables_have_nonrecursive_select_policy(self):
        policies = re.findall(r"CREATE POLICY \w+ ON (?:public\.)?(\w+)(.*?);", migration_sql(), re.I | re.S)
        for table in ("tasks", "memory_items"):
            table_policies = [body for name, body in policies if name == table]
            self.assertEqual(len(table_policies), 4)
            self.assertFalse(any(re.search(r"FOR ALL\b", body) for body in table_policies))
            select = next(body for body in table_policies if re.search(r"FOR SELECT\b", body))
            self.assertNotIn("WITH CHECK", select)
            self.assertNotIn("EXISTS", select)


if __name__ == "__main__":
    unittest.main()
