"""Isolated tests: dev auth is explicit, providers are mocked, no live accounts."""

import os

import httpx
import pytest

# The store initializes during import, before fixtures run. Never open the
# repository's default DB (or an operator-provided DB) in this test process.
os.environ["NIMMY_DB_PATH"] = ":memory:"

from app.config import settings
from app.services.storage_store import nimmy_store


def pytest_configure(config):
    config.addinivalue_line(
        "markers", "auth_required: keep production authentication enabled in this test"
    )


@pytest.fixture
def anyio_backend():
    # Match the production Uvicorn event loop. The normal test/CI dependencies
    # do not include Trio; do not silently add an uninstalled second backend.
    return "asyncio"


@pytest.fixture(autouse=True)
def _explicit_test_configuration(monkeypatch, request):
    # A developer's proxy must not affect mocked HTTP transports or require
    # optional SOCKS packages before the transport stub is reached.
    for name in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY"):
        monkeypatch.delenv(name, raising=False)
        monkeypatch.delenv(name.lower(), raising=False)
    # Legacy behavioral tests deliberately use local namespaces. Security tests
    # mark auth_required and separately load untouched defaults where needed.
    monkeypatch.setattr(
        settings, "NIMMY_ALLOW_LOCAL_BRAIN", not bool(request.node.get_closest_marker("auth_required"))
    )
    monkeypatch.setattr(settings, "NIMMY_OWNER_SUBJECTS", ())
    monkeypatch.setattr(settings, "NIMMY_PROPOSAL_TTL_SECONDS", 900)
    from app.main import api_rate_limiter
    api_rate_limiter.reset()  # Isolate scenarios; within-test throttling stays active.
    monkeypatch.setattr(settings, "NIMMY_MCP_ALLOW_PRIVATE_NETWORKS", False)
    monkeypatch.setattr(settings, "NIMMY_LLM_PROVIDER", "auto")
    for name in (
        "GEMINI_API_KEY", "OLLAMA_HOST", "OPENAI_COMPAT_HOST", "OPENAI_COMPAT_API_KEY",
        "SUPABASE_URL", "SUPABASE_KEY", "SUPABASE_ANON_KEY", "JWT_SECRET",
    ):
        monkeypatch.setattr(settings, name, "")

    async def deny_unmocked_network(*_args, **_kwargs):
        raise AssertionError("Tests must mock outbound HTTP; live requests are disabled")

    monkeypatch.setattr(httpx.AsyncClient, "send", deny_unmocked_network)


@pytest.fixture(autouse=True)
def _isolated_test_store(tmp_path):
    nimmy_store.reconfigure(str(tmp_path / "pytest_nimmy.db"))
    yield
