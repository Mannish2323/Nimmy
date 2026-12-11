"""Real verifier tests with only the outgoing Supabase request replaced.

Can run without optional AI, JWT or voice packages:
    python -m pytest --noconftest tests/test_supabase_auth.py
Normal CI also includes these tests in the full application suite.
"""

import asyncio
import json

import httpx
import pytest
from fastapi import HTTPException

from app.services import supabase_auth

TOKEN = "fixture-token-must-not-leak"
PUBLIC_KEY = "fixture-public-key-must-not-leak"
URL = "https://fixture.supabase.co"


@pytest.fixture(autouse=True)
def no_live_http(monkeypatch):
    # The standalone run does not load the application's conftest; ignore an
    # operator's proxy so client construction needs no optional SOCKS package.
    for name in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY"):
        monkeypatch.delenv(name, raising=False)
        monkeypatch.delenv(name.lower(), raising=False)

    async def reject_live_http(*_args, **_kwargs):
        pytest.fail("Authentication tests must never use the network")

    monkeypatch.setattr(httpx.AsyncClient, "send", reject_live_http)


def upstream(monkeypatch, response=None, error=None):
    calls = []

    async def get(client, url, **kwargs):
        calls.append(url)
        assert url == URL + "/auth/v1/user"
        assert kwargs["headers"] == {
            "apikey": PUBLIC_KEY,
            "Authorization": "Bearer " + TOKEN,
        }
        assert client.follow_redirects is False
        assert client.timeout.read == supabase_auth.AUTH_TIMEOUT_SECONDS
        if error is not None:
            raise error
        return response

    monkeypatch.setattr(httpx.AsyncClient, "get", get)
    return calls


def verify():
    return asyncio.run(
        supabase_auth.verify_supabase_user(
            TOKEN, supabase_url=URL + "/", public_key=PUBLIC_KEY
        )
    )


def assert_error(status, code):
    with pytest.raises(HTTPException) as raised:
        verify()
    assert raised.value.status_code == status
    assert raised.value.detail["code"] == code
    rendered = json.dumps(raised.value.detail)
    assert TOKEN not in rendered
    assert PUBLIC_KEY not in rendered
    assert URL not in rendered


@pytest.mark.parametrize("anonymous", [None, False])
def test_verified_non_anonymous_subject(monkeypatch, anonymous):
    identity = {"id": "owner-fixture"}
    if anonymous is not None:
        identity["is_anonymous"] = anonymous
    calls = upstream(monkeypatch, httpx.Response(200, json=identity))
    assert verify() == "owner-fixture"
    assert len(calls) == 1


@pytest.mark.parametrize("status", [401, 403])
def test_rejected_credentials_require_sign_in(monkeypatch, status):
    upstream(monkeypatch, httpx.Response(status, text=TOKEN))
    assert_error(401, "invalid_access_token")


@pytest.mark.parametrize("status", [204, 301, 302, 307, 400, 404, 429, 500, 502, 503])
def test_upstream_errors_and_redirects_are_outages(monkeypatch, status):
    calls = upstream(
        monkeypatch,
        httpx.Response(status, text=TOKEN, headers={"location": "https://other.invalid"}),
    )
    assert_error(503, "auth_unreachable")
    assert len(calls) == 1


@pytest.mark.parametrize(
    "identity",
    [None, [], "user", 1, True, {}, {"id": None}, {"id": 123}, {"id": ""},
     {"id": "   "}, {"id": "owner\n"}, {"id": "x" * 129},
     {"id": "owner", "is_anonymous": "false"},
     {"id": "owner", "is_anonymous": None},
     {"id": "owner", "is_anonymous": 0}],
)
def test_malformed_identity_fails_closed(monkeypatch, identity):
    upstream(monkeypatch, httpx.Response(200, content=json.dumps(identity)))
    assert_error(502, "auth_bad_response")


def test_invalid_json_fails_closed(monkeypatch):
    upstream(monkeypatch, httpx.Response(200, text=TOKEN))
    assert_error(502, "auth_bad_response")


def test_anonymous_user_never_becomes_authenticated_owner(monkeypatch):
    upstream(monkeypatch, httpx.Response(200, json={"id": "owner", "is_anonymous": True}))
    assert_error(403, "anonymous_not_allowed")


@pytest.mark.parametrize("failure", [httpx.ConnectError, httpx.ReadTimeout, httpx.RemoteProtocolError, httpx.InvalidURL])
def test_transport_failures_are_sanitized_outages(monkeypatch, failure):
    upstream(monkeypatch, error=failure(URL + "?token=" + TOKEN))
    assert_error(503, "auth_unreachable")


def test_total_auth_deadline_is_bounded(monkeypatch):
    async def wait_forever(*_args, **_kwargs):
        await asyncio.Event().wait()

    monkeypatch.setattr(httpx.AsyncClient, "get", wait_forever)
    monkeypatch.setattr(supabase_auth, "AUTH_TIMEOUT_SECONDS", 0.001)
    assert_error(503, "auth_unreachable")


def test_cancellation_is_not_mislabeled_as_auth_failure(monkeypatch):
    upstream(monkeypatch, error=asyncio.CancelledError())
    with pytest.raises(asyncio.CancelledError):
        verify()
