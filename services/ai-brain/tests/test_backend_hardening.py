"""P0 regressions: deny-by-default auth, server MCP policy, and secret-safe logs."""

from __future__ import annotations

import logging
import os
from pathlib import Path
import runpy
import shutil
import socket
import subprocess
from datetime import datetime, timedelta, timezone
from uuid import uuid4

import httpx
import pytest
from fastapi.testclient import TestClient
from jose import jwt

import app.config as config_module
from app.config import settings
from app.main import app
from app.schemas import ChatMessage
from app.services import auth_guard
from app.services.automation import MCPHttpClient
from app.services.llm_engine import LLMEngine, _log_provider_failure
from app.services.security import check_ssrf

# The shared legacy fixture must never silently enable unauthenticated mode here.
pytestmark = pytest.mark.auth_required


@pytest.fixture
def owner_headers(monkeypatch):
    monkeypatch.setattr(settings, "JWT_SECRET", "test-only-owner-secret-not-a-deployment-secret")
    return _token_headers("owner")


def _token_headers(subject):
    token = jwt.encode(
        {
            "sub": subject,
            "exp": datetime.now(timezone.utc) + timedelta(minutes=5),
            "jti": str(uuid4()),
        },
        settings.JWT_SECRET,
        algorithm="HS256",
    )
    return {"Authorization": f"Bearer {token}"}


@pytest.mark.parametrize("path", ["/api/v1/memory", "/api/v1/tasks", "/telemetry"])
@pytest.mark.parametrize("device_id", [None, "copied_owner_device"])
def test_fresh_configuration_requires_authentication(monkeypatch, path, device_id):
    # Execute the config independently of the autouse fixture and deployment .env.
    for name in ("HOST", "NIMMY_ALLOW_LOCAL_BRAIN", "NIMMY_MCP_ALLOW_PRIVATE_NETWORKS"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setattr("dotenv.load_dotenv", lambda *_a, **_k: False)
    defaults = runpy.run_path(config_module.__file__)["Settings"]()
    assert defaults.HOST == "127.0.0.1"
    assert defaults.NIMMY_ALLOW_LOCAL_BRAIN is False
    assert defaults.NIMMY_MCP_ALLOW_PRIVATE_NETWORKS is False
    monkeypatch.setattr(auth_guard, "settings", defaults)

    headers = {"X-Nimmy-Device-Id": device_id} if device_id else {}
    response = TestClient(app).get(path, headers=headers)
    assert response.status_code == 401
    assert response.json()["detail"]["code"] == "authentication_required"


def test_copied_device_id_cannot_read_authenticated_owner_memory(owner_headers):
    assert settings.NIMMY_ALLOW_LOCAL_BRAIN is False
    client = TestClient(app)
    copied_id = {"X-Nimmy-Device-Id": "owner_phone"}
    created = client.post(
        "/api/v1/memory",
        json={"category": "preference", "content": "Owner-only fixture preference"},
        headers={**owner_headers, **copied_id},
    )
    assert created.status_code == 200
    assert created.json()["user_id"] == "owner"
    assert client.get("/api/v1/memory", headers=copied_id).status_code == 401
    other_user = client.get(
        "/api/v1/memory", headers={**_token_headers("other-user"), **copied_id}
    )
    assert other_user.status_code == 200
    assert other_user.json() == []


def test_local_development_requires_explicit_opt_in(monkeypatch):
    client = TestClient(app)
    headers = {"X-Nimmy-Device-Id": "local_dev_only"}
    assert client.get("/telemetry", headers=headers).status_code == 401
    monkeypatch.setattr(settings, "NIMMY_ALLOW_LOCAL_BRAIN", True)
    response = client.get("/telemetry", headers=headers)
    assert response.status_code == 200
    assert response.json()["auth_mode"] == "local"
    assert response.json()["user_scope"] == "local-local_dev_only"


@pytest.mark.parametrize("authorization", ["", "   ", "Basic abc", "Bearer invalid", "Bearer "])
def test_supplied_bad_authorization_never_falls_back_to_dev_mode(monkeypatch, authorization):
    monkeypatch.setattr(settings, "NIMMY_ALLOW_LOCAL_BRAIN", True)
    response = TestClient(app).get(
        "/telemetry",
        headers={"Authorization": authorization, "X-Nimmy-Device-Id": "local_dev_only"},
    )
    assert response.status_code == 401


def test_mcp_caller_cannot_override_disabled_server_policy(monkeypatch, owner_headers):
    def must_not_construct(*_args, **_kwargs):
        pytest.fail("Denied MCP override must be rejected before constructing a client")

    monkeypatch.setattr("app.routers.automations.MCPHttpClient", must_not_construct)
    response = TestClient(app).post(
        "/api/v1/automations/mcp/discover",
        json={"url": "http://192.168.1.20/mcp", "allow_private": True},
        headers=owner_headers,
    )
    assert response.status_code == 403


@pytest.mark.parametrize("url", ["http://192.168.1.20/mcp", "http://[fd12:3456::20]/mcp"])
def test_private_lan_needs_both_server_and_request_opt_in(monkeypatch, owner_headers, url):
    monkeypatch.setattr(settings, "NIMMY_MCP_ALLOW_PRIVATE_NETWORKS", True)

    async def fake_list_tools(self):
        assert self._url == url  # Actual constructor must pass the destination check.
        return []

    monkeypatch.setattr(MCPHttpClient, "list_tools", fake_list_tools)
    client = TestClient(app)
    blocked = client.post(
        "/api/v1/automations/mcp/discover", json={"url": url}, headers=owner_headers
    )
    assert blocked.status_code == 400
    allowed = client.post(
        "/api/v1/automations/mcp/discover",
        json={"url": url, "allow_private": True},
        headers=owner_headers,
    )
    assert allowed.status_code == 200
    assert allowed.json() == {"tools": [], "count": 0}


@pytest.mark.parametrize("url", [
    "http://127.0.0.1/mcp", "http://127.0.0.2/mcp", "http://[::1]/mcp",
    "http://localhost./mcp", "http://tool.localhost/mcp", "http://2130706433/mcp",
    "http://0x7f000001/mcp", "http://[::ffff:127.0.0.1]/mcp",
    "http://169.254.169.254/latest/meta-data", "http://169.254.170.2/mcp",
    "http://100.100.100.200/mcp", "http://[fd00:ec2::254]/latest/meta-data",
    "http://metadata.google.internal./mcp", "http://[::ffff:169.254.169.254]/mcp",
    "http://[64:ff9b::a9fe:a9fe]/mcp", "http://[fe80::1]/mcp",
    "http://0.0.0.0/mcp", "http://224.0.0.1/mcp", "http://192.0.2.1/mcp",
])
def test_private_opt_in_still_denies_sensitive_http_destinations(monkeypatch, owner_headers, url):
    monkeypatch.setattr(settings, "NIMMY_MCP_ALLOW_PRIVATE_NETWORKS", True)

    async def must_not_send(*_args, **_kwargs):
        pytest.fail("Blocked MCP destination must never reach the HTTP transport")

    monkeypatch.setattr(httpx.AsyncClient, "post", must_not_send)
    response = TestClient(app).post(
        "/api/v1/automations/mcp/discover",
        json={"url": url, "allow_private": True},
        headers=owner_headers,
    )
    assert response.status_code == 400


@pytest.mark.parametrize("unsafe_address", ["127.0.0.1", "169.254.169.254", "fd00:ec2::254"])
def test_all_dns_answers_checked_even_with_private_opt_in(monkeypatch, owner_headers, unsafe_address):
    monkeypatch.setattr(settings, "NIMMY_MCP_ALLOW_PRIVATE_NETWORKS", True)
    monkeypatch.setattr(socket, "getaddrinfo", lambda *_a, **_k: [
        (socket.AF_INET, socket.SOCK_STREAM, 6, "", ("93.184.216.34", 0)),
        (socket.AF_INET6 if ":" in unsafe_address else socket.AF_INET,
         socket.SOCK_STREAM, 6, "", (unsafe_address, 0)),
    ])
    response = TestClient(app).post(
        "/api/v1/automations/mcp/discover",
        json={"url": "https://mixed-answer.example/mcp", "allow_private": True},
        headers=owner_headers,
    )
    assert response.status_code == 400


def test_dns_failure_cannot_fail_open_via_legacy_environment(monkeypatch):
    def fail_dns(*_args, **_kwargs):
        raise socket.gaierror("fixture resolution failure")

    monkeypatch.setenv("NIMMY_SSRF_FAIL_OPEN", "true")
    monkeypatch.setattr(socket, "getaddrinfo", fail_dns)
    assert check_ssrf("https://unresolved.example/mcp", allow_private=True) is not None
    monkeypatch.setattr(socket, "getaddrinfo", lambda *_a, **_k: [])
    assert check_ssrf("https://unresolved.example/mcp") is not None


@pytest.mark.parametrize("url", [
    "https://name:password@93.184.216.34/mcp", "http://[::1", "http://93.184.216.34:99999",
    "http://93.184.216.34\\@127.0.0.1/", "http://[fe80::1%25eth0]/", "http://93.184.216.34/\n",
])
def test_malformed_or_credentialed_mcp_urls_fail_closed(url):
    assert check_ssrf(url, allow_private=True) is not None


def test_mcp_http_errors_do_not_echo_credentials(monkeypatch, owner_headers):
    secret = "fixture-mcp-token-must-not-be-echoed"

    async def fail_post(*_args, **_kwargs):
        raise httpx.ConnectError(f"failed URL https://93.184.216.34/mcp?token={secret}")

    monkeypatch.setattr(httpx.AsyncClient, "post", fail_post)
    response = TestClient(app).post(
        "/api/v1/automations/mcp/discover",
        json={"url": "https://93.184.216.34/mcp", "token": secret},
        headers=owner_headers,
    )
    assert response.status_code == 502
    assert secret not in response.text
    assert response.json()["detail"] == "MCP endpoint unreachable."


@pytest.mark.anyio
@pytest.mark.parametrize("provider", ["gemini", "ollama", "openai_compat"])
async def test_actual_provider_failure_paths_omit_secrets(monkeypatch, caplog, capsys, provider):
    secret = "fixture-provider-key-never-log-this"
    private_text = "fixture-private-prompt-never-log-this"
    monkeypatch.setattr(settings, "NIMMY_LLM_PROVIDER", provider)
    monkeypatch.setattr(settings, "GEMINI_MODEL", "gemini-3.5-flash-lite")
    monkeypatch.setattr(settings, "GEMINI_API_KEY", secret if provider == "gemini" else "")
    monkeypatch.setattr(settings, "OLLAMA_HOST", "https://model.example.invalid")
    monkeypatch.setattr(settings, "OPENAI_COMPAT_HOST", "https://model.example.invalid")
    monkeypatch.setattr(settings, "OPENAI_COMPAT_API_KEY", secret)
    requests = []

    async def fail_post(_self, url, **kwargs):
        requests.append(url)
        if provider == "gemini":
            assert "?key=" not in url and secret not in url
            assert kwargs["headers"]["x-goog-api-key"] == secret
        request = httpx.Request("POST", f"https://model.example.invalid?key={secret}")
        response = httpx.Response(401, request=request)
        raise httpx.HTTPStatusError(
            f"Provider rejected {secret}; private body: {private_text}",
            request=request, response=response,
        )

    monkeypatch.setattr(httpx.AsyncClient, "post", fail_post)
    caplog.set_level(logging.WARNING, logger="app.services.llm_engine")
    result = await LLMEngine().generate_response(
        [ChatMessage(role="user", content="hello")], user_id="log-test-owner"
    )
    assert requests
    assert result.metadata["provider"] == "offline_cognitive_engine"
    captured = capsys.readouterr()
    diagnostics = caplog.text + captured.out + captured.err
    assert secret not in diagnostics and private_text not in diagnostics
    assert "HTTPStatusError" in caplog.text and "status=401" in caplog.text
    assert all(record.exc_info is None for record in caplog.records if record.name == "app.services.llm_engine")


def test_unknown_provider_label_cannot_inject_log_content(caplog):
    caplog.set_level(logging.WARNING, logger="app.services.llm_engine")
    _log_provider_failure("private-provider-url-and-key", RuntimeError("private-exception-content"))
    assert "provider=other" in caplog.text
    assert "private-provider" not in caplog.text and "private-exception" not in caplog.text


@pytest.mark.parametrize("override,expected", [(None, "127.0.0.1"), ("192.168.10.20", "192.168.10.20")])
def test_developer_launcher_binds_loopback_unless_explicit_override(tmp_path, override, expected):
    # Invoke the real shell entrypoint, replacing only Python with an argv probe.
    probe = tmp_path / "python3"
    probe.write_text('#!/bin/sh\nprintf "%s\\n" "$@"\n')
    probe.chmod(0o755)
    env = os.environ.copy()
    env["PATH"] = str(tmp_path) + os.pathsep + env.get("PATH", os.defpath)
    env.pop("NIMMY_BRAIN_HOST", None)
    if override:
        env["NIMMY_BRAIN_HOST"] = override
    repo = Path(__file__).resolve().parents[3]
    result = subprocess.run(
        [shutil.which("bash"), str(repo / "scripts/nimmy_tools.sh"), "run-brain"],
        env=env, text=True, capture_output=True, check=True,
    )
    arguments = result.stdout.splitlines()
    assert arguments[arguments.index("--host") + 1] == expected
