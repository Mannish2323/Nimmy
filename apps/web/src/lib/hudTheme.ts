/**
 * HUD Theme & Power-Save Manager adapted from openclaw-jarvis-ui
 * and guided by ui-ux-pro-max-skill accessibility tokens.
 */

export interface HudThemePreset {
  id: string;
  label: string;
  hue: number;
  hex: string;
}

export const HUD_THEME_PRESETS: readonly HudThemePreset[] = [
  { id: "cyan", label: "Hydro Cyan", hue: 199, hex: "#38bdf8" },
  { id: "cobalt", label: "Cobalt Blue", hue: 217, hex: "#3b82f6" },
  { id: "violet", label: "Neural Violet", hue: 262, hex: "#8b5cf6" },
  { id: "emerald", label: "Bio Emerald", hue: 158, hex: "#10b981" },
  { id: "amber", label: "Solar Amber", hue: 38, hex: "#f59e0b" },
  { id: "crimson", label: "Jarvis Red", hue: 5, hex: "#ff4e42" },
] as const;

export const DEFAULT_HUD_HUE = 199;
const THEME_STORAGE_KEY = "nimmy-hud-hue";
const POWERSAVE_STORAGE_KEY = "nimmy-hud-powersave";
const VISUALIZER_STORAGE_KEY = "nimmy-hud-visualizer";

export type VisualizerMode = "ring" | "spectrum" | "waveform" | "off";

export function sanitizeHudHue(raw: unknown): number {
  const num = typeof raw === "number" ? raw : Number.parseInt(String(raw ?? ""), 10);
  if (!Number.isFinite(num)) return DEFAULT_HUD_HUE;
  return ((Math.round(num) % 360) + 360) % 360;
}

export function hslToRgb(h: number, s: number, l: number): { r: number; g: number; b: number } {
  const hue = sanitizeHudHue(h);
  const sat = Math.max(0, Math.min(100, s)) / 100;
  const light = Math.max(0, Math.min(100, l)) / 100;
  const k = (n: number) => (n + hue / 30) % 12;
  const a = sat * Math.min(light, 1 - light);
  const f = (n: number) => light - a * Math.max(-1, Math.min(k(n) - 3, Math.min(9 - k(n), 1)));
  return {
    r: Math.round(255 * f(0)),
    g: Math.round(255 * f(8)),
    b: Math.round(255 * f(4)),
  };
}

export function rgbToHex(r: number, g: number, b: number): string {
  return (
    "#" +
    [r, g, b]
      .map((v) => Math.max(0, Math.min(255, Math.round(v))).toString(16).padStart(2, "0"))
      .join("")
  );
}

export function computeHudPalette(hue: number) {
  const normalized = sanitizeHudHue(hue);
  const primary = hslToRgb(normalized, 92, 62);
  const secondary = hslToRgb(normalized, 68, 46);
  const tertiary = hslToRgb(normalized, 96, 82);
  return {
    hue: normalized,
    primary,
    secondary,
    tertiary,
    primaryRgb: `${primary.r}, ${primary.g}, ${primary.b}`,
    secondaryRgb: `${secondary.r}, ${secondary.g}, ${secondary.b}`,
    tertiaryRgb: `${tertiary.r}, ${tertiary.g}, ${tertiary.b}`,
    primaryHex: rgbToHex(primary.r, primary.g, primary.b),
    secondaryHex: rgbToHex(secondary.r, secondary.g, secondary.b),
    tertiaryHex: rgbToHex(tertiary.r, tertiary.g, tertiary.b),
  };
}

export function computeFrameIntervalMs(powerSave: boolean, reducedMotion: boolean): number {
  if (reducedMotion) return 1000;
  return powerSave ? 1000 / 15 : 1000 / 60;
}

export function applyHudThemeToDocument(hue: number): ReturnType<typeof computeHudPalette> {
  const palette = computeHudPalette(hue);
  if (typeof document !== "undefined") {
    const root = document.documentElement;
    root.style.setProperty("--hud-hue", String(palette.hue));
    root.style.setProperty("--hud-accent-rgb", palette.primaryRgb);
    root.style.setProperty("--hud-accent-secondary-rgb", palette.secondaryRgb);
    root.style.setProperty("--hud-accent-tertiary-rgb", palette.tertiaryRgb);
    root.style.setProperty("--hud-accent-hex", palette.primaryHex);
  }
  if (typeof window !== "undefined") {
    window.localStorage.setItem(THEME_STORAGE_KEY, String(palette.hue));
  }
  return palette;
}

export function readStoredHudHue(): number {
  if (typeof window === "undefined") return DEFAULT_HUD_HUE;
  const raw = window.localStorage.getItem(THEME_STORAGE_KEY);
  return raw ? sanitizeHudHue(raw) : DEFAULT_HUD_HUE;
}

export function readStoredPowerSave(): boolean {
  if (typeof window === "undefined") return false;
  return window.localStorage.getItem(POWERSAVE_STORAGE_KEY) === "true";
}

export function persistPowerSave(enabled: boolean): void {
  if (typeof window !== "undefined") {
    window.localStorage.setItem(POWERSAVE_STORAGE_KEY, String(enabled));
  }
  if (typeof document !== "undefined") {
    document.body.classList.toggle("power-save", enabled);
  }
}

export function readStoredVisualizerMode(): VisualizerMode {
  if (typeof window === "undefined") return "ring";
  const raw = window.localStorage.getItem(VISUALIZER_STORAGE_KEY);
  if (raw === "ring" || raw === "spectrum" || raw === "waveform" || raw === "off") {
    return raw;
  }
  return "ring";
}

export function persistVisualizerMode(mode: VisualizerMode): void {
  if (typeof window !== "undefined") {
    window.localStorage.setItem(VISUALIZER_STORAGE_KEY, mode);
  }
}
