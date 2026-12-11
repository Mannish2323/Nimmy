export type CompanionState = "idle" | "listening" | "thinking" | "speaking";

export interface ViewerSettings {
  state: CompanionState;
  audioLevel: number;
  motionEnabled: boolean;
  active: boolean;
  powerSave: boolean;
}

export interface ViewerRuntimeHandle {
  update(settings: Partial<ViewerSettings>): void;
  rotate(deltaDegrees: number): void;
  zoom(delta: number): void;
  resetView(): void;
  dispose(): void;
}

export interface ViewerCommands {
  update(settings: unknown): void;
  rotate(deltaDegrees: unknown): void;
  zoom(delta: unknown): void;
  resetView(): void;
  dispose(): void;
}

const INITIAL_SETTINGS: Readonly<ViewerSettings> = Object.freeze({
  state: "idle",
  audioLevel: 0,
  motionEnabled: true,
  active: false,
  powerSave: false,
});

function boundedNumber(value: unknown, min: number, max: number): number | null {
  return typeof value === "number" && Number.isFinite(value)
    ? Math.min(max, Math.max(min, value))
    : null;
}

/** Only numeric animation levels and viewer flags cross the native boundary. */
export function normalizeUpdate(value: unknown): Partial<ViewerSettings> {
  if (value === null || typeof value !== "object" || Array.isArray(value)) {
    return {};
  }
  const input = value as Record<string, unknown>;
  const own = (key: string) => Object.prototype.hasOwnProperty.call(input, key);
  const update: Partial<ViewerSettings> = {};
  if (
    own("state") &&
    (input.state === "idle" || input.state === "listening" ||
      input.state === "thinking" || input.state === "speaking")
  ) {
    update.state = input.state;
  }
  if (own("audioLevel")) {
    const audioLevel = boundedNumber(input.audioLevel, 0, 1);
    if (audioLevel !== null) update.audioLevel = audioLevel;
  }
  for (const flag of ["motionEnabled", "active", "powerSave"] as const) {
    if (own(flag) && typeof input[flag] === "boolean") update[flag] = input[flag];
  }
  return update;
}

/** No error text, transcript, model URL or other caller-supplied value is emitted. */
export function statusMessage(status: unknown): string | null {
  if (status === "loading" || status === "ready") {
    return JSON.stringify({ type: status });
  }
  if (status === "error") {
    return JSON.stringify({ type: "error", message: "viewer_unavailable" });
  }
  return null;
}

/** Retain owner-view state until a synchronous runtime handle is attached. */
export function createViewerBridge(onFailure: () => void = () => {}) {
  let settings: ViewerSettings = { ...INITIAL_SETTINGS };
  let runtime: ViewerRuntimeHandle | null = null;
  let disposed = false;

  const run = (operation: (handle: ViewerRuntimeHandle) => void) => {
    if (disposed || runtime === null) return;
    try {
      operation(runtime);
    } catch {
      onFailure();
    }
  };

  const commands: Readonly<ViewerCommands> = Object.freeze({
    update(value: unknown) {
      if (disposed) return;
      const update = normalizeUpdate(value);
      if (Object.keys(update).length === 0) return;
      settings = { ...settings, ...update };
      run((handle) => handle.update(update));
    },
    rotate(value: unknown) {
      const delta = boundedNumber(value, -180, 180);
      if (delta !== null) run((handle) => handle.rotate(delta));
    },
    zoom(value: unknown) {
      const delta = boundedNumber(value, -1, 1);
      if (delta !== null) run((handle) => handle.zoom(delta));
    },
    resetView() {
      run((handle) => handle.resetView());
    },
    dispose() {
      if (disposed) return;
      disposed = true;
      const previous = runtime;
      runtime = null;
      try {
        previous?.dispose();
      } catch {
        // A disposed native view must never receive a late status callback.
      }
    },
  });

  return {
    commands,
    getSettings: (): ViewerSettings => ({ ...settings }),
    isDisposed: () => disposed,
    attach(handle: ViewerRuntimeHandle) {
      if (disposed || (runtime !== null && runtime !== handle)) {
        try {
          handle.dispose();
        } catch {
          // Cleanup of a rejected late handle cannot reactivate this view.
        }
        return;
      }
      if (runtime === handle) return;
      runtime = handle;
      run((current) => current.update({ ...settings }));
    },
  };
}
