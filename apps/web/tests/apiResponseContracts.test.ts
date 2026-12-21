import test from "node:test";
import assert from "node:assert/strict";
import {
  checkToolProposalOutcome,
  executeToolProposal,
  sendChatMessage,
  type ToolProposal,
} from "../src/lib/api.ts";

const response = (value: unknown) => new Response(JSON.stringify(value), {
  headers: { "Content-Type": "application/json" },
});
const validChat = {
  reply: "A verified response", role: "assistant", intent: "general_conversation",
  session_id: "contract-session", timestamp: "2026-12-11T12:00:00Z", tool_calls: [], tool_proposals: [],
};
const proposal: ToolProposal = {
  request_id: "status-original", tool_name: "create_note", intent: "create_note",
  arguments: { title: "Exact note", content: "Reviewed text" }, arguments_hash: "e".repeat(64),
  risk_level: "persistent", requires_confirmation: true, summary: "Review exact note",
};
const statusBase = {
  request_id: proposal.request_id, tool_name: proposal.tool_name,
  arguments: proposal.arguments, arguments_hash: proposal.arguments_hash,
};
const validResult = {
  success: true, request_id: proposal.request_id, tool_name: proposal.tool_name,
  message: "Note saved", record_id: "saved-note", was_duplicate: false,
};

test("only a valid assistant response for this session is labeled live", async (t) => {
  const fetch = t.mock.method(globalThis, "fetch", async () => response(validChat));
  const messages = [{ role: "user" as const, content: "Question" }];
  assert.equal((await sendChatMessage(messages, "contract-session")).transport_mode, "live_ai_brain");
  for (const body of [
    {}, null, { ...validChat, reply: 123 }, { ...validChat, role: "user" },
    { ...validChat, session_id: "other-session" }, { ...validChat, tool_calls: {} },
    { ...validChat, tool_proposals: [{ ...proposal, requires_confirmation: "false" }] },
  ]) {
    fetch.mock.mockImplementation(async () => response(body));
    const result = await sendChatMessage(messages, "contract-session");
    assert.equal(result.transport_mode, "request_failed");
    assert.equal(result.error?.code, "invalid_response");
    assert.deepEqual(result.tool_proposals, []);
  }
});

test("malformed or unrelated execution responses cannot claim success", async (t) => {
  let currentId = "";
  let invalidBody: unknown;
  t.mock.method(globalThis, "fetch", async (input: string | URL | Request) => {
    if (String(input).endsWith("/approve")) {
      return response({ request_id: currentId, approval_token: "bound-fixture-nonce", expires_at: "2099-01-01" });
    }
    return response(invalidBody);
  });
  const changes: unknown[] = [
    { success: "false" }, { request_id: "other-request" }, { tool_name: "delete_memory" },
    { message: null }, { was_duplicate: "false" }, null,
  ];
  for (const [index, change] of changes.entries()) {
    currentId = `invalid-execution-${index}`;
    invalidBody = change === null ? null : { ...validResult, request_id: currentId, ...(change as object) };
    const result = await executeToolProposal({
      request_id: currentId, tool_name: "create_note", arguments: proposal.arguments,
      arguments_hash: proposal.arguments_hash, confirmed: true,
    });
    assert.equal(result.success, false);
    assert.match(result.message, /unconfirmed/i);
    assert.equal(result.request_id, currentId);
  }
});

test("a non-string approval token never reaches execution", async (t) => {
  const fetch = t.mock.method(globalThis, "fetch", async (input: string | URL | Request) => {
    assert.match(String(input), /approve$/);
    return response({ request_id: "bad-approval-token", approval_token: { token: "invalid" }, expires_at: "2099-01-01" });
  });
  const result = await executeToolProposal({
    request_id: "bad-approval-token", tool_name: "create_note", arguments: proposal.arguments,
    arguments_hash: proposal.arguments_hash, confirmed: true,
  });
  assert.equal(result.success, false);
  assert.equal(fetch.mock.callCount(), 1);
});

test("checking an exact review recovers final and pending states with GET only", async (t) => {
  let body: unknown;
  const fetch = t.mock.method(globalThis, "fetch", async (input: string | URL | Request, init?: RequestInit) => {
    assert.equal(String(input).endsWith("/tools/proposals/status-original"), true);
    assert.equal(init?.method, undefined);
    assert.equal(init?.body, undefined);
    return response(body);
  });
  for (const [serverState, expectedState, result] of [
    ["executed", "executed", validResult],
    ["canceled", "cancelled", { audit_id: "cancel-audit" }],
    ["failed", "failed", { ...validResult, success: false, record_id: null, message: "No note committed" }],
    ["pending", "pending", null],
    ["approved", "pending", null],
  ] as const) {
    body = { ...statusBase, state: serverState, result };
    assert.equal((await checkToolProposalOutcome(proposal)).state, expectedState);
  }
  assert.equal(fetch.mock.callCount(), 5);
});

test("status from another request, tool, hash or arguments stays unconfirmed", async (t) => {
  let body: unknown;
  t.mock.method(globalThis, "fetch", async () => response(body));
  for (const change of [
    { request_id: "other-review" }, { tool_name: "create_task" },
    { arguments_hash: "f".repeat(64) }, { arguments: { ...proposal.arguments, content: "Changed" } },
  ]) {
    body = { ...statusBase, state: "canceled", ...change };
    assert.equal((await checkToolProposalOutcome(proposal)).state, "unconfirmed");
  }
});

test("unverified status result cannot establish that execution succeeded", async (t) => {
  let body: unknown;
  t.mock.method(globalThis, "fetch", async () => response(body));
  for (const result of [{ ...validResult, success: "false" }, { ...validResult, request_id: "other" }, null]) {
    body = { ...statusBase, state: "executed", result };
    assert.equal((await checkToolProposalOutcome(proposal)).state, "unconfirmed");
  }
  body = { ...statusBase, state: "local_reported", result: { verification: "client_reported_only" } };
  assert.equal((await checkToolProposalOutcome(proposal)).state, "unconfirmed");
});

test("a status check without the original review hash sends no request", async (t) => {
  const fetch = t.mock.method(globalThis, "fetch", async () => { throw new Error("Unexpected request"); });
  assert.equal((await checkToolProposalOutcome({ ...proposal, arguments_hash: null })).state, "unconfirmed");
  assert.equal(fetch.mock.callCount(), 0);
});
