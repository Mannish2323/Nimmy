"""Mocked HTTP contract tests; no claims about live providers."""
import httpx
import pytest
from fastapi.testclient import TestClient
from app import app

client=TestClient(app)
body={"messages":[{"role":"user","content":"Hi Nimmy"}],"session_id":"test-session"}
@pytest.fixture(autouse=True)
def env(monkeypatch):
    monkeypatch.setenv("SUPABASE_URL","https://example.supabase.co")
    monkeypatch.setenv("SUPABASE_ANON_KEY","public-key")
    monkeypatch.setenv("GEMINI_API_KEY","private-key")
    monkeypatch.setenv("GEMINI_MODEL","gemini-2.5-flash")
    monkeypatch.delenv("NIMMY_OWNER_SUBJECTS",raising=False)
    app.state.test_transport=None
    yield
    app.state.test_transport=None

def transport(*,identity="owner-1",auth_status=200,model_status=200,reply="Namaste!"):
    seen=[]
    def handler(req):
        seen.append(req)
        if req.url.host=="example.supabase.co":
            return httpx.Response(auth_status,json={"id":identity})
        assert req.url.host=="generativelanguage.googleapis.com"
        return httpx.Response(model_status,json={"candidates":[{"content":{"parts":[{"text":reply}]}}]})
    app.state.test_transport=httpx.MockTransport(handler)
    return seen

def send(data=body):
    return client.post("/api/v1/chat",json=data,headers={"Authorization":"Bearer valid-token"})

def test_unauthenticated_rejected():
    assert client.post("/api/v1/chat",json=body).status_code==401
    seen=transport(auth_status=401)
    assert send().status_code==401
    assert len(seen)==1

def test_wrong_owner_denied(monkeypatch):
    monkeypatch.setenv("NIMMY_OWNER_SUBJECTS","someone-else")
    seen=transport()
    assert send().status_code==403
    assert len(seen)==1

def test_answer_and_no_tool_execution():
    seen=transport(reply="Namaste, kaise ho?")
    r=send()
    assert r.status_code==200
    assert r.json()["reply"]=="Namaste, kaise ho?"
    assert r.json()["tool_proposals"]==[]
    assert r.json()["metadata"]["actions_executed"] is False
    assert seen[1].headers["x-goog-api-key"]=="private-key"

def test_context_is_not_forwarded():
    seen=transport()
    data={**body,"context":{"retrieved_memories":[{"content":"DO-NOT-SEND-PRIVATE"}]}}
    assert send(data).status_code==200
    assert b"DO-NOT-SEND-PRIVATE" not in seen[1].content

def test_provider_failure_redacts_secret():
    transport(model_status=403)
    r=send()
    assert r.status_code==503
    assert "private-key" not in r.text

def test_input_bounds():
    assert send({"messages":[{"role":"system","content":"evil"}]}).status_code==422
    assert send({"messages":[{"role":"user","content":"x"*4001}]}).status_code==422
    assert send({"messages":[{"role":"assistant","content":"hi"}]}).status_code==422

def test_missing_model_is_not_demo_success(monkeypatch):
    transport()
    monkeypatch.delenv("GEMINI_API_KEY")
    assert send().status_code==503

def test_health_leaks_no_key():
    r=client.get("/health")
    assert r.status_code==200
    assert "private-key" not in r.text
