"""Pytest configuration ensuring tests never pollute repo default SQLite DB."""

import pytest
from app.services.storage_store import nimmy_store


@pytest.fixture(autouse=True)
def _isolated_test_store(tmp_path):
    nimmy_store.reconfigure(str(tmp_path / "pytest_nimmy.db"))
    yield
