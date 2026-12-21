"""Gateway route/security tests. Only outbound Supabase/Gemini HTTP is mocked."""
import asyncio
import base64
import json

import httpx
import pytest
from fastapi.testclient import TestClient

import app as gateway

client = TestClient(gateway.app)
BODY = {
    "messages": [{"role": "user", "content": "Hi Nimmy"}],
    "session_id": "test-session",
}
AUTH = {"Authorization": "Bearer valid-token"}
DEFAULT_IDENTITY = {"id": "owner-1", "is_anonymous": False}
DEFAULT_MODEL = {"candidates": [{"content": {"parts": [{"text": "Namaste!"}]}}]}


@pytest.fixture(autouse=True)
def configuration(monkeypatch):
    monkeypatch.setenv("SUPABASE_URL", "https://example.supabase.co")
    monkeypatch.setenv("SUPABASE_ANON_KEY", "sb_publishable_test_public_key")
    monkeypatch.setenv("GEMINI_API_KEY", "test-private-key")
    monkeypatch.setenv("GEMINI_MODEL", "test-owner-selected-model")
    monkeypatch.setenv("NIMMY_OWNER_SUBJECTS", "owner-1")
    gateway.app.state.test_transport = None
    gateway.app.state.owner_rate_limiter = gateway.OwnerRateLimiter()
    yield
    gateway.app.state.test_transport = None
    gateway.app.state.owner_rate_limiter = gateway.OwnerRateLimiter()


def transport(
    *, identity=DEFAULT_IDENTITY, auth_status=200, model_status=200,
    model=DEFAULT_MODEL, auth_failure=None, model_failure=None,
):
    seen = []

    def handler(request):
        seen.append(request)
        if request.url.host == "example.supabase.co":
            if auth_failure:
                raise auth_failure
            return httpx.Response(auth_status, json=identity, headers={"Location": "https://untrusted.example/"})
        assert request.url.host == "generativelanguage.googleapis.com"
        if model_failure:
            raise model_failure
        return httpx.Response(model_status, json=model, headers={"Location": "https://untrusted.example/"})

    gateway.app.state.test_transport = httpx.MockTransport(handler)
    return seen


def send(data=None, headers=None):
    return client.post("/api/v1/chat", json=BODY if data is None else data, headers=AUTH if headers is None else headers)


def code(response):
    return response.json()["detail"]["code"]


@pytest.mark.parametrize("authorization", [
    None, "", "Basic token", "Bearer", "Bearer ", "Bearer one two",
    "Bearer " + "x" * 8193, "Bearer token:invalid",
])
def test_unauthenticated_rejected_before_any_upstream(authorization):
    seen = transport()
    headers = {} if authorization is None else {"Authorization": authorization}
    response = send(headers=headers)
    assert response.status_code == 401
    assert code(response) == "auth_required"
    assert seen == []


@pytest.mark.parametrize("owners", [None, "", " ,  ", "owner with space"])
def test_owner_allowlist_is_required(monkeypatch, owners):
    if owners is None:
        monkeypatch.delenv("NIMMY_OWNER_SUBJECTS")
    else:
        monkeypatch.setenv("NIMMY_OWNER_SUBJECTS", owners)
    seen = transport()
    response = send()
    assert response.status_code == 503
    assert code(response) == "owner_unconfigured"
    assert seen == []


def test_wrong_owner_denied_before_provider():
    seen = transport(identity={"id": "another-user"})
    response = send()
    assert response.status_code == 403
    assert code(response) == "owner_denied"
    assert len(seen) == 1


def test_anonymous_user_denied_even_if_in_allowlist():
    seen = transport(identity={"id": "owner-1", "is_anonymous": True})
    response = send()
    assert response.status_code == 403
    assert code(response) == "owner_denied"
    assert len(seen) == 1


def test_multiple_explicit_owners_and_case_insensitive_bearer(monkeypatch):
    monkeypatch.setenv("NIMMY_OWNER_SUBJECTS", " owner-1, owner-2 ")
    seen = transport(identity={"id": "owner-2", "is_anonymous": False})
    response = send(headers={"Authorization": "bearer allowed-token"})
    assert response.status_code == 200
    assert seen[0].headers["Authorization"] == "Bearer allowed-token"


@pytest.mark.parametrize("identity", [
    None, [], {}, {"id": ""}, {"id": 123}, {"id": " owner-1"},
    {"id": "owner-1", "is_anonymous": "false"},
])
def test_malformed_identity_does_not_reach_model(identity):
    seen = transport(identity=identity)
    response = send()
    assert response.status_code == 502
    assert code(response) == "bad_identity"
    assert len(seen) == 1


@pytest.mark.parametrize("auth_status,expected_status,expected_code", [
    (401, 401, "invalid_token"),
    (403, 401, "invalid_token"),
    (429, 503, "auth_unreachable"),
    (500, 503, "auth_unreachable"),
    (503, 503, "auth_unreachable"),
    (302, 503, "auth_unreachable"),
])
def test_auth_outage_is_not_reported_as_expired_login(auth_status, expected_status, expected_code):
    seen = transport(auth_status=auth_status)
    response = send()
    assert response.status_code == expected_status
    assert code(response) == expected_code
    assert len(seen) == 1  # No model call or redirected request.


@pytest.mark.parametrize("url", [
    "", "http://example.supabase.co", "https://owner:secret@example.supabase.co",
    "https://example.supabase.co/auth", "https://example.supabase.co?token=secret",
    "https://example.supabase.co#fragment", "https://127.0.0.1",
    "https://localhost", "https://example.supabase.co:broken", "https://bad%host.example",
    "https://owner\n.supabase.co", "https://owner\r.supabase.co", "https://owner\t.supabase.co",
])
def test_bad_auth_origin_fails_closed(monkeypatch, url):
    monkeypatch.setenv("SUPABASE_URL", url)
    seen = transport()
    response = send()
    assert response.status_code == 503
    assert code(response) == "auth_unconfigured"
    assert seen == []
    assert url not in response.text if url else True


def test_privileged_supabase_key_rejected(monkeypatch):
    payload = base64.urlsafe_b64encode(json.dumps({"role": "service_role"}).encode()).decode().rstrip("=")
    for key in ("sb_secret_test_privileged", "header." + payload + ".signature"):
        monkeypatch.setenv("SUPABASE_ANON_KEY", key)
        seen = transport()
        response = send()
        assert response.status_code == 503
        assert code(response) == "auth_unconfigured"
        assert key not in response.text
        assert seen == []


@pytest.mark.parametrize("key", [
    "arbitrary-printable-key", "anon-test", "sb_publishable_",
    "sb_publishable_bad!key", "header.bad-json.signature", "header..signature",
])
def test_invalid_public_key_format_is_not_ready(monkeypatch, key):
    monkeypatch.setenv("SUPABASE_ANON_KEY", key)
    seen = transport()
    ready = client.get("/ready")
    response = send()
    assert ready.status_code == 503
    assert "auth_unconfigured" in ready.json()["errors"]
    assert response.status_code == 503
    assert code(response) == "auth_unconfigured"
    assert seen == []


@pytest.mark.parametrize("claims", [[], None, {}, {"role": "authenticated"}])
def test_non_anon_legacy_key_is_not_ready(monkeypatch, claims):
    payload = base64.urlsafe_b64encode(json.dumps(claims).encode()).decode().rstrip("=")
    monkeypatch.setenv("SUPABASE_ANON_KEY", "eyJhbGciOiJIUzI1NiJ9." + payload + ".dGVzdA")
    seen = transport()
    assert client.get("/ready").status_code == 503
    response = send()
    assert response.status_code == 503
    assert code(response) == "auth_unconfigured"
    assert seen == []


def test_legacy_anon_key_is_classified_but_authentication_still_requires_upstream(monkeypatch):
    payload = base64.urlsafe_b64encode(json.dumps({"role": "anon"}).encode()).decode().rstrip("=")
    key = "eyJhbGciOiJIUzI1NiJ9." + payload + ".dGVzdA"
    monkeypatch.setenv("SUPABASE_ANON_KEY", key)
    seen = transport(auth_status=401)
    ready = client.get("/ready")
    assert ready.status_code == 200
    assert ready.json()["live_dependencies_verified"] is False
    assert seen == []
    response = send()
    assert response.status_code == 401
    assert code(response) == "invalid_token"
    assert len(seen) == 1
    assert seen[0].headers["apikey"] == key


@pytest.mark.parametrize("name,value", [
    ("GEMINI_MODEL", None), ("GEMINI_MODEL", ""), ("GEMINI_MODEL", " "),
    ("GEMINI_MODEL", "models/unexpected/path"), ("GEMINI_API_KEY", None),
])
def test_model_requires_explicit_configuration_without_fallback(monkeypatch, name, value):
    if value is None:
        monkeypatch.delenv(name)
    else:
        monkeypatch.setenv(name, value)
    seen = transport()
    response = send()
    assert response.status_code == 503
    assert code(response) == "model_unconfigured"
    assert len(seen) == 1


def test_answer_contract_and_credentials_stay_on_correct_host():
    seen = transport()
    response = send()
    assert response.status_code == 200
    result = response.json()
    assert result["reply"] == "Namaste!"
    assert result["session_id"] == "test-session"
    assert result["tool_calls"] == []
    assert result["tool_proposals"] == []
    assert result["requires_confirmation"] is False
    assert result["metadata"]["actions_executed"] is False
    assert result["metadata"]["model"] == "test-owner-selected-model"
    assert seen[0].url.path == "/auth/v1/user"
    assert seen[0].headers["Authorization"] == AUTH["Authorization"]
    assert "x-goog-api-key" not in seen[0].headers
    assert seen[1].headers["x-goog-api-key"] == "test-private-key"
    assert "authorization" not in seen[1].headers
    assert "test-private-key" not in str(seen[1].url)


def test_context_and_client_metadata_are_not_forwarded():
    seen = transport()
    request = {
        **BODY,
        "context": {"retrieved_memories": [{"content": "PRIVATE-MEMORY-SENTINEL"}]},
        "source": "PRIVATE-SOURCE-SENTINEL", "timezone": "PRIVATE-ZONE-SENTINEL",
        "session_id": "PRIVATE-SESSION-SENTINEL",
    }
    assert send(request).status_code == 200
    forwarded = json.loads(seen[1].content)
    assert set(forwarded) == {"systemInstruction", "contents", "generationConfig"}
    assert "SENTINEL" not in seen[1].content.decode()
    assert "tools" not in forwarded


def test_thought_and_function_call_parts_never_become_text_or_actions():
    model = {"candidates": [{"content": {"parts": [
        {"thought": True, "text": "PRIVATE-THOUGHT-SENTINEL"},
        {"functionCall": {"name": "delete_task", "args": {"task_id": "private"}}},
        {"text": "Visible answer"}, {"text": 123}, None,
    ]}}]}
    transport(model=model)
    response = send()
    assert response.status_code == 200
    assert response.json()["reply"] == "Visible answer"
    assert response.json()["tool_proposals"] == []
    assert "PRIVATE-THOUGHT-SENTINEL" not in response.text


@pytest.mark.parametrize("model", [
    None, [], {}, {"candidates": []}, {"candidates": [{}]},
    {"candidates": [{"content": {"parts": {"text": "wrong-shape"}}}]},
    {"candidates": [{"content": {"parts": [{"thought": True, "text": "hidden"}]}}]},
    {"candidates": [{"content": {"parts": [{"functionCall": {"name": "launch_app"}}]}}]},
])
def test_malformed_or_nontext_model_output_is_not_success(model):
    transport(model=model)
    response = send()
    assert response.status_code == 502
    assert code(response) == "empty_reply"


@pytest.mark.parametrize("status,expected_code", [
    (400, "model_failed"), (401, "model_failed"), (403, "model_failed"),
    (404, "model_failed"), (429, "provider_limited"), (500, "model_failed"),
    (302, "model_failed"),
])
def test_provider_failure_is_sanitized_and_redirects_are_not_followed(status, expected_code):
    seen = transport(model_status=status, model={"error": "test-private-key valid-token PRIVATE-SENTINEL"})
    response = send()
    assert response.status_code == 503
    assert code(response) == expected_code
    assert len(seen) == 2
    assert "test-private-key" not in response.text
    assert "valid-token" not in response.text
    assert "PRIVATE-SENTINEL" not in response.text


@pytest.mark.parametrize("phase", ["auth", "model"])
def test_network_failure_is_sanitized(phase):
    failure = httpx.ReadTimeout("PRIVATE-SENTINEL test-private-key valid-token")
    seen = transport(**{phase + "_failure": failure})
    response = send()
    assert response.status_code == 503
    assert code(response) == phase + "_unreachable"
    assert len(seen) == (1 if phase == "auth" else 2)
    assert "PRIVATE-SENTINEL" not in response.text
    assert "test-private-key" not in response.text


@pytest.mark.parametrize("phase", ["auth", "model"])
def test_complete_upstream_call_has_deadline(monkeypatch, phase):
    # Real asyncio deadlines, with only network transport delayed by the test.
    monkeypatch.setattr(gateway, phase.upper() + "_TIMEOUT_SECONDS", 0.005)
    seen = []

    async def slow_transport(request):
        seen.append(request)
        current = "auth" if request.url.host == "example.supabase.co" else "model"
        if current == phase:
            await asyncio.sleep(0.05)
        return httpx.Response(200, json=DEFAULT_IDENTITY if current == "auth" else DEFAULT_MODEL)

    gateway.app.state.test_transport = httpx.MockTransport(slow_transport)
    response = send()
    assert response.status_code == 503
    assert code(response) == phase + "_unreachable"
    assert len(seen) == (1 if phase == "auth" else 2)


@pytest.mark.parametrize("messages", [
    [], [{"role": "system", "content": "PRIVATE-SENTINEL"}],
    [{"role": "user", "content": "PRIVATE-SENTINEL" * 400}],
    [{"role": "user", "content": "   "}],
    [{"role": "user", "content": 123}],
    [{"role": "user", "content": "Hello"}] * 13,
    [{"role": "assistant", "content": "Hello"}],
])
def test_input_contract_is_bounded_and_validation_does_not_echo_chat(messages):
    seen = transport()
    response = send({"messages": messages})
    assert response.status_code == 422
    assert "PRIVATE-SENTINEL" not in response.text
    assert seen == []


def test_long_unicode_answer_can_be_sent_in_next_turn():
    model = {"candidates": [{"content": {"parts": [{"text": "🙂" * 5000}]}}]}
    seen = transport(model=model)
    first = send()
    assert first.status_code == 200
    reply = first.json()["reply"]
    assert len(reply) == 4000
    second = send({"messages": [
        {"role": "user", "content": "Hi Nimmy"},
        {"role": "assistant", "content": reply},
        {"role": "user", "content": "Continue"},
    ]})
    assert second.status_code == 200
    assert len(seen) == 4
    forwarded = json.loads(seen[3].content)["contents"]
    assert forwarded[1]["role"] == "model"
    assert forwarded[1]["parts"][0]["text"] == reply


def test_maximum_unicode_history_fits_even_with_json_surrogate_escaping():
    transport()
    payload = {"messages": [
        {"role": "user" if index % 2 == 0 else "assistant", "content": "🙂" * 4000}
        for index in range(11)
    ]}
    encoded = json.dumps(payload, ensure_ascii=True).encode()
    assert len(encoded) > 500_000
    response = client.post(
        "/api/v1/chat", content=encoded,
        headers={**AUTH, "Content-Type": "application/json"},
    )
    assert response.status_code == 200


@pytest.mark.parametrize("phase", ["auth", "model"])
def test_non_json_upstream_response_is_sanitized(phase):
    def handler(request):
        current = "auth" if request.url.host == "example.supabase.co" else "model"
        if current == phase:
            return httpx.Response(200, text="PRIVATE-HTML-SENTINEL")
        return httpx.Response(200, json=DEFAULT_IDENTITY)

    gateway.app.state.test_transport = httpx.MockTransport(handler)
    response = send()
    assert response.status_code == 502
    assert code(response) == ("bad_identity" if phase == "auth" else "empty_reply")
    assert "PRIVATE-HTML-SENTINEL" not in response.text


def test_oversized_ignored_context_rejected_before_auth():
    seen = transport()
    response = send({**BODY, "context": {"private": "x" * gateway.MAX_BODY_BYTES}})
    assert response.status_code == 413
    assert code(response) == "request_too_large"
    assert seen == []


def test_chunked_body_limit_without_content_length():
    # Exercise ASGI receive chunks: a Content-Length check alone misses this.
    request_chunks = [
        {"type": "http.request", "body": b"x" * (gateway.MAX_BODY_BYTES // 2), "more_body": True},
        {"type": "http.request", "body": b"x" * (gateway.MAX_BODY_BYTES // 2 + 1), "more_body": True},
    ]
    observed = []

    async def run():
        async def receive():
            return request_chunks.pop(0)

        async def send_message(message):
            observed.append(message)

        await gateway.app({
            "type": "http", "http_version": "1.1", "method": "POST",
            "path": "/api/v1/chat", "raw_path": b"/api/v1/chat",
            "scheme": "https", "query_string": b"", "headers": [],
            "server": ("testserver", 443), "client": ("127.0.0.1", 1234),
        }, receive, send_message)

    asyncio.run(run())
    assert observed[0]["status"] == 413
    assert b"request_too_large" in observed[1]["body"]


def test_liveness_and_configuration_readiness_make_no_provider_calls():
    seen = transport()
    health = client.get("/health")
    ready = client.get("/ready")
    assert health.status_code == 200
    assert health.json() == {"status": "online", "service": "nimmy-cloud-gateway"}
    assert ready.status_code == 200
    assert ready.json()["status"] == "configured"
    assert ready.json()["mode"] == "chat_only"
    assert ready.json()["live_dependencies_verified"] is False
    assert ready.headers["cache-control"] == "no-store"
    assert seen == []
    for secret in ("test-private-key", "owner-1", "example.supabase.co", "sb_publishable_test_public_key"):
        assert secret not in health.text + ready.text


def test_readiness_does_not_confuse_liveness_with_configuration(monkeypatch):
    for name in ("SUPABASE_URL", "SUPABASE_ANON_KEY", "NIMMY_OWNER_SUBJECTS", "GEMINI_API_KEY", "GEMINI_MODEL"):
        monkeypatch.delenv(name)
    seen = transport()
    assert client.get("/health").status_code == 200
    ready = client.get("/ready")
    assert ready.status_code == 503
    assert ready.json()["status"] == "not_configured"
    assert set(ready.json()["errors"]) == {"auth_unconfigured", "owner_unconfigured", "model_unconfigured"}
    assert ready.json()["live_dependencies_verified"] is False
    assert seen == []


def test_owner_rate_limit_stops_provider_calls_and_recovers(monkeypatch):
    now = [100.0]
    gateway.app.state.owner_rate_limiter = gateway.OwnerRateLimiter(clock=lambda: now[0])
    seen = transport()
    for _ in range(20):
        assert send().status_code == 200
    limited = send()
    assert limited.status_code == 429
    assert code(limited) == "rate_limited"
    assert limited.headers["retry-after"] == "60"
    assert sum(request.url.host == "generativelanguage.googleapis.com" for request in seen) == 20
    now[0] += 60.0
    assert send().status_code == 200
    assert sum(request.url.host == "generativelanguage.googleapis.com" for request in seen) == 21


def test_rate_limit_is_scoped_to_verified_owner(monkeypatch):
    monkeypatch.setenv("NIMMY_OWNER_SUBJECTS", "owner-1,owner-2")
    now = [100.0]
    gateway.app.state.owner_rate_limiter = gateway.OwnerRateLimiter(clock=lambda: now[0])
    transport()
    for _ in range(20):
        assert send().status_code == 200
    assert send().status_code == 429
    transport(identity={"id": "owner-2"})
    assert send().status_code == 200
    transport(identity={"id": "unlisted-user"})
    assert send().status_code == 403
    assert set(gateway.app.state.owner_rate_limiter.attempts) == {"owner-1", "owner-2"}
