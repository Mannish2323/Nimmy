#!/usr/bin/env python3
"""Redacted deployed gateway probe. Never joins a room or uses model audio."""
from __future__ import annotations

import argparse
import json
import os
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import Request, HTTPRedirectHandler, build_opener

class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs): return None

def https_origin(value):
    if any(c.isspace() or ord(c)<32 for c in value): return False
    try:
        u=urlsplit(value)
        return (u.scheme=="https" and bool(u.hostname) and not u.username and not u.password
                and not u.query and not u.fragment and u.path in ("","/") and u.port in (None,443))
    except ValueError:
        return False

def request_json(origin,path,*,token=None,post=False):
    headers={"Accept":"application/json"}
    if token: headers["Authorization"]="Bearer "+token
    body=None
    if post:
        headers["Content-Type"]="application/json"
        body=b'{"client":"nimmy-mobile"}'
    try:
        response=build_opener(NoRedirect()).open(Request(origin+path,data=body,headers=headers),timeout=12)
    except HTTPError as error:
        response=error
    except (URLError,TimeoutError,OSError):
        return 0,None
    with response:
        raw=response.read(65537)
        if len(raw)>65536: return response.code,None
        try: return response.code,json.loads(raw)
        except (ValueError,UnicodeError): return response.code,None

def run_checks(origin,*,request=request_json,owner_token=None,wrong_owner_token=None):
    results=[]
    def check(label,path,expected,*,token=None,post=False,valid=lambda value:True):
        status,value=request(origin,path,token=token,post=post)
        passed=status==expected and valid(value)
        results.append({"check":label,"http_status":status,"passed":passed})
        return passed
    route="/api/v1/voice/token?mode=realtime"
    check("liveness","/health",200,valid=lambda v:isinstance(v,dict) and v.get("service")=="nimmy-voice-gateway")
    ready=check("configuration","/ready",200,valid=lambda v:isinstance(v,dict) and v.get("status")=="configured")
    check("no_token_denied",route,401,post=True)
    if ready: check("invalid_token_denied",route,401,token="invalid-fixture-token",post=True)
    else: results.append({"check":"invalid_token_denied","passed":False,"reason":"configuration_not_ready"})
    if ready and wrong_owner_token:
        check("other_owner_denied",route,403,token=wrong_owner_token,post=True)
    else: results.append({"check":"other_owner_denied","status":"not_tested"})
    if ready and owner_token:
        check("owner_token_issued",route,200,token=owner_token,post=True,
            valid=lambda v:isinstance(v,dict) and v.get("agent_name")=="Nimmy" and
            isinstance(v.get("token"),str) and len(v["token"].split("."))==3 and
            all(isinstance(v.get(k),str) and v[k] for k in ("room","identity","expires_at","url")))
    else: results.append({"check":"owner_token_issued","status":"not_tested"})
    return {"checks":results,"passed":all(r.get("passed",True) for r in results),
            "owner_token_verified":any(r["check"]=="owner_token_issued" and r.get("passed") for r in results),
            "live_audio_verified":False}

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--origin",required=True)
    p.add_argument("--owner-smoke",action="store_true",help="Use approved short-lived test tokens from environment.")
    args=p.parse_args()
    if not https_origin(args.origin): p.error("Expected HTTPS origin.")
    owner=os.environ.get("NIMMY_SMOKE_OWNER_TOKEN") if args.owner_smoke else None
    other=os.environ.get("NIMMY_SMOKE_OTHER_TOKEN") if args.owner_smoke else None
    if args.owner_smoke and (not owner or not other): p.error("Both scoped smoke test tokens are required.")
    result=run_checks(args.origin.rstrip("/"),owner_token=owner,wrong_owner_token=other)
    print(json.dumps(result,indent=2))
    return 0 if result["passed"] else 1

if __name__=="__main__":
    raise SystemExit(main())
