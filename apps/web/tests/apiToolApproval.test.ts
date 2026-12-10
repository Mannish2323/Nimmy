import test from "node:test";
import assert from "node:assert/strict";
import { executeToolProposal } from "../src/lib/api.ts";

const hash = "a".repeat(64);
const response = (value: unknown, status = 200) => new Response(JSON.stringify(value), {
  status, headers: { "Content-Type": "application/json" },
});

test("review approval precedes execution and the nonce stays out of arguments", async (t) => {
  const calls: Array<{ url: string; body: Record<string, unknown> }> = [];
  t.mock.method(globalThis, "fetch", async (input: string | URL | Request, init?: RequestInit) => {
    const body = JSON.parse(String(init?.body));
    calls.push({ url: String(input), body });
    if (String(input).endsWith("/approve")) return response({ request_id: "prop-web-one", approval_token: "bound-nonce", expires_at: "2099-01-01" });
    return response({ success: true, request_id: "prop-web-one", tool_name: "create_task", message: "Saved", was_duplicate: false });
  });
  const result = await executeToolProposal({ request_id: "prop-web-one", tool_name: "create_task", arguments: { title: "Reviewed" }, arguments_hash: hash, confirmed: true });
  assert.equal(result.success, true);
  assert.equal(calls.length, 2);
  assert.match(calls[0].url, /proposals\/prop-web-one\/approve$/);
  assert.deepEqual(calls[0].body, { arguments_hash: hash });
  assert.equal(calls[1].body.approval_token, "bound-nonce");
  assert.deepEqual(calls[1].body.arguments, { title: "Reviewed" });
  assert.equal("arguments_hash" in calls[1].body, false);
});

test("legacy cards and unconfirmed calls cannot send execution requests", async (t) => {
  const mock = t.mock.method(globalThis, "fetch", async () => { throw new Error("Unexpected request"); });
  const base = { request_id: "legacy", tool_name: "create_task", arguments: { title: "No" } };
  assert.equal((await executeToolProposal({ ...base, confirmed: true })).success, false);
  assert.equal((await executeToolProposal({ ...base, arguments_hash: hash, confirmed: false })).success, false);
  assert.equal(mock.mock.callCount(), 0);
});

test("an uncertain execution retry reuses the original nonce", async (t) => {
  let approvals = 0, executions = 0;
  t.mock.method(globalThis, "fetch", async (input: string | URL | Request, init?: RequestInit) => {
    if (String(input).endsWith("/approve")) {
      approvals++;
      return response({ request_id: "prop-web-retry", approval_token: "original-nonce", expires_at: "2099-01-01" });
    }
    executions++;
    assert.equal(JSON.parse(String(init?.body)).approval_token, "original-nonce");
    if (executions === 1) throw new TypeError("Transport interrupted");
    return response({ success: true, request_id: "prop-web-retry", tool_name: "create_task", message: "Saved", was_duplicate: true });
  });
  const params = { request_id: "prop-web-retry", tool_name: "create_task", arguments: { title: "Once" }, arguments_hash: hash, confirmed: true };
  assert.equal((await executeToolProposal(params)).success, false);
  assert.equal((await executeToolProposal(params)).was_duplicate, true);
  assert.equal(approvals, 1);
  assert.equal(executions, 2);
  const changed = await executeToolProposal({ ...params, arguments: { title: "Different" } });
  assert.equal(changed.success, false);
  assert.equal(executions, 2);
});

test("denied approval never falls through to execution", async (t) => {
  const mock = t.mock.method(globalThis, "fetch", async (input: string | URL | Request) => {
    assert.match(String(input), /approve$/);
    return response({ detail: { code: "owner_not_allowed" } }, 403);
  });
  const result = await executeToolProposal({ request_id: "prop-web-denied", tool_name: "create_task", arguments: { title: "No" }, arguments_hash: hash, confirmed: true });
  assert.equal(result.success, false);
  assert.equal(mock.mock.callCount(), 1);
});
