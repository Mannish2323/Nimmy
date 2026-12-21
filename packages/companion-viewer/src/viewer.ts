import { createPurpleCompanion } from "../../../apps/web/src/lib/purpleCompanionRuntime";
import {
  createViewerBridge,
  statusMessage,
  type CompanionState,
  type ViewerCommands,
} from "./protocol.ts";

declare global {
  interface Window {
    NimmyCompanion?: Readonly<ViewerCommands>;
    NimmyCompanionBridge?: { postMessage(message: string): void };
  }
}

const surface = document.querySelector<HTMLElement>("#companion-surface");
const stage = document.querySelector<HTMLElement>("#companion-stage");
const status = document.querySelector<HTMLElement>("#companion-status");
const preview = document.querySelector<HTMLElement>("#preview-controls");
const previewFields = document.querySelector<HTMLFieldSetElement>("#preview-fields");
const retry = document.querySelector<HTMLButtonElement>("#preview-retry");
let failed = false;
let lastStatus = "";

const bridge = createViewerBridge(() => setStatus("error"));
// Install before starting the loader. Native calls made during loading persist.
window.NimmyCompanion = bridge.commands;

function hasNativeBridge(): boolean {
  return typeof window.NimmyCompanionBridge?.postMessage === "function";
}

function setStatus(value: "loading" | "ready" | "error") {
  if (bridge.isDisposed() || (failed && value !== "error")) return;
  if (value === "error") failed = true;
  if (lastStatus === value) return;
  lastStatus = value;
  if (stage) stage.dataset.status = value;
  if (status) {
    status.textContent = value === "loading"
      ? "Loading your purple companion…"
      : value === "ready"
        ? "Purple companion ready."
        : "3D view unavailable. The companion preview remains visible.";
  }
  if (previewFields) previewFields.disabled = value !== "ready";
  if (retry) retry.hidden = value !== "error" || hasNativeBridge();
  const message = statusMessage(value);
  if (message && message.length <= 256 && hasNativeBridge()) {
    try {
      window.NimmyCompanionBridge!.postMessage(message);
    } catch {
      // Bridge failure never falls back to remote logging or a network request.
    }
  }
}

function configureBrowserPreview() {
  if (!preview || hasNativeBridge()) return;
  preview.hidden = false;
  document.body.dataset.mode = "preview";
  const button = (id: string, action: () => void) => {
    document.querySelector<HTMLButtonElement>(id)?.addEventListener("click", action);
  };
  button("#rotate-left", () => bridge.commands.rotate(-15));
  button("#rotate-right", () => bridge.commands.rotate(15));
  button("#zoom-in", () => bridge.commands.zoom(0.15));
  button("#zoom-out", () => bridge.commands.zoom(-0.15));
  button("#reset-view", () => bridge.commands.resetView());
  button("#preview-retry", () => window.location.reload());
  const animation = document.querySelector<HTMLInputElement>("#animation-enabled");
  animation?.addEventListener("change", () => {
    bridge.commands.update({ active: animation.checked });
  });
  const state = document.querySelector<HTMLSelectElement>("#preview-state");
  state?.addEventListener("change", () => {
    const selected = state.value as CompanionState;
    bridge.commands.update({ state: selected, audioLevel: selected === "speaking" ? 0.35 : 0 });
  });
}

configureBrowserPreview();
setStatus("loading");
try {
  if (!surface || !stage || !status) throw new Error("Missing viewer surface");
  const handle = createPurpleCompanion(surface, {
    modelUrl: new URL("./nimmy-purple-ai.glb", window.location.href).href,
    ...bridge.getSettings(),
    onStatus: (value) => setStatus(value),
  });
  bridge.attach(handle);
} catch {
  setStatus("error");
}

window.addEventListener("pagehide", () => bridge.commands.dispose(), { once: true });
