import test from "node:test";
import assert from "node:assert/strict";
import {
  brainStatusLabel,
  cancelToolProposal,
  executeToolProposal,
  fetchBrainTelemetry,
  sendChatMessage,
} from "../src/lib/api.ts";

const response = (value: unknown, status = 200) => new Response(JSON.stringify(value), {
  status, headers: { "Content-Type": "application/json" },
});
const messages = [{ role: "user" as const, content: "Fixture question" }];

for (const [status, code, label] of [
  [401, "authentication_required", "SIGN IN REQUIRED"],
  [403, "access_denied", "ACCESS DENIED"],
  [429, "rate_limited", "RATE LIMITED"],
] as const) {
  test(`HTTP ${status} remains distinct from offline and does not expose the response body`, async (t) => {
    t.mock.method(globalThis, "fetch", async () => response({ detail: "private-upstream-marker" }, status));
    const chat = await sendChatMessage(messages);
    assert.equal(chat.offline, false);
    assert.equal(chat.error?.code, code);
    assert.equal(chat.error?.status, status);
    assert.equal(chat.transport_mode, "request_failed");
    assert.equal(chat.reply.includes("private-upstream-marker"), false);
    assert.equal(chat.tool_proposals?.length, 0);
    const telemetry = await fetchBrainTelemetry();
    assert.equal(telemetry.status, code);
    assert.equal(brainStatusLabel(telemetry.status), label);
    assert.equal(telemetry.error_message, chat.reply);
  });
}

test("network failures and timeouts are separately reported without raw errors", async (t) => {
  const fetch = t.mock.method(globalThis, "fetch", async () => { throw new TypeError("private-network-details"); });
  const unreachable = await sendChatMessage(messages);
  assert.equal(unreachable.offline, true);
  assert.equal(unreachable.error?.code, "network_unreachable");
  assert.equal(unreachable.reply.includes("private-network-details"), false);
  fetch.mock.mockImplementation(async () => { throw new DOMException("private-timeout-details", "TimeoutError"); });
  const timedOut = await sendChatMessage(messages);
  assert.equal(timedOut.offline, false);
  assert.equal(timedOut.error?.code, "request_timeout");
  assert.equal(brainStatusLabel(timedOut.error?.code), "TIMED OUT");
  assert.match(timedOut.reply, /unconfirmed/i);
});

test("malformed success data is not labeled a successful chat connection", async (t) => {
  t.mock.method(globalThis, "fetch", async () => new Response("private-invalid-json"));
  const chat = await sendChatMessage(messages);
  assert.equal(chat.error?.code, "invalid_response");
  assert.equal(chat.transport_mode, "request_failed");
  assert.equal(chat.reply.includes("private-invalid-json"), false);
});

test("a valid cancellation acknowledges the same request", async (t) => {
  t.mock.method(globalThis, "fetch", async (_input: string | URL | Request, init?: RequestInit) => {
    assert.deepEqual(JSON.parse(String(init?.body)), {
      request_id: "cancel-ok", tool_name: "create_task", reason: "user_cancelled",
    });
    return response({ status: "cancelled", request_id: "cancel-ok", audit_id: "audit-fixture" });
  });
  const result = await cancelToolProposal("cancel-ok", "create_task", "user_cancelled");
  assert.equal(result.synced, true);
  assert.equal(result.message, "Cancellation confirmed by the server.");
});

for (const body of [
  { status: "cancelled", request_id: "another-request" },
  { success: true, request_id: "cancel-unknown" },
  { status: "executed", request_id: "cancel-unknown" },
]) {
  test(`unverified cancellation response stays unconfirmed: ${JSON.stringify(body)}`, async (t) => {
    t.mock.method(globalThis, "fetch", async () => response(body));
    const result = await cancelToolProposal("cancel-unknown", "create_task");
    assert.equal(result.synced, false);
    assert.match(result.message, /not confirmed/i);
    assert.equal(result.message.includes("Nothing changed"), false);
  });
}

test("a cancellation conflict cannot report that nothing changed", async (t) => {
  t.mock.method(globalThis, "fetch", async () => response({ detail: "already_executed" }, 409));
  const result = await cancelToolProposal("cancel-conflict", "create_task");
  assert.equal(result.synced, false);
  assert.match(result.message, /unconfirmed/i);
  assert.match(result.message, /already finished/i);
});

test("unacknowledged cancellation retains the original uncertain-execution approval", async (t) => {
  let approvals = 0;
  let executions = 0;
  t.mock.method(globalThis, "fetch", async (input: string | URL | Request, init?: RequestInit) => {
    if (String(input).endsWith("/approve")) {
      approvals++;
      return response({ request_id: "cancel-retry-bound", approval_token: "original-bound-token", expires_at: "2099-01-01" });
    }
    if (String(input).endsWith("/cancel")) return response({}, 503);
    executions++;
    assert.equal(JSON.parse(String(init?.body)).approval_token, "original-bound-token");
    if (executions === 1) throw new TypeError("Connection interrupted after send");
    return response({ success: true, request_id: "cancel-retry-bound", tool_name: "create_task", message: "Saved", was_duplicate: true });
  });
  const params = { request_id: "cancel-retry-bound", tool_name: "create_task", arguments: { title: "Once" }, arguments_hash: "b".repeat(64), confirmed: true };
  assert.equal((await executeToolProposal(params)).success, false);
  assert.equal((await cancelToolProposal(params.request_id, params.tool_name)).synced, false);
  assert.equal((await executeToolProposal(params)).was_duplicate, true);
  assert.equal(approvals, 1);
  assert.equal(executions, 2);
});
