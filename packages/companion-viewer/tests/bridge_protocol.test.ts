import assert from "node:assert/strict";
import test from "node:test";
import { createViewerBridge, normalizeUpdate, statusMessage, type ViewerRuntimeHandle, type ViewerSettings } from "../src/protocol.ts";

function fixture() {
  const updates: Partial<ViewerSettings>[] = [];
  const rotations: number[] = [];
  const zooms: number[] = [];
  let resets = 0;
  let disposals = 0;
  const runtime: ViewerRuntimeHandle = {
    update: (settings) => { updates.push({ ...settings }); },
    rotate: (delta) => { rotations.push(delta); },
    zoom: (delta) => { zooms.push(delta); },
    resetView: () => { resets += 1; },
    dispose: () => { disposals += 1; },
  };
  return { runtime, updates, rotations, zooms, resets: () => resets, disposals: () => disposals };
}

test("an unattached viewer starts inactive and retains the latest hidden-route state", () => {
  const bridge = createViewerBridge();
  assert.equal(bridge.getSettings().active, false);
  bridge.commands.update({ active: true, state: "speaking", audioLevel: 0.6 });
  bridge.commands.update({ active: false, powerSave: true });
  const app = fixture();
  bridge.attach(app.runtime);
  assert.deepEqual(app.updates, [{
    state: "speaking", audioLevel: 0.6, motionEnabled: true, active: false, powerSave: true,
  }]);
});

test("only explicitly supported state fields reach the runtime", () => {
  const bridge = createViewerBridge();
  const app = fixture();
  bridge.attach(app.runtime);
  bridge.commands.update({ state: "listening", audioLevel: 25, transcript: "private", token: "secret", modelUrl: "https://invalid.example/model.glb", active: "yes" });
  assert.deepEqual(app.updates.at(-1), { state: "listening", audioLevel: 1 });
  assert.equal(bridge.getSettings().active, false);
  assert.deepEqual(normalizeUpdate({ audioLevel: -3, motionEnabled: false, powerSave: true }), { audioLevel: 0, motionEnabled: false, powerSave: true });
});

test("malformed values and inherited flags cannot enable the viewer", () => {
  const bridge = createViewerBridge();
  const app = fixture();
  bridge.attach(app.runtime);
  for (const value of [null, [], 8, "speaking", { state: "error", audioLevel: Number.NaN }, { audioLevel: Infinity }, Object.create({ active: true })]) {
    bridge.commands.update(value);
  }
  assert.equal(app.updates.length, 1);
  assert.equal(bridge.getSettings().active, false);
});

test("manual camera commands are finite, bounded and preserve zoom direction", () => {
  const bridge = createViewerBridge();
  const app = fixture();
  bridge.attach(app.runtime);
  bridge.commands.rotate(15);
  bridge.commands.rotate(-100000);
  bridge.commands.rotate(Number.NaN);
  bridge.commands.rotate("15");
  bridge.commands.zoom(0.15);
  bridge.commands.zoom(-100000);
  bridge.commands.zoom(Infinity);
  bridge.commands.resetView();
  assert.deepEqual(app.rotations, [15, -180]);
  assert.deepEqual(app.zooms, [0.15, -1]);
  assert.equal(app.resets(), 1);
});

test("disposal is one-shot and prevents subsequent updates and camera actions", () => {
  const bridge = createViewerBridge();
  const app = fixture();
  bridge.attach(app.runtime);
  bridge.commands.dispose();
  bridge.commands.dispose();
  bridge.commands.update({ active: true });
  bridge.commands.rotate(15);
  bridge.commands.zoom(0.2);
  bridge.commands.resetView();
  assert.equal(app.disposals(), 1);
  assert.equal(app.updates.length, 1);
  assert.equal(app.rotations.length, 0);
  assert.equal(app.zooms.length, 0);
  assert.equal(app.resets(), 0);
  assert.equal(bridge.isDisposed(), true);
});

test("a late runtime is disposed instead of attaching after native view closure", () => {
  const bridge = createViewerBridge();
  bridge.commands.dispose();
  const app = fixture();
  bridge.attach(app.runtime);
  assert.equal(app.disposals(), 1);
  assert.equal(app.updates.length, 0);
});

test("duplicate attachment cannot replace an active runtime or leak a new handle", () => {
  const bridge = createViewerBridge();
  const first = fixture();
  const second = fixture();
  bridge.attach(first.runtime);
  bridge.attach(first.runtime);
  bridge.attach(second.runtime);
  bridge.commands.rotate(5);
  assert.equal(first.updates.length, 1);
  assert.deepEqual(first.rotations, [5]);
  assert.equal(second.disposals(), 1);
});

test("runtime failure reports a generic boundary without exposing thrown content", () => {
  const failures: string[] = [];
  const bridge = createViewerBridge(() => { failures.push(statusMessage("error")!); });
  const app = fixture();
  app.runtime.rotate = () => { throw new Error("private transcript and token"); };
  bridge.attach(app.runtime);
  bridge.commands.rotate(10);
  assert.deepEqual(failures, ['{"type":"error","message":"viewer_unavailable"}']);
});

test("status payloads are fixed and fit the native 256-byte limit", () => {
  for (const status of ["loading", "ready", "error"]) {
    const message = statusMessage(status)!;
    assert.ok(Buffer.byteLength(message, "utf8") <= 256);
    assert.deepEqual(Object.keys(JSON.parse(message)).sort(), status === "error" ? ["message", "type"] : ["type"]);
  }
  assert.equal(statusMessage("private user content"), null);
  assert.equal(statusMessage({ type: "ready" }), null);
});

test("returned settings cannot mutate the pending native state", () => {
  const bridge = createViewerBridge();
  const snapshot = bridge.getSettings();
  snapshot.active = true;
  snapshot.audioLevel = 1;
  const app = fixture();
  bridge.attach(app.runtime);
  assert.equal(app.updates[0].active, false);
  assert.equal(app.updates[0].audioLevel, 0);
});
