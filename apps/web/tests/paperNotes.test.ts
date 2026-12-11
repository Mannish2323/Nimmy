import test from "node:test";
import assert from "node:assert/strict";
import { ApiRequestError, type ToolProposal } from "../src/lib/api.ts";
import { fetchPaperNotes, preparePaperNote, saveReviewedPaperNote } from "../src/lib/paperNotes.ts";

const response = (value: unknown, status = 200) => new Response(JSON.stringify(value), {
  status, headers: { "Content-Type": "application/json" },
});
const proposal = (requestId: string, title = "A note", content = "Reviewed content"): ToolProposal => ({
  request_id: requestId,
  tool_name: "create_note",
  intent: "create_note",
  arguments: { title, content },
  arguments_hash: "c".repeat(64),
  expires_at: "2099-01-01T00:00:00Z",
  risk_level: "persistent",
  requires_confirmation: true,
  execution_supported: true,
  summary: "Review the exact note.",
});

test("preparing a note creates a server review without approval or execution", async (t) => {
  const draft = { title: "  A note  ", content: "  Reviewed content  " };
  const fetch = t.mock.method(globalThis, "fetch", async (input: string | URL | Request, init?: RequestInit) => {
    assert.match(String(input), /\/tools\/proposals$/);
    assert.deepEqual(JSON.parse(String(init?.body)), {
      tool_name: "create_note", arguments: { title: "A note", content: "Reviewed content" }, source: "manual",
    });
    return response(proposal("note-prepare"));
  });
  const review = await preparePaperNote(draft);
  assert.equal(fetch.mock.callCount(), 1);
  assert.deepEqual(review.draft, { title: "A note", content: "Reviewed content" });
  assert.deepEqual(draft, { title: "  A note  ", content: "  Reviewed content  " });
});

test("blank and oversized note drafts never send a request", async (t) => {
  const fetch = t.mock.method(globalThis, "fetch", async () => { throw new Error("Unexpected request"); });
  await assert.rejects(preparePaperNote({ title: "", content: "   " }), ApiRequestError);
  await assert.rejects(preparePaperNote({ title: "x".repeat(501), content: "Keep" }), ApiRequestError);
  await assert.rejects(preparePaperNote({ title: "Keep", content: "🙂".repeat(20001) }), ApiRequestError);
  assert.equal(fetch.mock.callCount(), 0);
});

test("a changed or unsupported proposal cannot become a note review", async (t) => {
  const fetch = t.mock.method(globalThis, "fetch", async () => response(proposal("note-changed", "A note", "Different content")));
  await assert.rejects(preparePaperNote({ title: "A note", content: "Reviewed content" }), /does not match your draft/);
  fetch.mock.mockImplementation(async () => response({ ...proposal("note-unsupported"), execution_supported: false }));
  await assert.rejects(preparePaperNote({ title: "A note", content: "Reviewed content" }), /does not match your draft/);
  assert.equal(fetch.mock.callCount(), 2);
});

test("confirmation uses the reviewed note and reloads real server records", async (t) => {
  const calls: string[] = [];
  const saved = { id: "saved-note-1", title: "A note", content: "Reviewed content", created_at: "2026-12-11T10:00:00Z" };
  let persisted = false;
  t.mock.method(globalThis, "fetch", async (input: string | URL | Request, init?: RequestInit) => {
    const url = String(input);
    calls.push(url);
    if (url.endsWith("/proposals")) return response(proposal("note-save"));
    if (url.endsWith("/approve")) return response({ request_id: "note-save", approval_token: "note-bound-nonce", expires_at: "2099-01-01" });
    if (url.endsWith("/execute")) {
      assert.deepEqual(JSON.parse(String(init?.body)), {
        request_id: "note-save", tool_name: "create_note", arguments: { title: "A note", content: "Reviewed content" },
        confirmed: true, source: "manual", approval_token: "note-bound-nonce",
      });
      persisted = true;
      return response({ success: true, request_id: "note-save", tool_name: "create_note", record_id: saved.id, message: "Note saved.", was_duplicate: false, data: saved });
    }
    assert.match(url, /\/tools\/agenda$/);
    return response({ reminders: [], calendar_events: [], notes: persisted ? [saved] : [] });
  });
  assert.deepEqual(await fetchPaperNotes(), []);
  const review = await preparePaperNote({ title: "A note", content: "Reviewed content" });
  assert.equal(persisted, false);
  assert.equal((await saveReviewedPaperNote(review)).record_id, saved.id);
  assert.deepEqual(await fetchPaperNotes(), [saved]);
  assert.equal(calls.filter((url) => url.endsWith("/approve")).length, 1);
});

test("an uncertain note save preserves the draft, request and approval on retry", async (t) => {
  const calls: string[] = [];
  let executions = 0;
  t.mock.method(globalThis, "fetch", async (input: string | URL | Request, init?: RequestInit) => {
    const url = String(input);
    calls.push(url);
    if (url.endsWith("/proposals")) return response(proposal("note-retry"));
    if (url.endsWith("/approve")) return response({ request_id: "note-retry", approval_token: "retry-original", expires_at: "2099-01-01" });
    executions++;
    assert.equal(JSON.parse(String(init?.body)).approval_token, "retry-original");
    if (executions === 1) throw new TypeError("Disconnected after execution might have started");
    return response({ success: true, request_id: "note-retry", tool_name: "create_note", record_id: "saved-once", message: "Note already saved.", was_duplicate: true });
  });
  const draft = { title: "A note", content: "Reviewed content" };
  const review = await preparePaperNote(draft);
  assert.equal((await saveReviewedPaperNote(review)).success, false);
  assert.deepEqual(review.draft, draft);
  assert.equal((await saveReviewedPaperNote(review)).was_duplicate, true);
  assert.equal(calls.filter((url) => url.endsWith("/proposals")).length, 1);
  assert.equal(calls.filter((url) => url.endsWith("/approve")).length, 1);
});

test("auth failure leaves the input draft intact and never attempts execution", async (t) => {
  const draft = { title: "Private note", content: "Keep my draft" };
  const fetch = t.mock.method(globalThis, "fetch", async (input: string | URL | Request) => {
    assert.match(String(input), /\/proposals$/);
    return response({}, 401);
  });
  await assert.rejects(preparePaperNote(draft), (error: unknown) => error instanceof ApiRequestError && error.code === "authentication_required");
  assert.deepEqual(draft, { title: "Private note", content: "Keep my draft" });
  assert.equal(fetch.mock.callCount(), 1);
});

test("a changed review cannot send approval or execution", async (t) => {
  const fetch = t.mock.method(globalThis, "fetch", async () => { throw new Error("Unexpected request"); });
  await assert.rejects(saveReviewedPaperNote({
    draft: { title: "A note", content: "Edited after review" }, proposal: proposal("note-edited"),
  }), /does not match your draft/);
  assert.equal(fetch.mock.callCount(), 0);
});

test("an execution response without its saved record cannot claim a saved note", async (t) => {
  let recordId: string | undefined;
  t.mock.method(globalThis, "fetch", async (input: string | URL | Request) => {
    if (String(input).endsWith("/approve")) return response({ request_id: "note-unconfirmed", approval_token: "unconfirmed-token", expires_at: "2099-01-01" });
    return response({ success: true, request_id: "note-unconfirmed", tool_name: "create_note", message: "Saved", was_duplicate: false, record_id: recordId });
  });
  const review = { draft: { title: "A note", content: "Reviewed content" }, proposal: proposal("note-unconfirmed") };
  for (recordId of [undefined, "", "   "]) {
    await assert.rejects(saveReviewedPaperNote(review), /did not identify the saved note/);
  }
  assert.equal(review.draft.content, "Reviewed content");
});

test("invalid agenda data is an error rather than sample notes or an empty success", async (t) => {
  t.mock.method(globalThis, "fetch", async () => response({ notes: [{ id: "bad", title: "Bad", content: "Data", created_at: "not-a-date" }] }));
  await assert.rejects(fetchPaperNotes(), /unreadable notes/);
});
