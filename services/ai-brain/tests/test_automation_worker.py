"""Workflow polling and transaction regressions, using on-disk SQLite."""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from pathlib import Path
from threading import Barrier, Event
from types import SimpleNamespace
import sqlite3

import pytest

from app.automation_worker import AutomationWorker, WorkerConfig
from app.services.automation.scheduler import AutomationEngine
from app.services.storage_store import NimmyStore

NOW = datetime(2026, 1, 1, tzinfo=timezone.utc)
A = "owner-a"
B = "owner-b"


class Tools:
    """Fake tool boundary; effects use the actual store transaction."""
    def __init__(self, store):
        self.store = store
        self.ledger = self
        self.failure = None
        self.review = False
        self.read_calls = []

    def has_live_review(self, user_id):
        return self.review or any(x["action_type"] == "test_proposal" for x in self.store.list_audit_logs(user_id))

    def execute_read_only(self, *, user_id, tool_name, arguments):
        self.read_calls.append(user_id)
        if self.failure:
            raise self.failure
        return {"briefing": "reviewed fixture"}

    def build_proposal(self, *, user_id, tool_name, intent, arguments, summary, source):
        self.store.append_audit(user_id=user_id, request_id="fixture-review", action_type="test_proposal",
                                tool_name=tool_name, source=source, status="pending")
        if self.failure:
            raise self.failure
        return SimpleNamespace(request_id="fixture-review", execution_supported=True, requires_confirmation=True,
                               model_dump=lambda: {"request_id":"fixture-review", "requires_confirmation":True,
                                                   "execution_supported":True, "tool_name":tool_name})


def make_engine(path):
    store = NimmyStore(str(path))
    engine = AutomationEngine(store)
    engine._tools = Tools(store)
    return store, engine


def rule(engine, owner=A, *, action="daily_briefing", trigger="once", offset=-1):
    cfg = {"run_at": (NOW+timedelta(seconds=offset)).isoformat()} if trigger == "once" else {"seconds":60}
    return engine.create_rule(user_id=owner, name="fixture", trigger_type=trigger, trigger_config=cfg,
                              action_type=action, action_config={"tool_name":"create_task", "arguments":{"title":"fixture"}} if action=="propose_tool" else {}, now=NOW)


@pytest.fixture
def pair(tmp_path):
    return make_engine(tmp_path / "brain.sqlite3")


def test_restart_resumes_only_due_owner(pair):
    store, engine = pair
    a = rule(engine); b = rule(engine, B); future = rule(engine, offset=60)
    reopened, restarted = make_engine(store.db_path)
    assert [x["automation_id"] for x in restarted.run_due(user_id=A, now=NOW)] == [a["id"]]
    assert restarted.run_due(user_id=A, now=NOW) == []
    assert reopened.get_automation(A,a["id"])["status"] == "paused"
    assert reopened.get_automation(A,future["id"])["run_count"] == 0
    assert reopened.get_automation(B,b["id"])["run_count"] == 0
    assert reopened.get_automation(B,a["id"]) is None


def test_concurrent_runners_commit_one_occurrence(pair):
    store, first = pair
    r = rule(first)
    _, second = make_engine(store.db_path)
    barrier = Barrier(2)
    def run(engine):
        barrier.wait(timeout=5)
        return engine.run_due(user_id=A, now=NOW)
    with ThreadPoolExecutor(max_workers=2) as pool:
        results = list(pool.map(run,[first,second]))
    assert sum(map(len,results)) == 1
    assert store.get_automation(A,r["id"])["run_count"] == 1
    assert len(store.list_automation_runs(A,r["id"])) == 1


def test_partial_proposal_rollback_and_rule_error(pair):
    store, engine = pair
    bad = rule(engine, action="propose_tool")
    engine._tools.failure = ValueError("private error body")
    result = engine.run_due(user_id=A, now=NOW)[0]
    assert result["status"] == "error" and result["proposals"] == [] and result["output"] == {}
    assert "private error body" not in result["error_message"]
    assert not engine._tools.has_live_review(A)
    assert store.get_automation(A,bad["id"])["status"] == "error"


def test_sqlite_failure_rolls_back_and_retry(pair):
    store, engine = pair
    r = rule(engine, action="propose_tool")
    engine._tools.failure = sqlite3.OperationalError("locked")
    with pytest.raises(sqlite3.OperationalError):
        engine.run_due(user_id=A, now=NOW)
    assert store.get_automation(A,r["id"])["run_count"] == 0
    assert store.list_automation_runs(A,r["id"]) == []
    assert not engine._tools.has_live_review(A)
    engine._tools.failure = None
    result = engine.run_due(user_id=A, now=NOW)[0]
    assert result["proposals"][0]["requires_confirmation"] is True
    assert engine._tools.has_live_review(A)


def test_invalid_stored_trigger_does_not_create_proposal(pair):
    store, engine = pair
    r = rule(engine,action="propose_tool")
    r["trigger_type"] = "unknown"
    store.upsert_automation(r)
    assert engine.run_due(user_id=A, now=NOW)[0]["status"] == "error"
    assert not engine._tools.has_live_review(A)


def test_live_review_does_not_starve_briefing(pair):
    store, engine = pair
    proposals = [rule(engine,action="propose_tool",offset=-100-i) for i in range(5)]
    brief = rule(engine)
    engine._tools.review = True
    assert [x["automation_id"] for x in engine.run_due(user_id=A,now=NOW,max_runs=1)] == [brief["id"]]
    assert all(store.get_automation(A,x["id"])["run_count"] == 0 for x in proposals)


def test_batch_limit_and_stable_order(pair):
    store, engine = pair
    rules = [rule(engine) for _ in range(7)]
    ids = sorted(r["id"] for r in rules)
    assert [r["automation_id"] for r in engine.run_due(user_id=A,now=NOW,max_runs=3)] == ids[:3]
    assert [r["automation_id"] for r in engine.run_due(user_id=A,now=NOW,max_runs=3)] == ids[3:6]
    assert [r["automation_id"] for r in engine.run_due(user_id=A,now=NOW,max_runs=3)] == ids[6:]


@pytest.mark.parametrize("limit",[0,101,True,1.5])
def test_invalid_batch_limit(pair, limit):
    _, engine = pair
    with pytest.raises(ValueError):
        engine.run_due(user_id=A, now=NOW, max_runs=limit)


def test_interval_coalesces_missed_runs(pair):
    store, engine = pair
    r = rule(engine,trigger="interval")
    later = NOW+timedelta(hours=10)
    assert len(engine.run_due(user_id=A,now=later)) == 1
    assert store.get_automation(A,r["id"])["next_run_at"] == (later+timedelta(seconds=60)).isoformat()
    assert engine.run_due(user_id=A,now=later) == []


def test_owner_scoped_pause_resume(pair):
    store, engine = pair
    r=rule(engine)
    assert engine.set_status(B,r["id"],"paused") is None
    assert engine.set_status(A,r["id"],"paused")["status"] == "paused"
    assert engine.run_due(user_id=A,now=NOW) == []
    assert engine.set_status(A,r["id"],"active")["status"] == "active"
    assert len(engine.run_due(user_id=A,now=NOW)) == 1


def test_rule_create_and_audit_are_atomic(pair, monkeypatch):
    store, engine = pair
    def fail(**kwargs):
        raise sqlite3.OperationalError("fixture")
    monkeypatch.setattr(store,"append_audit",fail)
    with pytest.raises(sqlite3.OperationalError):
        rule(engine)
    assert store.list_automations(A) == []


def test_crash_between_history_and_schedule_rolls_back(pair, monkeypatch):
    store, engine = pair
    r=rule(engine)
    original=store.upsert_automation
    def fail(record):
        raise sqlite3.OperationalError("fixture")
    monkeypatch.setattr(store,"upsert_automation",fail)
    with pytest.raises(sqlite3.OperationalError):
        engine.run_due(user_id=A,now=NOW)
    assert store.list_automation_runs(A,r["id"]) == []
    assert store.get_automation(A,r["id"])["run_count"] == 0
    monkeypatch.setattr(store,"upsert_automation",original)
    assert len(engine.run_due(user_id=A,now=NOW)) == 1


def config_env():
    return {"NIMMY_WORKER_ENABLED":"true","NIMMY_WORKER_OWNER_SUBJECTS":A+","+B}


def test_worker_disabled_by_default():
    assert WorkerConfig.from_env({},allowed_owners=(),db_path=":memory:",allow_local=True) is None


@pytest.mark.parametrize("subjects,allowed,local,db",[("",(A,),False,"real"),(A+","+B,(A,),False,"real"),(A,(A,),True,"real"),(A,(),False,"real"),(A,(A,),False,":memory:"),(A,(A,),False,"relative.db"),(A,(A,),False,"missing")])
def test_worker_config_fail_closed(tmp_path,subjects,allowed,local,db):
    real=tmp_path/"existing.db"; real.touch()
    env=config_env(); env["NIMMY_WORKER_OWNER_SUBJECTS"]=subjects
    path=str(real) if db=="real" else str(tmp_path/"missing.db") if db=="missing" else db
    with pytest.raises(ValueError):
        WorkerConfig.from_env(env,allowed_owners=allowed,db_path=path,allow_local=local)


@pytest.mark.parametrize("key,value",[("NIMMY_WORKER_ENABLED","maybe"),("NIMMY_WORKER_POLL_SECONDS","0"),("NIMMY_WORKER_MAX_RUNS","101"),("NIMMY_WORKER_MAX_BACKOFF_SECONDS","2"),("NIMMY_WORKER_POLL_SECONDS","abc")])
def test_bad_worker_settings(tmp_path,key,value):
    real=tmp_path/"existing.db"; real.touch(); env=config_env(); env[key]=value
    with pytest.raises(ValueError):
        WorkerConfig.from_env(env,allowed_owners=(A,B),db_path=str(real),allow_local=False)


def test_worker_per_owner_backoff_and_privacy(tmp_path,caplog):
    real=tmp_path/"existing.db"; real.touch()
    c=WorkerConfig.from_env(config_env(),allowed_owners=(A,B),db_path=str(real),allow_local=False)
    now=[0]; calls=[]; fail=[True]
    class Runner:
        def run_due(self,*,user_id,max_runs):
            assert max_runs == 20
            calls.append(user_id)
            if user_id==A and fail[0]:
                raise RuntimeError("private credential body")
            return [{}]
    w=AutomationWorker(c,Runner(),clock=lambda:now[0])
    assert w.tick()==(1,1); assert calls==[A,B]
    assert w.tick()==(0,0)
    now[0]=15; assert w.tick()==(1,1)
    now[0]=30; assert w.tick()==(1,0); assert calls[-1]==B
    fail[0]=False; now[0]=45; assert w.tick()==(2,0)
    assert "private credential body" not in caplog.text and A not in caplog.text and B not in caplog.text


def test_stop_before_poll(tmp_path):
    real=tmp_path/"existing.db"; real.touch()
    c=WorkerConfig.from_env(config_env(),allowed_owners=(A,B),db_path=str(real),allow_local=False)
    class Runner:
        def run_due(self,**kwargs):
            pytest.fail("poll after stop")
    stop=Event(); stop.set()
    w=AutomationWorker(c,Runner())
    assert w.tick(stop)==(0,0)
    w.run(stop)
