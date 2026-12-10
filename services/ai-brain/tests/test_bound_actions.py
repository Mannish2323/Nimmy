"""Recovered action-boundary regressions. Real SQLite; no live services."""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
import threading

from fastapi.testclient import TestClient
from jose import jwt
import pytest

from app.config import settings
from app.main import app
from app.schemas import LocalToolReceiptRequest, ToolExecuteRequest
from app.services.action_contracts import MOBILE_ACTION_MODELS, canonical_arguments
from app.services.action_ledger import ActionConflict
from app.services.storage_store import NimmyStore, nimmy_store
from app.services.tool_engine import ToolEngine, tool_engine

client = TestClient(app)
HEADERS = {"X-Nimmy-Device-Id": "bound_owner"}
OWNER = "local-bound_owner"

def future(days=2):
    return (datetime.now(timezone.utc) + timedelta(days=days)).isoformat()

def prepare(tool="create_task", args=None, headers=HEADERS):
    r=client.post('/api/v1/tools/proposals', headers=headers,
                  json={"tool_name":tool,"arguments": args if args is not None else {"title":"Review actual plan"}})
    assert r.status_code == 200, r.text
    return r.json()

def approve(p, headers=HEADERS):
    r=client.post(f"/api/v1/tools/proposals/{p['request_id']}/approve",headers=headers,
                  json={"arguments_hash":p['arguments_hash']})
    assert r.status_code == 200, r.text
    return r.json()['approval_token']

def request(p, token=None, **overrides):
    return {"request_id":p['request_id'],"tool_name":p['tool_name'],
            "arguments":p['arguments'],"confirmed":True,
            **({"approval_token":token} if token else {}),**overrides}

def execute(p, token=None):
    token=token or approve(p)
    r=client.post('/api/v1/tools/execute',headers=HEADERS,json=request(p,token))
    assert r.status_code == 200,r.text
    return r.json()

def created(tool,args):
    result=execute(prepare(tool,args)); assert result['success'];return result

def local_report(p=None, **extra):
    return {"request_id":p['request_id'] if p else 'device-local-request',
            "tool_name":p['tool_name'] if p else 'create_task',"source":"text",
            "outcome":"local_success","was_duplicate":False,**extra}

@pytest.mark.auth_required
def test_receipts_require_auth_even_with_device_spoof():
    r=client.post('/api/v1/tools/receipts',headers=HEADERS,json=local_report())
    assert r.status_code==401
    assert nimmy_store.list_tasks(OWNER)==[]

def test_owner_allowlist_rejects_dev_and_foreign_but_accepts_verified_subject(monkeypatch):
    monkeypatch.setattr(settings,'NIMMY_OWNER_SUBJECTS',('owner-one',))
    monkeypatch.setattr(settings,'JWT_SECRET','test-only-secret-not-a-real-credential')
    assert client.post('/api/v1/tools/receipts',headers=HEADERS,json=local_report()).status_code==403
    for subject,expected in [('owner-other',403),('owner-one',200)]:
        token=jwt.encode({'sub':subject,'exp':datetime.now(timezone.utc)+timedelta(minutes=5)},settings.JWT_SECRET,algorithm='HS256')
        r=client.post('/api/v1/tools/receipts',headers={'Authorization':'Bearer '+token,**HEADERS},json=local_report())
        assert r.status_code==expected

def test_boolean_alone_cannot_execute_and_status_excludes_credentials():
    p=prepare()
    assert not nimmy_store.list_tasks(OWNER)
    assert client.post('/api/v1/tools/execute',headers=HEADERS,json=request(p)).status_code==403
    status=client.get('/api/v1/tools/proposals/'+p['request_id'],headers=HEADERS).json()
    assert status['state']=='pending'
    assert not any('token' in k for k in status)
    denied=client.post('/api/v1/tools/execute',headers=HEADERS,json=request(p,confirmed=False))
    assert denied.status_code==200 and not denied.json()['success']

def test_wrong_hash_owner_and_nonce_cannot_mutate():
    p=prepare(); token=approve(p)
    assert client.post('/api/v1/tools/proposals/'+p['request_id']+'/approve',headers=HEADERS,json={'arguments_hash':'0'*64}).status_code==409
    assert client.post('/api/v1/tools/execute',headers={'X-Nimmy-Device-Id':'different_owner'},json=request(p,token)).status_code==404
    assert client.post('/api/v1/tools/execute',headers=HEADERS,json=request(p,'wrong')).status_code==403
    assert nimmy_store.list_tasks(OWNER)==[]

def test_exact_retry_cached_but_changed_input_replay_rejected():
    p=prepare();token=approve(p);first=execute(p,token);second=execute(p,token)
    assert first['success'] and second['was_duplicate'] and first['record_id']==second['record_id']
    changed={**p['arguments'],'title':'Different unreviewed task'}
    assert client.post('/api/v1/tools/execute',headers=HEADERS,json=request(p,token,arguments=changed)).status_code==409
    assert len(nimmy_store.list_tasks(OWNER))==1
    assert sum(a['status']=='executed' for a in nimmy_store.list_audit_logs(OWNER))==1

def test_supersession_revokes_previous_token():
    first=prepare();token=approve(first);second=prepare(args={'title':'Second review'})
    assert first['request_id']!=second['request_id']
    assert tool_engine.ledger.get(OWNER,first['request_id'])['state']=='canceled'
    assert client.post('/api/v1/tools/execute',headers=HEADERS,json=request(first,token)).status_code==403
    assert nimmy_store.list_tasks(OWNER)==[]

def test_cancel_is_idempotent_and_prevents_execution():
    p=prepare();token=approve(p);body={k:p[k] for k in ('request_id','tool_name')}
    a=client.post('/api/v1/tools/cancel',headers=HEADERS,json=body)
    b=client.post('/api/v1/tools/cancel',headers=HEADERS,json=body)
    assert a.status_code==200 and a.json()==b.json()
    assert client.post('/api/v1/tools/execute',headers=HEADERS,json=request(p,token)).status_code==403

def test_expiry_and_rotation_enforced():
    p=prepare();old=approve(p);token=approve(p)
    assert token!=old
    assert client.post('/api/v1/tools/execute',headers=HEADERS,json=request(p,old)).status_code==403
    with nimmy_store._connect() as conn:
        conn.execute('UPDATE action_proposals SET expires_at=? WHERE id=?',((datetime.now(timezone.utc)-timedelta(seconds=1)).isoformat(),p['request_id']))
    assert client.post('/api/v1/tools/execute',headers=HEADERS,json=request(p,token)).status_code==410
    assert nimmy_store.list_tasks(OWNER)==[]

@pytest.mark.parametrize('tool,args',[
    ('create_task',{'title':'x','confirmed':True}),('create_task',{'title':'x','priority':'extreme'}),
    ('create_reminder',{'title':'x','scheduled_at':'2099-01-01T10:00:00'}),
    ('create_reminder',{'title':'x','scheduled_at':future(),'timezone':'Unknown/Zone'}),
    ('delete_task',{'title_query':''}),('edit_task',{'task_id':'unknown'}),
    ('launch_app',{'app_name':'Bad','package_name':'shell; rm'}),
    ('create_note',{'content':'x','tags':['unsupported']}),
])
def test_invalid_action_arguments_fail_before_storage(tool,args):
    r=client.post('/api/v1/tools/proposals',headers=HEADERS,json={'tool_name':tool,'arguments':args})
    assert r.status_code in (400,422)
    assert nimmy_store.list_audit_logs(OWNER)==[]

@pytest.mark.parametrize('phase',['before_approval','after_approval'])
def test_target_version_rechecked(phase):
    saved=created('create_task',{'title':'Original'})
    p=prepare('edit_task',{'task_id':saved['record_id'],'title':'Reviewed change'})
    token=approve(p) if phase=='after_approval' else None
    row=nimmy_store.get_task(OWNER,saved['record_id']);row['description']='Concurrent change';nimmy_store.upsert_task(row)
    if token:
        r=client.post('/api/v1/tools/execute',headers=HEADERS,json=request(p,token))
    else:
        r=client.post('/api/v1/tools/proposals/'+p['request_id']+'/approve',headers=HEADERS,json={'arguments_hash':p['arguments_hash']})
    assert r.status_code==409
    assert nimmy_store.get_task(OWNER,saved['record_id'])['title']=='Original'

def test_unique_selector_rejects_ambiguous_and_missing_targets():
    created('create_task',{'title':'Plan review one'}); created('create_task',{'title':'Plan review two'})
    r=client.post('/api/v1/tools/proposals',headers=HEADERS,json={'tool_name':'complete_task','arguments':{'title_query':'Plan review'}})
    assert r.status_code==409
    p=prepare('delete_task',{'task_id':'local-only-id'})
    assert client.post('/api/v1/tools/proposals/'+p['request_id']+'/approve',headers=HEADERS,json={'arguments_hash':p['arguments_hash']}).status_code==404

def test_device_launch_is_not_server_success():
    p=prepare('launch_app',{'app_name':'Example','package_name':'com.example.app'})
    assert client.post('/api/v1/tools/proposals/'+p['request_id']+'/approve',headers=HEADERS,json={'arguments_hash':p['arguments_hash']}).status_code==409

@pytest.mark.parametrize('failure_site',['audit','result'])
def test_final_persistence_failure_rolls_back_business_and_claim(monkeypatch,failure_site):
    p=prepare();token=approve(p)
    def fail(*a,**k): raise RuntimeError('simulated disk failure')
    with monkeypatch.context() as m:
        if failure_site=='audit':m.setattr(nimmy_store,'append_audit',fail)
        else:m.setattr(tool_engine.ledger,'finish',fail)
        with pytest.raises(RuntimeError):tool_engine.execute(user_id=OWNER,req=ToolExecuteRequest(**request(p,token)))
    assert nimmy_store.list_tasks(OWNER)==[]
    assert tool_engine.ledger.get(OWNER,p['request_id'])['state']=='approved'
    assert execute(p,token)['success']

def test_partial_dispatch_failure_rolls_back_then_caches_failure(monkeypatch):
    p=prepare();token=approve(p);original=tool_engine._dispatch
    def fail(**kwargs): original(**kwargs); raise RuntimeError('private input must not be echoed')
    monkeypatch.setattr(tool_engine,'_dispatch',fail)
    first=tool_engine.execute(user_id=OWNER,req=ToolExecuteRequest(**request(p,token)))
    second=tool_engine.execute(user_id=OWNER,req=ToolExecuteRequest(**request(p,token)))
    assert not first.success and second.was_duplicate
    assert 'private input' not in first.message
    assert nimmy_store.list_tasks(OWNER)==[]
    assert tool_engine.ledger.get(OWNER,p['request_id'])['state']=='failed'

def test_durable_outcome_and_two_connections_race(tmp_path):
    path=str(tmp_path/'race.db');a=ToolEngine(NimmyStore(path));b=ToolEngine(NimmyStore(path))
    p=a.build_proposal(user_id='owner',tool_name='create_task',intent='task',arguments={'title':'Once'},summary='Review')
    token=a.approve('owner',p.request_id,p.arguments_hash).approval_token
    req=ToolExecuteRequest(request_id=p.request_id,tool_name=p.tool_name,arguments=p.arguments,confirmed=True,approval_token=token)
    barrier=threading.Barrier(2)
    def run(engine):barrier.wait();return engine.execute(user_id='owner',req=req)
    with ThreadPoolExecutor(2) as pool:
        results=list(pool.map(run,[a,b]))
    assert all(r.success for r in results)
    assert sorted(r.was_duplicate for r in results)==[False,True]
    reopened=ToolEngine(NimmyStore(path));assert reopened.execute(user_id='owner',req=req).was_duplicate
    assert len(reopened._store.list_tasks('owner'))==1

@pytest.mark.parametrize('tool',['edit_task','complete_task','reschedule_task','delete_task','edit_calendar_event','reschedule_calendar_event','delete_calendar_event','reschedule_reminder','delete_reminder','edit_memory','delete_memory'])
def test_existing_record_mutation_branches(tool):
    if tool.endswith('task'):
        saved=created('create_task',{'title':'Task'});args={'task_id':saved['record_id']}
        if tool=='edit_task':args.update(title='Updated',description='New',project_id='project-1',tags=['tag'])
        if tool=='reschedule_task':args['new_due_date']=future(5)
    elif 'calendar' in tool:
        saved=created('create_calendar_event',{'title':'Event','start_time':future(),'end_time':future(3)})
        args={'id':saved['record_id']}
        if tool=='edit_calendar_event':args.update(description='New',event_type='meeting',is_all_day=True,color_hex='#123456')
        if tool=='reschedule_calendar_event':args.update(start_time=future(4),end_time=future(5))
    elif 'reminder' in tool:
        saved=created('create_reminder',{'title':'Alarm','scheduled_at':future()});args={'id':saved['record_id']}
        if tool=='reschedule_reminder':args['scheduled_at']=future(5)
    else:
        saved=created('save_memory',{'content':'Reviewed original fact'});args={'id':saved['record_id']}
        if tool=='edit_memory':args['content']='Explicit corrected fact'
    result=execute(prepare(tool,args));assert result['success']
    if tool=='edit_calendar_event':assert result['data']['color_hex']=='#123456' and result['data']['is_all_day'] is True
    if tool=='edit_task':assert result['data']['project_id']=='project-1' and result['data']['tags']==['tag']
    if tool=='edit_memory':assert result['data']['version_history']

def test_memory_save_does_not_evolve_another_fact():
    created('save_memory',{'content':'My favorite color is blue','category':'preference'})
    created('save_memory',{'content':'My favorite color is green','category':'preference','importance':'high'})
    assert len(nimmy_store.list_memories(OWNER))==2

@pytest.mark.parametrize('unknown',['arguments','user_id','approval_token'])
def test_receipt_rejects_authority_or_business_fields(unknown):
    r=client.post('/api/v1/tools/receipts',headers=HEADERS,json=local_report(**{unknown:'forged'}))
    assert r.status_code==422

def test_receipt_is_nonexecuting_deduped_and_consumes_server_proposal(monkeypatch):
    p=prepare(); token=approve(p)
    monkeypatch.setattr(tool_engine,'_dispatch',lambda **k:pytest.fail('Receipt executed a business action'))
    body=local_report(p,local_record_id='device-id')
    a=client.post('/api/v1/tools/receipts',headers=HEADERS,json=body)
    b=client.post('/api/v1/tools/receipts',headers=HEADERS,json=body)
    assert a.status_code==200 and b.json()['was_duplicate'] and a.json()['receipt_id']==b.json()['receipt_id']
    assert nimmy_store.list_tasks(OWNER)==[]
    assert tool_engine.ledger.get(OWNER,p['request_id'])['state']=='local_reported'
    assert client.post('/api/v1/tools/execute',headers=HEADERS,json=request(p,token)).status_code==403
    assert client.post('/api/v1/tools/receipts',headers=HEADERS,json={**body,'warning':'changed'}).status_code==409

def test_receipt_ownership_canceled_and_expired_rules():
    p=prepare()
    assert client.post('/api/v1/tools/receipts',headers={'X-Nimmy-Device-Id':'other-owner'},json=local_report(p)).status_code==404
    with nimmy_store._connect() as conn:conn.execute("UPDATE action_proposals SET expires_at='2000-01-01T00:00:00+00:00' WHERE id=?",(p['request_id'],))
    assert client.post('/api/v1/tools/receipts',headers=HEADERS,json=local_report(p)).status_code==200
    p=prepare();client.post('/api/v1/tools/cancel',headers=HEADERS,json={'request_id':p['request_id'],'tool_name':p['tool_name']})
    assert client.post('/api/v1/tools/receipts',headers=HEADERS,json=local_report(p)).status_code==409

def test_receipt_and_audit_are_atomic(monkeypatch):
    report=LocalToolReceiptRequest(**local_report())
    with monkeypatch.context() as m:
        m.setattr(nimmy_store,'append_audit',lambda **k:(_ for _ in ()).throw(RuntimeError('disk')))
        with pytest.raises(RuntimeError):tool_engine.ledger.record_local_receipt(OWNER,report)
    result=tool_engine.ledger.record_local_receipt(OWNER,report)
    assert result.recorded and not result.was_duplicate
