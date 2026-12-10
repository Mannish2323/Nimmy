#!/usr/bin/env python3
"""Check a deployed Nimmy chat gateway without printing tokens or conversation text."""

import argparse
from http.client import HTTPException
import json
import os
import sys
from urllib.error import HTTPError, URLError
from urllib.request import HTTPRedirectHandler, Request, build_opener

from build_cloud_apk import https_url


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


class ProbeError(Exception):
    """Contains only a fixed, safe diagnostic code."""


def request_json(origin, path, *, token=None, body=None):
    headers = {"Accept": "application/json"}
    if token:
        headers["Authorization"] = "Bearer " + token
    if body is not None:
        headers["Content-Type"] = "application/json"
    request = Request(origin + path, headers=headers,
                      data=None if body is None else json.dumps(body).encode())
    try:
        response = build_opener(NoRedirect()).open(request, timeout=45)
    except HTTPError as error:
        response = error
    except (URLError, TimeoutError, OSError, ValueError, HTTPException):
        raise ProbeError("network_unavailable") from None
    try:
        with response:
            status = response.code
            raw = response.read(65537)
        if len(raw) > 65536:
            raise ProbeError("response_too_large")
        try:
            body = json.loads(raw)
        except (ValueError, UnicodeDecodeError):
            body = None
        return status, body
    except ProbeError:
        raise
    except (OSError, TimeoutError, HTTPException):
        raise ProbeError("response_unavailable") from None


def run_checks(origin, *, owner_token=None, wrong_owner_token=None,
               public_only=False, request=request_json):
    """Return redacted, machine-readable evidence; failures never count as a pass."""
    results = []
    all_passed = True
    live_verified = False
    prompt = {"messages": [{"role": "user", "content": "Say a short hello."}],
              "session_id": "nimmy-deployment-smoke", "source": "text"}

    def check(name, path, expected, *, token=None, body=None, valid=lambda _: True):
        nonlocal all_passed
        try:
            status, payload = request(origin, path, token=token, body=body)
            passed = status == expected and valid(payload)
            results.append({"check": name, "passed": passed, "http_status": status})
        except ProbeError as error:
            passed = False
            results.append({"check": name, "passed": False, "error": str(error)})
        all_passed = all_passed and passed
        return passed

    check("liveness", "/health", 200,
          valid=lambda b: isinstance(b, dict) and b.get("service") == "nimmy-cloud-gateway")
    check("configuration", "/ready", 200,
          valid=lambda b: isinstance(b, dict) and b.get("status") == "configured")
    check("unauthenticated_rejected", "/api/v1/chat", 401, body=prompt)
    check("invalid_token_rejected", "/api/v1/chat", 401,
          token="nimmy-invalid-smoke-token", body=prompt)

    if not public_only and wrong_owner_token and all_passed:
        check("other_owner_rejected", "/api/v1/chat", 403,
              token=wrong_owner_token, body=prompt)
    else:
        results.append({"check": "other_owner_rejected", "status": "not_tested"})

    if not public_only and owner_token and all_passed:
        def valid_answer(body):
            if not isinstance(body, dict):
                return False
            text = body.get("reply")
            metadata = body.get("metadata")
            return (isinstance(text, str) and 0 < len(text.strip()) <= 4000
                    and body.get("session_id") == "nimmy-deployment-smoke"
                    and body.get("tool_calls") == [] and body.get("tool_proposals") == []
                    and body.get("requires_confirmation") is False
                    and isinstance(metadata, dict)
                    and metadata.get("provider") == "gemini"
                    and isinstance(metadata.get("model"), str)
                    and bool(metadata.get("model"))
                    and metadata.get("actions_executed") is False)
        live_verified = check("owner_provider_answer", "/api/v1/chat", 200,
                              token=owner_token, body=prompt, valid=valid_answer)
    else:
        results.append({"check": "owner_provider_answer", "status": "not_tested"})
        if not public_only:
            all_passed = False

    return {"checks": results, "requested_checks_passed": all_passed,
            "live_provider_verified": live_verified,
            "other_owner_verified": any(r.get("check") == "other_owner_rejected"
                                        and r.get("passed") is True for r in results),
            "android_verified": False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--public-only", action="store_true",
                        help="Check availability and auth rejection without a provider request")
    args = parser.parse_args()
    origin = https_url("NIMMY_AI_BASE_URL")
    owner = os.environ.get("NIMMY_SMOKE_ACCESS_TOKEN", "").strip()
    other = os.environ.get("NIMMY_SMOKE_OTHER_OWNER_TOKEN", "").strip()
    result = run_checks(origin, owner_token=owner, wrong_owner_token=other,
                        public_only=args.public_only)
    print(json.dumps(result, indent=2))
    return 0 if result["requested_checks_passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
