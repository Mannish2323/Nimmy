"use client";

import React, { useSyncExternalStore } from "react";
import Navbar from "@/components/Navbar";
import HydroSlimeMascot from "@/components/HydroSlimeMascot";
import {
  DEFAULT_HYDRO_STUDIO_CONFIG,
  SLIME_THEMES,
  readHydroStudioConfig,
  subscribeHydroStudioConfig,
  writeHydroStudioConfig,
  type WebSlimeEyeId,
  type WebSlimeHatId,
  type WebSlimeLanguage,
  type WebSlimeMood,
  type WebSlimeThemeId,
} from "@/lib/hydroStudioConfig";
import { RotateCcw, Sparkles, Sliders, Volume2 } from "lucide-react";

const getServerSnapshot = () => DEFAULT_HYDRO_STUDIO_CONFIG;

const BUBBLE_STATES: WebSlimeMood[] = [
  "happy",
  "excited",
  "thinking",
  "sleeping",
  "surprised",
  "sad",
  "love",
  "angry",
  "winking",
];

export default function BubbleStudioPage() {
  const cfg = useSyncExternalStore(
    subscribeHydroStudioConfig,
    readHydroStudioConfig,
    getServerSnapshot
  );

  const themePalette = SLIME_THEMES[cfg.theme];
  const effectiveExpression: WebSlimeMood = cfg.sleepMode
    ? "sleeping"
    : cfg.mood;

  return (
    <div className="min-h-screen bg-[#060a14] text-slate-100 magical-canvas">
      <Navbar />

      <main className="max-w-6xl mx-auto px-4 sm:px-6 lg:px-8 py-10">
        <div className="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-4 mb-8">
          <div>
            <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-sky-500/10 border border-sky-400/25 text-sky-300 text-xs font-semibold mb-2">
              <Sliders className="w-3.5 h-3.5" />
              <span>Bubble Studio • Synced Live Across Web</span>
            </div>
            <h1 className="text-3xl sm:text-4xl font-bold text-white">
              Customize Nimmy Jadugar
            </h1>
            <p className="text-sm text-slate-400 mt-1">
              Changes sync immediately to the floating Hydro Bubble and Hero
              companion via browser storage.
            </p>
          </div>

          <button
            type="button"
            onClick={() => writeHydroStudioConfig(DEFAULT_HYDRO_STUDIO_CONFIG)}
            className="self-start inline-flex items-center gap-2 px-4 py-2 rounded-xl bg-white/[0.05] hover:bg-white/[0.1] border border-white/10 text-xs font-semibold text-slate-200 cursor-pointer"
          >
            <RotateCcw className="w-3.5 h-3.5" />
            <span>Reset Defaults</span>
          </button>
        </div>

        <div className="grid lg:grid-cols-12 gap-8 items-start">
          {/* Live Stage Preview */}
          <div className="lg:col-span-5 hydro-glass rounded-3xl p-8 flex flex-col items-center text-center">
            <div
              className="w-64 h-64 rounded-full flex items-center justify-center relative transition-all duration-500"
              style={{
                background: `radial-gradient(circle, ${themePalette.glow} 0%, transparent 72%)`,
              }}
            >
              <span className="absolute -top-1 right-2 px-3 py-1 rounded-full rounded-bl-sm bg-white/90 text-slate-900 text-[11px] font-bold shadow-md">
                {effectiveExpression === "sleeping"
                  ? "Good Night... Zzz"
                  : "Hello! I’m Nimmy ♥"}
              </span>
              <HydroSlimeMascot
                state={effectiveExpression}
                size={cfg.bubbleSize * 2.5}
                slimeTheme={cfg.theme}
                hatMode={cfg.hat}
                eyeStyle={cfg.eyeStyle}
                animationSpeed={cfg.animationSpeed}
                showHat
                showRipples
              />
            </div>

            <div className="mt-4 text-sm font-bold text-white">
              {themePalette.label} • {cfg.bubbleSize}px
            </div>
            <div className="text-xs text-slate-400 mt-1">
              Bubble State: {effectiveExpression} • Speed: {cfg.animationSpeed}x
            </div>

            {/* 3x3 Live Bubble States Grid (matching reference poster) */}
            <div className="mt-5 w-full grid grid-cols-3 gap-2">
              {BUBBLE_STATES.map((moodId) => {
                const selected = effectiveExpression === moodId;
                return (
                  <button
                    key={moodId}
                    type="button"
                    onClick={() =>
                      writeHydroStudioConfig({
                        mood: moodId,
                        sleepMode: moodId === "sleeping",
                      })
                    }
                    className={`p-2 rounded-2xl border flex flex-col items-center gap-1 cursor-pointer transition-all ${
                      selected
                        ? "bg-sky-500/25 border-sky-300/60 text-white shadow-sm"
                        : "bg-white/[0.03] border-white/10 text-slate-300 hover:bg-white/[0.08]"
                    }`}
                  >
                    <HydroSlimeMascot
                      state={moodId}
                      size={44}
                      slimeTheme={cfg.theme}
                      hatMode={cfg.hat}
                      eyeStyle={cfg.eyeStyle}
                      showHat
                    />
                    <span className="text-[10px] font-semibold capitalize">
                      {moodId}
                    </span>
                  </button>
                );
              })}
            </div>
          </div>

          {/* Customization Controls */}
          <div className="lg:col-span-7 hydro-glass rounded-3xl p-6 sm:p-8 space-y-6">
            {/* Color Theme */}
            <div>
              <h2 className="text-xs font-mono uppercase tracking-wider text-sky-300 mb-3">
                Color Theme
              </h2>
              <div className="grid grid-cols-2 sm:grid-cols-4 gap-2.5">
                {(Object.keys(SLIME_THEMES) as WebSlimeThemeId[]).map((id) => {
                  const t = SLIME_THEMES[id];
                  const active = cfg.theme === id;
                  return (
                    <button
                      key={id}
                      type="button"
                      onClick={() => writeHydroStudioConfig({ theme: id })}
                      className={`px-3 py-2.5 rounded-2xl border text-xs font-semibold flex items-center gap-2 cursor-pointer transition-all ${
                        active
                          ? "bg-white/15 border-sky-300/60 text-white"
                          : "bg-white/[0.03] border-white/10 text-slate-300 hover:bg-white/[0.07]"
                      }`}
                    >
                      <span
                        className="w-3.5 h-3.5 rounded-full shrink-0"
                        style={{ backgroundColor: t.primary }}
                      />
                      <span className="truncate">{t.label}</span>
                    </button>
                  );
                })}
              </div>
            </div>

            {/* Wizard Hats & Skins */}
            <div>
              <h2 className="text-xs font-mono uppercase tracking-wider text-sky-300 mb-3">
                Wizard Hats & Skins
              </h2>
              <div className="grid grid-cols-2 sm:grid-cols-3 gap-2.5">
                {(
                  [
                    { id: "auto", label: "Auto on Active" },
                    { id: "wizard_hat", label: "Jadugar Hat" },
                    { id: "crown", label: "Royal Crown" },
                    { id: "sun_hat", label: "Sun Hat" },
                    { id: "party_hat", label: "Party Hat" },
                    { id: "none", label: "Bare Droplet" },
                  ] as Array<{ id: WebSlimeHatId; label: string }>
                ).map((item) => (
                  <button
                    key={item.id}
                    type="button"
                    onClick={() => writeHydroStudioConfig({ hat: item.id })}
                    className={`px-3 py-2.5 rounded-2xl border text-xs font-semibold flex items-center justify-center gap-1.5 cursor-pointer transition-all ${
                      cfg.hat === item.id
                        ? "bg-amber-400/20 border-amber-300/50 text-amber-100"
                        : "bg-white/[0.03] border-white/10 text-slate-300 hover:bg-white/[0.07]"
                    }`}
                  >
                    <Sparkles className="w-3 h-3" />
                    <span>{item.label}</span>
                  </button>
                ))}
              </div>
            </div>

            {/* Eye Style */}
            <div>
              <h2 className="text-xs font-mono uppercase tracking-wider text-sky-300 mb-3">
                Eye Expression Style
              </h2>
              <div className="grid grid-cols-3 gap-2.5">
                {(
                  [
                    { id: "starry", label: "Starry Anime" },
                    { id: "chibi", label: "Chibi Round" },
                    { id: "happy", label: "Joyful > <" },
                  ] as Array<{ id: WebSlimeEyeId; label: string }>
                ).map((item) => (
                  <button
                    key={item.id}
                    type="button"
                    onClick={() => writeHydroStudioConfig({ eyeStyle: item.id })}
                    className={`px-3 py-2.5 rounded-2xl border text-xs font-semibold cursor-pointer transition-all ${
                      cfg.eyeStyle === item.id
                        ? "bg-sky-500/20 border-sky-300/50 text-white"
                        : "bg-white/[0.03] border-white/10 text-slate-300 hover:bg-white/[0.07]"
                    }`}
                  >
                    {item.label}
                  </button>
                ))}
              </div>
            </div>

            {/* Sliders */}
            <div className="grid sm:grid-cols-2 gap-6">
              <div>
                <div className="flex justify-between text-xs text-slate-300 mb-2">
                  <span>Floating Bubble Size</span>
                  <span className="font-mono text-sky-300">{cfg.bubbleSize} px</span>
                </div>
                <input
                  type="range"
                  min={56}
                  max={96}
                  step={2}
                  value={cfg.bubbleSize}
                  onChange={(e) =>
                    writeHydroStudioConfig({
                      bubbleSize: Number(e.target.value),
                    })
                  }
                  className="w-full accent-sky-400 cursor-pointer"
                />
              </div>

              <div>
                <div className="flex justify-between text-xs text-slate-300 mb-2">
                  <span>Animation Speed</span>
                  <span className="font-mono text-sky-300">
                    {cfg.animationSpeed}x
                  </span>
                </div>
                <input
                  type="range"
                  min={0.5}
                  max={1.8}
                  step={0.1}
                  value={cfg.animationSpeed}
                  onChange={(e) =>
                    writeHydroStudioConfig({
                      animationSpeed: Number(e.target.value),
                    })
                  }
                  className="w-full accent-sky-400 cursor-pointer"
                />
              </div>
            </div>

            {/* Language & Behavior Toggles */}
            <div className="grid sm:grid-cols-3 gap-3 pt-2 border-t border-white/10">
              <label className="flex items-center justify-between gap-2 p-3 rounded-2xl bg-white/[0.03] border border-white/10 text-xs cursor-pointer">
                <span>Sleep Mode (Zzz)</span>
                <input
                  type="checkbox"
                  checked={cfg.sleepMode}
                  onChange={(e) =>
                    writeHydroStudioConfig({ sleepMode: e.target.checked })
                  }
                  className="accent-sky-400"
                />
              </label>

              <label className="flex items-center justify-between gap-2 p-3 rounded-2xl bg-white/[0.03] border border-white/10 text-xs cursor-pointer">
                <span className="inline-flex items-center gap-1">
                  <Volume2 className="w-3.5 h-3.5 text-sky-300" />
                  Voice TTS
                </span>
                <input
                  type="checkbox"
                  checked={cfg.ttsEnabled}
                  onChange={(e) =>
                    writeHydroStudioConfig({ ttsEnabled: e.target.checked })
                  }
                  className="accent-sky-400"
                />
              </label>

              <div className="flex items-center justify-between gap-2 p-3 rounded-2xl bg-white/[0.03] border border-white/10 text-xs">
                <span>Language</span>
                <select
                  value={cfg.language}
                  onChange={(e) =>
                    writeHydroStudioConfig({
                      language: e.target.value as WebSlimeLanguage,
                    })
                  }
                  className="bg-transparent text-sky-200 focus:outline-none cursor-pointer"
                >
                  <option value="english" className="bg-slate-900">
                    English
                  </option>
                  <option value="hindi" className="bg-slate-900">
                    Hindi
                  </option>
                  <option value="hinglish" className="bg-slate-900">
                    Hinglish
                  </option>
                </select>
              </div>
            </div>
          </div>
        </div>
      </main>
    </div>
  );
}
