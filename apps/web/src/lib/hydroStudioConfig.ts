export type WebSlimeThemeId =
  | "magic_blue"
  | "purple_magic"
  | "aqua_green"
  | "dark_neon";

export type WebSlimeHatId =
  | "auto"
  | "wizard_hat"
  | "none"
  | "crown"
  | "sun_hat"
  | "party_hat";
export type WebSlimeEyeId = "starry" | "chibi" | "happy";
export type WebSlimeLanguage = "english" | "hindi" | "hinglish";
export type WebSlimeMood =
  | "happy"
  | "excited"
  | "thinking"
  | "sleeping"
  | "surprised"
  | "sad"
  | "love"
  | "angry"
  | "winking";

export interface HydroStudioConfig {
  theme: WebSlimeThemeId;
  hat: WebSlimeHatId;
  eyeStyle: WebSlimeEyeId;
  mood: WebSlimeMood;
  bubbleSize: number;
  animationSpeed: number;
  sleepMode: boolean;
  ttsEnabled: boolean;
  language: WebSlimeLanguage;
  batterySaver: boolean;
}

export const SLIME_THEMES: Record<
  WebSlimeThemeId,
  {
    label: string;
    primary: string;
    deep: string;
    edge: string;
    glow: string;
  }
> = {
  magic_blue: {
    label: "Magic Blue",
    primary: "#38bdf8",
    deep: "#0284c7",
    edge: "#bae6fd",
    glow: "rgba(56, 189, 248, 0.45)",
  },
  purple_magic: {
    label: "Purple Magic",
    primary: "#a855f7",
    deep: "#6d28d9",
    edge: "#e9d5ff",
    glow: "rgba(168, 85, 247, 0.48)",
  },
  aqua_green: {
    label: "Aqua Green",
    primary: "#2dd4bf",
    deep: "#059669",
    edge: "#a7f3d0",
    glow: "rgba(45, 212, 191, 0.45)",
  },
  dark_neon: {
    label: "Dark Neon",
    primary: "#6366f1",
    deep: "#1e1b4b",
    edge: "#22d3ee",
    glow: "rgba(34, 211, 238, 0.48)",
  },
};

export const DEFAULT_HYDRO_STUDIO_CONFIG: HydroStudioConfig = {
  theme: "magic_blue",
  hat: "auto",
  eyeStyle: "starry",
  mood: "happy",
  bubbleSize: 74,
  animationSpeed: 1.0,
  sleepMode: false,
  ttsEnabled: true,
  language: "english",
  batterySaver: false,
};

export const STUDIO_STORAGE_KEY = "nimmy_hydro_studio_config_v1";
export const STUDIO_SYNC_EVENT = "nimmy:studio-config-updated";

export function sanitizeHydroStudioConfig(
  raw: Partial<HydroStudioConfig> | null | undefined
): HydroStudioConfig {
  const validThemes = new Set<WebSlimeThemeId>([
    "magic_blue",
    "purple_magic",
    "aqua_green",
    "dark_neon",
  ]);
  const validHats = new Set<WebSlimeHatId>([
    "auto",
    "wizard_hat",
    "none",
    "crown",
    "sun_hat",
    "party_hat",
  ]);
  const validEyes = new Set<WebSlimeEyeId>(["starry", "chibi", "happy"]);
  const validMoods = new Set<WebSlimeMood>([
    "happy",
    "excited",
    "thinking",
    "sleeping",
    "surprised",
    "sad",
    "love",
    "angry",
    "winking",
  ]);
  const validLangs = new Set<WebSlimeLanguage>(["english", "hindi", "hinglish"]);

  const bubbleSizeRaw =
    typeof raw?.bubbleSize === "number" && Number.isFinite(raw.bubbleSize)
      ? raw.bubbleSize
      : DEFAULT_HYDRO_STUDIO_CONFIG.bubbleSize;
  const speedRaw =
    typeof raw?.animationSpeed === "number" && Number.isFinite(raw.animationSpeed)
      ? raw.animationSpeed
      : DEFAULT_HYDRO_STUDIO_CONFIG.animationSpeed;

  return {
    theme:
      raw?.theme && validThemes.has(raw.theme)
        ? raw.theme
        : DEFAULT_HYDRO_STUDIO_CONFIG.theme,
    hat:
      raw?.hat && validHats.has(raw.hat)
        ? raw.hat
        : DEFAULT_HYDRO_STUDIO_CONFIG.hat,
    eyeStyle:
      raw?.eyeStyle && validEyes.has(raw.eyeStyle)
        ? raw.eyeStyle
        : DEFAULT_HYDRO_STUDIO_CONFIG.eyeStyle,
    mood:
      raw?.mood && validMoods.has(raw.mood)
        ? raw.mood
        : DEFAULT_HYDRO_STUDIO_CONFIG.mood,
    bubbleSize: Math.min(96, Math.max(56, Math.round(bubbleSizeRaw))),
    animationSpeed: Math.min(1.8, Math.max(0.5, Number(speedRaw.toFixed(2)))),
    sleepMode: Boolean(raw?.sleepMode),
    ttsEnabled:
      typeof raw?.ttsEnabled === "boolean"
        ? raw.ttsEnabled
        : DEFAULT_HYDRO_STUDIO_CONFIG.ttsEnabled,
    language:
      raw?.language && validLangs.has(raw.language)
        ? raw.language
        : DEFAULT_HYDRO_STUDIO_CONFIG.language,
    batterySaver: Boolean(raw?.batterySaver),
  };
}

let cachedRawSnapshot: string | null = null;
let cachedConfigSnapshot: HydroStudioConfig = DEFAULT_HYDRO_STUDIO_CONFIG;

export function readHydroStudioConfig(): HydroStudioConfig {
  if (typeof window === "undefined") return DEFAULT_HYDRO_STUDIO_CONFIG;
  try {
    const raw = window.localStorage.getItem(STUDIO_STORAGE_KEY);
    if (!raw) return DEFAULT_HYDRO_STUDIO_CONFIG;
    if (raw === cachedRawSnapshot) return cachedConfigSnapshot;
    const parsed = JSON.parse(raw) as Partial<HydroStudioConfig>;
    cachedRawSnapshot = raw;
    cachedConfigSnapshot = sanitizeHydroStudioConfig(parsed);
    return cachedConfigSnapshot;
  } catch {
    return DEFAULT_HYDRO_STUDIO_CONFIG;
  }
}

export function writeHydroStudioConfig(
  patch: Partial<HydroStudioConfig>
): HydroStudioConfig {
  const next = sanitizeHydroStudioConfig({
    ...readHydroStudioConfig(),
    ...patch,
  });
  if (typeof window !== "undefined") {
    try {
      const serialized = JSON.stringify(next);
      cachedRawSnapshot = serialized;
      cachedConfigSnapshot = next;
      window.localStorage.setItem(STUDIO_STORAGE_KEY, serialized);
      window.dispatchEvent(new CustomEvent(STUDIO_SYNC_EVENT));
    } catch {
      // Ignore quota errors
    }
  }
  return next;
}

export function subscribeHydroStudioConfig(callback: () => void): () => void {
  if (typeof window === "undefined") return () => {};
  const handler = () => callback();
  window.addEventListener(STUDIO_SYNC_EVENT, handler);
  window.addEventListener("storage", handler);
  return () => {
    window.removeEventListener(STUDIO_SYNC_EVENT, handler);
    window.removeEventListener("storage", handler);
  };
}
