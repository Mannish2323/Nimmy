/** Lightweight companion state shared by the HUD and poster-only surfaces. */
export type OrbState = "idle" | "listening" | "thinking" | "speaking";

export const PURPLE_COMPANION_MODEL = "/models/nimmy-purple-ai.glb";
export const PURPLE_COMPANION_POSTER = "/models/nimmy-purple-ai-poster.webp";
export const PURPLE_COMPANION_AVATAR = "/models/nimmy-purple-ai-avatar.webp";

export const ORB_STATE_CONFIG: Record<
  OrbState,
  { label: string; primaryColor: string; accentColor: string }
> = {
  idle: { label: "Ready", primaryColor: "#a855f7", accentColor: "#c4b5fd" },
  listening: { label: "Listening", primaryColor: "#22d3ee", accentColor: "#a5f3fc" },
  thinking: { label: "Thinking", primaryColor: "#a78bfa", accentColor: "#e9d5ff" },
  speaking: { label: "Speaking", primaryColor: "#34d399", accentColor: "#a7f3d0" },
};
