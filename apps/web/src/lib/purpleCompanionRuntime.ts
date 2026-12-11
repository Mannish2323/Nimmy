import * as THREE from "three";
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js";
import { RoomEnvironment } from "three/addons/environments/RoomEnvironment.js";
import type { OrbState } from "./orbState.ts";

export type PurpleCompanionState = OrbState;
export type PurpleCompanionStatus = "loading" | "ready" | "error";

export interface PurpleCompanionUpdate {
  state?: PurpleCompanionState;
  audioLevel?: number;
  motionEnabled?: boolean;
  active?: boolean;
  powerSave?: boolean;
}

export interface PurpleCompanionOptions extends PurpleCompanionUpdate {
  modelUrl: string;
  state: PurpleCompanionState;
  onStatus?: (status: PurpleCompanionStatus, message?: string) => void;
}

export interface PurpleCompanionHandle {
  update: (update: PurpleCompanionUpdate) => void;
  rotate: (deltaDegrees: number) => void;
  /** Positive deltas zoom in exponentially; ±0.15 is a useful button step. */
  zoom: (delta: number) => void;
  resetView: () => void;
  dispose: () => void;
}

type Renderer = Pick<
  THREE.WebGLRenderer,
  "domElement" | "setPixelRatio" | "setSize" | "render" | "dispose" | "forceContextLoss"
>;

/** Rendering and decoding boundary, injected by tests without mocking scene math. */
export interface PurpleCompanionDependencies {
  createRenderer: () => Renderer;
  decode: (bytes: ArrayBuffer) => Promise<THREE.Object3D>;
  environment: (renderer: Renderer) => { texture: THREE.Texture; dispose: () => void } | null;
  fetch: typeof fetch;
}

const MAX_MODEL_BYTES = 12 * 1024 * 1024;
const STATES = new Set<PurpleCompanionState>(["idle", "listening", "thinking", "speaking"]);
const owners = new WeakMap<HTMLElement, PurpleCompanionHandle>();

const defaults: PurpleCompanionDependencies = {
  createRenderer() {
    const renderer = new THREE.WebGLRenderer({ alpha: true, antialias: true, powerPreference: "low-power" });
    renderer.outputColorSpace = THREE.SRGBColorSpace;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.15;
    renderer.setClearColor(0x000000, 0);
    return renderer;
  },
  async decode(bytes) {
    // Only a self-contained, uncompressed GLB is accepted. No remote decoders,
    // texture URLs, or other network requests are made by GLTFLoader.
    return (await new GLTFLoader().parseAsync(bytes, "")).scene;
  },
  environment(renderer) {
    const generator = new THREE.PMREMGenerator(renderer as THREE.WebGLRenderer);
    const room = new RoomEnvironment();
    try {
      const target = generator.fromScene(room, 0.04);
      return { texture: target.texture, dispose: () => target.dispose() };
    } finally {
      room.dispose();
      generator.dispose();
    }
  },
  fetch: (...args) => fetch(...args),
};

/** Reject malformed or externally dependent assets before the loader can fetch. */
export function validateEmbeddedGlb(bytes: ArrayBuffer): void {
  if (bytes.byteLength < 20 || bytes.byteLength > MAX_MODEL_BYTES) throw new Error("Invalid model size");
  const header = new DataView(bytes);
  if (header.getUint32(0, true) !== 0x46546c67 || header.getUint32(4, true) !== 2 ||
      header.getUint32(8, true) !== bytes.byteLength || header.getUint32(16, true) !== 0x4e4f534a) {
    throw new Error("Invalid GLB header");
  }
  const length = header.getUint32(12, true);
  if (length < 2 || length > bytes.byteLength - 20) throw new Error("Invalid GLB metadata");
  const metadata: unknown = JSON.parse(new TextDecoder().decode(new Uint8Array(bytes, 20, length)));
  if (!metadata || typeof metadata !== "object" || Array.isArray(metadata)) throw new Error("Invalid GLB metadata");
  const data = metadata as Record<string, unknown>;
  for (const key of ["buffers", "images"]) {
    const entries = data[key];
    if (entries === undefined) continue;
    if (!Array.isArray(entries) || entries.some((entry: unknown) =>
      !entry || typeof entry !== "object" || "uri" in entry)) {
      throw new Error("Model resources must be embedded");
    }
  }
  const required = data.extensionsRequired;
  if (Array.isArray(required) && required.some((name) =>
    name === "EXT_meshopt_compression" || name === "KHR_draco_mesh_compression" || name === "KHR_texture_basisu")) {
    throw new Error("Model must be exported without external decoders");
  }
}

/** Dispose each owned GPU resource once, including shared texture images. */
export function disposeCompanionObject(root: THREE.Object3D): void {
  const geometries = new Set<THREE.BufferGeometry>();
  const materials = new Set<THREE.Material>();
  const textures = new Set<THREE.Texture>();
  const images = new Set<{ close: () => void }>();
  root.traverse((node) => {
    const mesh = node as THREE.Mesh;
    if (mesh.geometry) geometries.add(mesh.geometry);
    if (mesh.material) {
      for (const material of Array.isArray(mesh.material) ? mesh.material : [mesh.material]) {
        materials.add(material);
        for (const value of Object.values(material)) {
          if (value instanceof THREE.Texture) textures.add(value);
        }
      }
    }
    const skeleton = (node as THREE.SkinnedMesh).skeleton;
    if (skeleton?.boneTexture) textures.add(skeleton.boneTexture);
  });
  for (const texture of textures) {
    const source: unknown = texture.source?.data;
    for (const image of Array.isArray(source) ? source : [source]) {
      if (image && typeof image === "object" && "close" in image && typeof image.close === "function") {
        images.add(image as { close: () => void });
      }
    }
    texture.dispose();
  }
  for (const image of images) image.close();
  for (const material of materials) material.dispose();
  for (const geometry of geometries) geometry.dispose();
}

/** Full-body orthographic framing, including room for turning and gentle motion. */
export function companionFraming(size: THREE.Vector3, aspect: number) {
  const safeAspect = Number.isFinite(aspect) && aspect > 0 ? aspect : 1;
  const diameter = Math.hypot(size.x, size.z);
  const height = Math.max(size.y, diameter / safeAspect) * 1.13;
  return { height, width: height * safeAspect };
}

async function readModel(response: Response, signal: AbortSignal): Promise<ArrayBuffer> {
  if (!response.ok) throw new Error("Model request failed");
  if (Number(response.headers.get("content-length")) > MAX_MODEL_BYTES) throw new Error("Model too large");
  if (!response.body) throw new Error("Model body missing");
  const reader = response.body.getReader();
  const chunks: Uint8Array[] = [];
  let length = 0;
  try {
    while (true) {
      signal.throwIfAborted();
      const next = await reader.read();
      if (next.done) break;
      length += next.value.byteLength;
      if (length > MAX_MODEL_BYTES) throw new Error("Model too large");
      chunks.push(next.value);
    }
  } catch (error) {
    await reader.cancel().catch(() => {});
    throw error;
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(length);
  let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
  return bytes.buffer;
}

/**
 * Browser/WebView-only runtime. Returns immediately; model loading is asynchronous.
 * The container may contain a poster: only this runtime's canvas is removed.
 * Calling twice for one container disposes the previous viewer before allocation.
 */
export function createPurpleCompanion(
  container: HTMLElement,
  options: PurpleCompanionOptions,
  dependencies: PurpleCompanionDependencies = defaults,
): PurpleCompanionHandle {
  owners.get(container)?.dispose();
  const document = container.ownerDocument;
  const view = document.defaultView;
  if (!view) throw new Error("A browser window is required");
  const controller = new AbortController();
  const scene = new THREE.Scene();
  const pivot = new THREE.Group();
  scene.add(pivot);
  scene.add(new THREE.HemisphereLight(0xffffff, 0x574467, 1.6));
  const key = new THREE.DirectionalLight(0xffffff, 3);
  key.position.set(3, 5, 6);
  scene.add(key);
  const fill = new THREE.DirectionalLight(0xddd6ff, 1.1);
  fill.position.set(-4, 2, 1);
  scene.add(fill);
  const camera = new THREE.OrthographicCamera(-1, 1, 1, -1, 0.01, 100);
  const config = { state: options.state, audioLevel: 0, motionEnabled: true, active: true, powerSave: false };
  let renderer: Renderer | null = null;
  let environment: ReturnType<PurpleCompanionDependencies["environment"]> = null;
  let model: THREE.Object3D | null = null;
  let size = new THREE.Vector3(1, 1, 1);
  let disposed = false;
  let failed = false;
  let resourcesReleased = false;
  let width = 0;
  let height = 0;
  let onScreen = true;
  let rotation = 0;
  let zoom = 1;
  let frame: number | null = null;
  let lastDraw = -Infinity;
  let lastTick: number | null = null;
  let elapsed = 0;
  let resizeObserver: ResizeObserver | null = null;
  let intersectionObserver: IntersectionObserver | null = null;
  const media = view.matchMedia?.("(prefers-reduced-motion: reduce)");
  let reducedMotion = media?.matches ?? false;

  function notify(status: PurpleCompanionStatus, message?: string) {
    queueMicrotask(() => { if (!disposed) options.onStatus?.(status, message); });
  }

  function visible() { return !document.hidden && onScreen && width > 0 && height > 0; }
  function animating() { return config.active && config.motionEnabled && !reducedMotion; }

  function stop() {
    if (frame !== null) view!.cancelAnimationFrame(frame);
    frame = null;
    lastTick = null;
    lastDraw = -Infinity;
  }

  function frameCamera() {
    const fit = companionFraming(size, width / Math.max(height, 1));
    camera.left = -fit.width / 2;
    camera.right = fit.width / 2;
    camera.top = fit.height / 2;
    camera.bottom = -fit.height / 2;
    camera.zoom = zoom;
    const distance = Math.max(size.x, size.y, size.z) * 2.25;
    camera.near = distance / 100;
    camera.far = distance * 4;
    camera.position.set(0, size.y * 0.54, distance);
    camera.lookAt(0, size.y * 0.51, 0);
    camera.updateProjectionMatrix();
  }

  function draw() {
    if (disposed || failed || !renderer || !model || !visible()) return;
    const moving = animating();
    const intensity = config.state === "thinking" ? 1.5 : config.state === "listening" ? 0.65 : 1;
    // The supplied model is not rigged. Motion is a gentle whole-model sway,
    // never synthetic face, mouth, or skeletal animation.
    pivot.rotation.y = THREE.MathUtils.degToRad(rotation) + (moving ? Math.sin(elapsed * 0.65 * intensity) * 0.075 : 0);
    pivot.position.y = moving ? Math.sin(elapsed * 1.4) * size.y * 0.009 : 0;
    const audio = moving && (config.state === "speaking" || config.state === "listening") ? config.audioLevel : 0;
    pivot.scale.setScalar(1 + audio * 0.018);
    try { renderer.render(scene, camera); } catch { fail(); }
  }

  function tick(now: number) {
    frame = null;
    if (disposed || failed || !model || !visible() || !animating()) { stop(); return; }
    const interval = 1000 / (config.powerSave ? 15 : 30);
    if (now - lastDraw >= interval - 0.5) {
      if (lastTick !== null) elapsed += Math.min(0.1, Math.max(0, now - lastTick) / 1000);
      lastTick = now;
      lastDraw = now;
      draw();
    }
    if (!disposed && !failed) frame = view!.requestAnimationFrame(tick);
  }

  function refresh() {
    if (disposed || failed) return;
    if (!model || !visible()) { stop(); return; }
    // Frequent audio updates must not bypass the frame cap. Static/manual
    // views still draw immediately without starting a background RAF loop.
    if (!animating() || frame === null) draw();
    if (disposed || failed) return;
    if (animating()) {
      if (frame === null) frame = view!.requestAnimationFrame(tick);
    } else stop();
  }

  function resize() {
    if (disposed || failed) return;
    const rect = container.getBoundingClientRect();
    width = Number.isFinite(rect.width) ? Math.max(0, rect.width) : 0;
    height = Number.isFinite(rect.height) ? Math.max(0, rect.height) : 0;
    if (renderer && width > 0 && height > 0) {
      renderer.setPixelRatio(Math.min(view!.devicePixelRatio || 1, config.powerSave ? 1 : 1.5));
      renderer.setSize(width, height, false);
      frameCamera();
    }
    refresh();
  }

  function update(patch: PurpleCompanionUpdate) {
    if (disposed || failed) return;
    if (patch.state && STATES.has(patch.state)) config.state = patch.state;
    if (typeof patch.audioLevel === "number" && Number.isFinite(patch.audioLevel)) config.audioLevel = THREE.MathUtils.clamp(patch.audioLevel, 0, 1);
    for (const name of ["motionEnabled", "active", "powerSave"] as const) {
      if (typeof patch[name] === "boolean") config[name] = patch[name];
    }
    if (patch.powerSave !== undefined) resize();
    else refresh();
  }

  function onVisibility() { resize(); }
  function onMotion(event: MediaQueryListEvent) { reducedMotion = event.matches; refresh(); }
  function onContextLost(event: Event) { event.preventDefault(); fail(); }

  function releaseResources() {
    if (resourcesReleased) return;
    resourcesReleased = true;
    controller.abort();
    stop();
    resizeObserver?.disconnect();
    intersectionObserver?.disconnect();
    document.removeEventListener("visibilitychange", onVisibility);
    view!.removeEventListener("resize", resize);
    media?.removeEventListener("change", onMotion);
    renderer?.domElement.removeEventListener("webglcontextlost", onContextLost);
    if (model) { disposeCompanionObject(model); pivot.remove(model); model = null; }
    scene.environment = null;
    environment?.dispose();
    environment = null;
    if (renderer) {
      renderer.dispose();
      renderer.forceContextLoss();
      renderer.domElement.remove();
      renderer = null;
    }
  }

  function fail() {
    if (disposed || failed) return;
    failed = true;
    releaseResources();
    notify("error", "The 3D view is unavailable. Nimmy’s image is still available.");
  }

  const handle: PurpleCompanionHandle = {
    update,
    rotate(delta) {
      if (disposed || failed || !Number.isFinite(delta)) return;
      rotation = ((rotation + delta) % 360 + 360) % 360;
      refresh();
    },
    zoom(delta) {
      if (disposed || failed || !Number.isFinite(delta)) return;
      zoom = THREE.MathUtils.clamp(zoom * Math.exp(THREE.MathUtils.clamp(delta, -2, 2)), 0.7, 2);
      frameCamera();
      refresh();
    },
    resetView() { rotation = 0; zoom = 1; elapsed = 0; frameCamera(); refresh(); },
    dispose() {
      if (disposed) return;
      disposed = true;
      releaseResources();
      if (owners.get(container) === handle) owners.delete(container);
    },
  };
  owners.set(container, handle);
  update(options);
  notify("loading");
  try {
    renderer = dependencies.createRenderer();
    renderer.domElement.setAttribute("aria-hidden", "true");
    renderer.domElement.dataset.purpleCompanion = "true";
    Object.assign(renderer.domElement.style, { width: "100%", height: "100%", display: "block" });
    renderer.domElement.addEventListener("webglcontextlost", onContextLost);
    container.appendChild(renderer.domElement);
    environment = dependencies.environment(renderer);
    if (environment) scene.environment = environment.texture;
    document.addEventListener("visibilitychange", onVisibility);
    view.addEventListener("resize", resize);
    media?.addEventListener("change", onMotion);
    if (typeof ResizeObserver !== "undefined") {
      resizeObserver = new ResizeObserver(resize);
      resizeObserver.observe(container);
    }
    if (typeof IntersectionObserver !== "undefined") {
      intersectionObserver = new IntersectionObserver((entries) => {
        const entry = entries.find((item) => item.target === container);
        if (entry) { onScreen = entry.isIntersecting; refresh(); }
      });
      intersectionObserver.observe(container);
    }
    resize();
    void (async () => {
      try {
        const response = await dependencies.fetch(options.modelUrl, { signal: controller.signal, credentials: "same-origin" });
        const bytes = await readModel(response, controller.signal);
        if (disposed || failed) return;
        validateEmbeddedGlb(bytes);
        const loaded = await dependencies.decode(bytes);
        if (disposed || failed) { disposeCompanionObject(loaded); return; }
        model = loaded;
        const bounds = new THREE.Box3().setFromObject(model);
        size = bounds.getSize(new THREE.Vector3());
        if (bounds.isEmpty() || ![size.x, size.y, size.z].every(Number.isFinite) || size.y <= 0) throw new Error("Empty model");
        const center = bounds.getCenter(new THREE.Vector3());
        model.position.add(new THREE.Vector3(-center.x, -bounds.min.y, -center.z));
        pivot.add(model);
        frameCamera();
        refresh();
        if (!disposed && !failed) notify("ready");
      } catch { fail(); }
    })();
  } catch { fail(); }
  return handle;
}
