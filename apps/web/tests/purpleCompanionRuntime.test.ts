import test, { type TestContext } from "node:test";
import assert from "node:assert/strict";
import * as THREE from "three";
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js";
import {
  companionFraming, createPurpleCompanion, disposeCompanionObject, validateEmbeddedGlb,
  type PurpleCompanionDependencies, type PurpleCompanionOptions, type PurpleCompanionStatus,
} from "../src/lib/purpleCompanionRuntime.ts";

function glb(patch: Record<string, unknown> = {}) {
  const data = {
    asset: { version: "2.0" }, scene: 0, scenes: [{ nodes: [0] }], nodes: [{ mesh: 0 }],
    meshes: [{ primitives: [{ attributes: { POSITION: 0 }, material: 0 }] }],
    materials: [{ pbrMetallicRoughness: { baseColorFactor: [0.55, 0.1, 0.8, 1], metallicFactor: 0.1, roughnessFactor: 0.6 } }],
    accessors: [{ bufferView: 0, componentType: 5126, count: 3, type: "VEC3", min: [-0.5, 0, 0], max: [0.5, 1, 0] }],
    bufferViews: [{ buffer: 0, byteOffset: 0, byteLength: 36 }], buffers: [{ byteLength: 36 }],
    ...patch,
  };
  const json = new TextEncoder().encode(JSON.stringify(data));
  const paddedLength = Math.ceil(json.length / 4) * 4;
  const output = new ArrayBuffer(20 + paddedLength + 8 + 36);
  const bytes = new Uint8Array(output);
  const header = new DataView(output);
  header.setUint32(0, 0x46546c67, true); header.setUint32(4, 2, true); header.setUint32(8, output.byteLength, true);
  header.setUint32(12, paddedLength, true); header.setUint32(16, 0x4e4f534a, true);
  bytes.fill(32, 20, 20 + paddedLength); bytes.set(json, 20);
  header.setUint32(20 + paddedLength, 36, true); header.setUint32(24 + paddedLength, 0x004e4942, true);
  new Float32Array(output, 28 + paddedLength).set([-0.5, 0, 0, 0.5, 0, 0, 0, 1, 0]);
  return output;
}

class FakeMedia extends EventTarget {
  matches = false;
  change(matches: boolean) { this.matches = matches; this.dispatchEvent(Object.assign(new Event("change"), { matches })); }
}

class FakeWindow extends EventTarget {
  devicePixelRatio = 3;
  media = new FakeMedia();
  frames = new Map<number, FrameRequestCallback>();
  nextId = 0;
  matchMedia() { return this.media; }
  requestAnimationFrame(callback: FrameRequestCallback) { const id = ++this.nextId; this.frames.set(id, callback); return id; }
  cancelAnimationFrame(id: number) { this.frames.delete(id); }
  tick(now: number) { const frames = [...this.frames.values()]; this.frames.clear(); for (const callback of frames) callback(now); }
}

class FakeCanvas extends EventTarget {
  style = {};
  dataset = {};
  parent: FakeContainer | null = null;
  setAttribute() {}
  remove() { if (this.parent) this.parent.children = this.parent.children.filter((child) => child !== this); this.parent = null; }
}

class FakeDocument extends EventTarget {
  hidden = false;
  defaultView = new FakeWindow();
}

class FakeContainer {
  ownerDocument = new FakeDocument();
  children: unknown[] = ["caller-owned poster"];
  width = 400;
  height = 400;
  appendChild(canvas: FakeCanvas) { this.children.push(canvas); canvas.parent = this; }
  getBoundingClientRect() { return { width: this.width, height: this.height }; }
}

function mesh() {
  const geometry = new THREE.BoxGeometry(0.5, 1, 0.3);
  const material = new THREE.MeshStandardMaterial({ color: 0x8844bb, metalness: 0.2, roughness: 0.6 });
  return new THREE.Mesh(geometry, material);
}

function harness(t: TestContext, initial: Partial<PurpleCompanionOptions> = {}) {
  const container = new FakeContainer();
  const window = container.ownerDocument.defaultView;
  const model = mesh();
  const canvas = new FakeCanvas();
  const statuses: PurpleCompanionStatus[] = [];
  const renders: { zoom: number; rotation: number; scale: number; top: number; material: THREE.Material }[] = [];
  const pixels: number[] = [];
  let rendererDisposals = 0;
  let contextLosses = 0;
  let geometryDisposals = 0;
  let environmentDisposals = 0;
  let resize: (() => void) | null = null;
  let intersection: ((visible: boolean) => void) | null = null;
  let observerDisposals = 0;
  let signal: AbortSignal | null = null;
  model.geometry.addEventListener("dispose", () => geometryDisposals++);
  const originalResize = Object.getOwnPropertyDescriptor(globalThis, "ResizeObserver");
  const originalIntersection = Object.getOwnPropertyDescriptor(globalThis, "IntersectionObserver");
  Object.defineProperty(globalThis, "ResizeObserver", { configurable: true, value: class {
    constructor(callback: () => void) { resize = callback; }
    observe() {} disconnect() { observerDisposals++; }
  } });
  Object.defineProperty(globalThis, "IntersectionObserver", { configurable: true, value: class {
    constructor(callback: IntersectionObserverCallback) { intersection = (visible) => callback([{ target: container, isIntersecting: visible } as unknown as IntersectionObserverEntry], this as unknown as IntersectionObserver); }
    observe() {} disconnect() { observerDisposals++; }
  } });
  const deps: PurpleCompanionDependencies = {
    createRenderer: () => ({
      domElement: canvas as unknown as HTMLCanvasElement,
      setPixelRatio: (ratio) => { pixels.push(ratio); }, setSize: () => {},
      render(scene, camera) {
        const orthographic = camera as THREE.OrthographicCamera;
        const pivot = scene.children.find((child) => child instanceof THREE.Group)!;
        renders.push({ zoom: orthographic.zoom, rotation: pivot.rotation.y, scale: pivot.scale.x, top: orthographic.top, material: model.material });
      },
      dispose: () => { rendererDisposals++; }, forceContextLoss: () => { contextLosses++; },
    }),
    decode: async () => model,
    environment: () => ({ texture: new THREE.Texture(), dispose: () => { environmentDisposals++; } }),
    fetch: async (_url, init) => { signal = init?.signal ?? null; return new Response(glb()); },
  };
  const handle = createPurpleCompanion(container as unknown as HTMLElement, { modelUrl: "/models/local.glb", state: "idle", ...initial, onStatus: (status) => statuses.push(status) }, deps);
  t.after(() => {
    handle.dispose();
    if (originalResize) Object.defineProperty(globalThis, "ResizeObserver", originalResize); else Reflect.deleteProperty(globalThis, "ResizeObserver");
    if (originalIntersection) Object.defineProperty(globalThis, "IntersectionObserver", originalIntersection); else Reflect.deleteProperty(globalThis, "IntersectionObserver");
  });
  return {
    container, window, model, canvas, statuses, renders, pixels, deps, handle,
    resize: () => resize!(), intersection: (visible: boolean) => intersection!(visible),
    get signal() { return signal; },
    get disposed() { return { rendererDisposals, contextLosses, geometryDisposals, environmentDisposals, observerDisposals }; },
  };
}

const settle = () => new Promise<void>((resolve) => setImmediate(resolve));

test("an embedded GLB loads with the real loader and preserves its material", async () => {
  const bytes = glb();
  validateEmbeddedGlb(bytes);
  const loaded = await new GLTFLoader().parseAsync(bytes, "");
  const triangle = loaded.scene.children[0] as THREE.Mesh;
  assert.equal(triangle.geometry.getAttribute("position").count, 3);
  const material = triangle.material as THREE.MeshStandardMaterial;
  assert.equal(material.color.r, 0.55);
  assert.equal(material.roughness, 0.6);
  disposeCompanionObject(loaded.scene);
});

test("malformed, oversized, external-resource and decoder-dependent assets are rejected", () => {
  assert.throws(() => validateEmbeddedGlb(new ArrayBuffer(19)));
  assert.throws(() => validateEmbeddedGlb(new ArrayBuffer(12 * 1024 * 1024 + 1)));
  const badHeader = glb(); new DataView(badHeader).setUint32(8, 1, true);
  assert.throws(() => validateEmbeddedGlb(badHeader));
  assert.throws(() => validateEmbeddedGlb(glb({ buffers: [{ uri: "https://other.test/private.bin" }] })));
  assert.throws(() => validateEmbeddedGlb(glb({ images: [{ uri: "file:///private.png" }] })));
  for (const extension of ["EXT_meshopt_compression", "KHR_draco_mesh_compression", "KHR_texture_basisu"]) {
    assert.throws(() => validateEmbeddedGlb(glb({ extensionsRequired: [extension] })));
  }
});

test("full-body framing fits tall, wide and narrow surfaces with turning room", () => {
  for (const aspect of [0.4, 1, 2]) {
    const fit = companionFraming(new THREE.Vector3(0.6, 1, 0.4), aspect);
    assert.ok(fit.height >= 1.13 - 1e-9);
    assert.ok(fit.width >= Math.hypot(0.6, 0.4) * 1.13 - 1e-9);
    assert.equal(fit.width / fit.height, aspect);
  }
  assert.deepEqual(companionFraming(new THREE.Vector3(1, 1, 1), 0), companionFraming(new THREE.Vector3(1, 1, 1), 1));
});

test("inactive startup returns a handle immediately, draws once and supports bounded view controls", async (t) => {
  const h = harness(t, { active: false });
  assert.equal(typeof h.handle.dispose, "function");
  assert.equal(h.container.children.length, 2);
  await settle();
  assert.deepEqual(h.statuses, ["loading", "ready"]);
  assert.equal(h.renders.length, 1);
  assert.equal(h.window.frames.size, 0);
  assert.equal(h.model.material.color.getHex(), 0x8844bb);
  assert.equal(h.model.material.roughness, 0.6);
  assert.equal(h.model.position.y, 0.5);
  h.handle.rotate(90); assert.ok(Math.abs(h.renders.at(-1)!.rotation - Math.PI / 2) < 1e-8);
  h.handle.zoom(1); assert.equal(h.renders.at(-1)!.zoom, 2);
  h.handle.zoom(-100); assert.equal(h.renders.at(-1)!.zoom, 0.7);
  h.handle.rotate(NaN); h.handle.zoom(Infinity);
  h.handle.resetView(); assert.equal(h.renders.at(-1)!.zoom, 1); assert.equal(h.renders.at(-1)!.rotation, 0);
  assert.equal(h.window.frames.size, 0);
});

test("reduced motion, inactivity, hidden document and offscreen/zero-size surfaces stop all animation frames", async (t) => {
  const h = harness(t);
  await settle(); assert.equal(h.window.frames.size, 1);
  h.window.tick(100); h.window.media.change(true);
  assert.equal(h.window.frames.size, 0); assert.equal(h.renders.at(-1)!.rotation, 0);
  h.window.media.change(false); assert.equal(h.window.frames.size, 1);
  h.handle.update({ motionEnabled: false }); assert.equal(h.window.frames.size, 0);
  h.handle.update({ motionEnabled: true, active: false }); assert.equal(h.window.frames.size, 0);
  h.handle.update({ active: true }); assert.equal(h.window.frames.size, 1);
  h.container.ownerDocument.hidden = true; h.container.ownerDocument.dispatchEvent(new Event("visibilitychange"));
  const hiddenDraws = h.renders.length;
  h.handle.rotate(30); h.handle.zoom(0.15); h.handle.update({ state: "speaking", audioLevel: 1 });
  assert.equal(h.window.frames.size, 0); assert.equal(h.renders.length, hiddenDraws);
  h.container.ownerDocument.hidden = false; h.container.ownerDocument.dispatchEvent(new Event("visibilitychange"));
  assert.equal(h.window.frames.size, 1);
  h.intersection(false); assert.equal(h.window.frames.size, 0);
  h.intersection(true); assert.equal(h.window.frames.size, 1);
  h.container.width = 0; h.resize(); assert.equal(h.window.frames.size, 0);
  h.container.width = 400; h.resize(); assert.equal(h.window.frames.size, 1);
});

test("frequent audio updates cannot bypass the frame cap; battery saver lowers DPR and draw frequency", async (t) => {
  const h = harness(t, { state: "speaking" }); await settle();
  assert.equal(h.pixels.at(-1), 1.5);
  const before = h.renders.length;
  for (let i = 0; i < 60; i++) h.handle.update({ audioLevel: i / 60 });
  assert.equal(h.renders.length, before);
  h.window.tick(0); h.window.tick(16); h.window.tick(32); h.window.tick(48);
  assert.equal(h.renders.length, before + 2);
  h.handle.update({ powerSave: true, audioLevel: 50 }); assert.equal(h.pixels.at(-1), 1);
  const reducedBefore = h.renders.length;
  h.window.tick(70); h.window.tick(95); h.window.tick(115);
  assert.equal(h.renders.length, reducedBefore + 1);
  assert.equal(h.renders.at(-1)!.scale, 1.018);
});

test("dispose aborts loading, releases owned resources exactly once and preserves caller poster", async (t) => {
  const h = harness(t); await settle();
  h.handle.dispose(); h.handle.dispose();
  assert.equal(h.signal?.aborted, true);
  assert.deepEqual(h.container.children, ["caller-owned poster"]);
  assert.equal(h.window.frames.size, 0);
  assert.deepEqual(h.disposed, { rendererDisposals: 1, contextLosses: 1, geometryDisposals: 1, environmentDisposals: 1, observerDisposals: 2 });
  const draws = h.renders.length;
  h.window.media.change(false); h.window.dispatchEvent(new Event("resize")); h.handle.rotate(30); h.handle.update({ active: true });
  assert.equal(h.renders.length, draws); assert.equal(h.window.frames.size, 0);
});

test("late decoded resources are disposed after unmount without reporting ready", async (t) => {
  const h = harness(t); h.handle.dispose(); await settle();
  const late = mesh(); let freed = 0; late.geometry.addEventListener("dispose", () => freed++);
  let finish: ((model: THREE.Object3D) => void) | undefined;
  h.deps.decode = () => new Promise((resolve) => { finish = resolve; });
  const statuses: PurpleCompanionStatus[] = [];
  const viewer = createPurpleCompanion(h.container as unknown as HTMLElement, { modelUrl: "/late.glb", state: "idle", onStatus: (status) => statuses.push(status) }, h.deps);
  await settle(); assert.ok(finish);
  viewer.dispose(); finish(late); await settle();
  assert.equal(freed, 1); assert.deepEqual(statuses, ["loading"]);
  assert.deepEqual(h.container.children, ["caller-owned poster"]);
});

test("a second viewer in the same container disposes the first before allocating one canvas", async (t) => {
  const h = harness(t); await settle();
  const next = mesh(); h.deps.decode = async () => next;
  const viewer = createPurpleCompanion(h.container as unknown as HTMLElement, { modelUrl: "/new.glb", state: "idle" }, h.deps);
  t.after(() => viewer.dispose());
  assert.equal(h.disposed.rendererDisposals, 1); assert.equal(h.container.children.length, 2);
  await settle(); assert.equal(h.container.children.length, 2); assert.equal(h.window.frames.size, 1);
  h.handle.dispose(); assert.equal(h.window.frames.size, 1);
});

test("context loss reports error, retains poster, and stops the disposed renderer", async (t) => {
  const h = harness(t); await settle();
  const lost = new Event("webglcontextlost", { cancelable: true }); h.canvas.dispatchEvent(lost); await settle();
  assert.equal(lost.defaultPrevented, true);
  assert.deepEqual(h.statuses, ["loading", "ready", "error"]);
  assert.equal(h.window.frames.size, 0); assert.equal(h.disposed.rendererDisposals, 1);
  assert.deepEqual(h.container.children, ["caller-owned poster"]);
});

test("HTTP failure and invalid model fail closed without calling the decoder", async (t) => {
  const h = harness(t); h.handle.dispose(); await settle();
  for (const response of [new Response("missing", { status: 404 }), new Response("not a GLB")]) {
    let decoded = 0; const statuses: PurpleCompanionStatus[] = [];
    const deps = { ...h.deps, fetch: async () => response, decode: async () => { decoded++; return mesh(); } };
    const viewer = createPurpleCompanion(h.container as unknown as HTMLElement, { modelUrl: "/bad.glb", state: "idle", onStatus: (status) => statuses.push(status) }, deps);
    await settle(); viewer.dispose(); assert.equal(decoded, 0); assert.deepEqual(statuses, ["loading", "error"]);
    assert.deepEqual(h.container.children, ["caller-owned poster"]);
  }
});

test("first-frame failure reports error without a later false ready status", async (t) => {
  const h = harness(t); h.handle.dispose(); await settle();
  const createRenderer = h.deps.createRenderer;
  const statuses: PurpleCompanionStatus[] = [];
  const viewer = createPurpleCompanion(h.container as unknown as HTMLElement, { modelUrl: "/valid.glb", state: "idle", onStatus: (status) => statuses.push(status) }, {
    ...h.deps, decode: async () => mesh(),
    createRenderer: () => ({ ...createRenderer(), render: () => { throw new Error("GPU unavailable"); } }),
  });
  await settle(); viewer.dispose();
  assert.deepEqual(statuses, ["loading", "error"]);
  assert.equal(h.window.frames.size, 0); assert.deepEqual(h.container.children, ["caller-owned poster"]);
});

test("disposing during a pending fetch aborts it without posting an error after unmount", async (t) => {
  const h = harness(t); h.handle.dispose(); await settle();
  let aborted = false; const statuses: PurpleCompanionStatus[] = [];
  const viewer = createPurpleCompanion(h.container as unknown as HTMLElement, { modelUrl: "/pending.glb", state: "idle", onStatus: (status) => statuses.push(status) }, {
    ...h.deps,
    fetch: (_url, init) => new Promise((_resolve, reject) => {
      init?.signal?.addEventListener("abort", () => { aborted = true; reject(new DOMException("aborted", "AbortError")); });
    }),
  });
  await settle(); viewer.dispose(); await settle();
  assert.equal(aborted, true); assert.deepEqual(statuses, ["loading"]);
  assert.deepEqual(h.container.children, ["caller-owned poster"]);
});

test("streaming model byte budget stops and cancels an oversized body before decode", async (t) => {
  const h = harness(t); h.handle.dispose(); await settle();
  let cancelled = false; let decoded = false;
  const stream = new ReadableStream<Uint8Array>({ pull(controller) { controller.enqueue(new Uint8Array(7 * 1024 * 1024)); }, cancel() { cancelled = true; } });
  const statuses: PurpleCompanionStatus[] = [];
  const viewer = createPurpleCompanion(h.container as unknown as HTMLElement, { modelUrl: "/large.glb", state: "idle", onStatus: (status) => statuses.push(status) }, {
    ...h.deps, fetch: async () => new Response(stream), decode: async () => { decoded = true; return mesh(); },
  });
  await settle(); viewer.dispose();
  assert.equal(cancelled, true); assert.equal(decoded, false); assert.deepEqual(statuses, ["loading", "error"]);
});

test("shared geometries, materials, textures and decoded images are disposed only once", () => {
  const group = new THREE.Group(); const first = mesh(); let closed = 0;
  const image = { close() { closed++; } };
  const texture = new THREE.Texture(image as unknown as HTMLImageElement);
  first.material.map = texture; first.material.emissiveMap = texture;
  const second = new THREE.Mesh(first.geometry, first.material);
  group.add(first, second);
  const disposals = { geometry: 0, material: 0, texture: 0 };
  first.geometry.addEventListener("dispose", () => disposals.geometry++);
  first.material.addEventListener("dispose", () => disposals.material++);
  texture.addEventListener("dispose", () => disposals.texture++);
  disposeCompanionObject(group);
  assert.deepEqual(disposals, { geometry: 1, material: 1, texture: 1 }); assert.equal(closed, 1);
});
