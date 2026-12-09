"use client";

import React from "react";
import {
  Activity,
  BatteryCharging,
  Mic,
  MicOff,
  Palette,
  RefreshCw,
  Volume2,
  VolumeX,
  Zap,
} from "lucide-react";
import { HUD_THEME_PRESETS, type VisualizerMode } from "@/lib/hudTheme";

export interface HudControlsBarProps {
  hue: number;
  onSelectHue: (hue: number) => void;
  powerSave: boolean;
  onTogglePowerSave: () => void;
  visualizerMode: VisualizerMode;
  onSelectVisualizer: (mode: VisualizerMode) => void;
  micActive: boolean;
  onToggleMic: () => void;
  ttsEnabled: boolean;
  onToggleTts: () => void;
  backendOnline: boolean;
  onSync: () => void;
  activeTabLabel: string;
}

export default function HudControlsBar({
  hue,
  onSelectHue,
  powerSave,
  onTogglePowerSave,
  visualizerMode,
  onSelectVisualizer,
  micActive,
  onToggleMic,
  ttsEnabled,
  onToggleTts,
  backendOnline,
  onSync,
  activeTabLabel,
}: HudControlsBarProps) {
  return (
    <header className="border-b border-white/10 bg-[#060a14]/90 backdrop-blur-xl px-4 sm:px-6 py-3 flex flex-wrap items-center justify-between gap-3 shrink-0">
      <div className="flex items-center gap-3">
        <span className="font-hud-mono text-xs uppercase tracking-[0.2em] hud-accent-text">
          NIMMY // HUD
        </span>
        <h1 className="text-sm sm:text-base font-semibold text-slate-100">{activeTabLabel}</h1>
        <span
          className={`inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full text-[11px] font-hud-mono border ${
            backendOnline
              ? "bg-emerald-500/15 text-emerald-300 border-emerald-400/35"
              : "bg-amber-500/15 text-amber-300 border-amber-400/35"
          }`}
        >
          <span
            className={`w-1.5 h-1.5 rounded-full ${
              backendOnline ? "bg-emerald-400" : "bg-amber-400"
            }`}
          />
          {backendOnline ? "BRAIN ONLINE" : "OFFLINE"}
        </span>
      </div>

      <div className="flex flex-wrap items-center gap-2">
        {/* 6-Color HSL Theme Switcher */}
        <div
          className="flex items-center gap-1.5 px-2.5 py-1.5 rounded-xl bg-white/[0.04] border border-white/10"
          role="group"
          aria-label="HUD Theme Color"
        >
          <Palette className="w-3.5 h-3.5 text-slate-400 mr-0.5" aria-hidden="true" />
          {HUD_THEME_PRESETS.map((preset) => {
            const active = preset.hue === hue;
            return (
              <button
                key={preset.id}
                type="button"
                onClick={() => onSelectHue(preset.hue)}
                aria-label={`Theme ${preset.label}`}
                aria-pressed={active}
                title={preset.label}
                className={`w-4 h-4 rounded-full transition-transform cursor-pointer ${
                  active ? "scale-125 ring-2 ring-white" : "opacity-75 hover:opacity-100"
                }`}
                style={{ backgroundColor: preset.hex }}
              />
            );
          })}
        </div>

        {/* Visualizer Layer Switcher */}
        <div
          className="hidden sm:flex items-center gap-1 p-1 rounded-xl bg-white/[0.04] border border-white/10"
          role="group"
          aria-label="Audio Visualizer Layer"
        >
          <Activity className="w-3.5 h-3.5 text-slate-400 mx-1" aria-hidden="true" />
          {(["ring", "spectrum", "waveform", "off"] as VisualizerMode[]).map((mode) => {
            const active = visualizerMode === mode;
            return (
              <button
                key={mode}
                type="button"
                onClick={() => onSelectVisualizer(mode)}
                aria-pressed={active}
                className={`px-2 py-0.5 rounded-lg text-[11px] font-hud-mono uppercase cursor-pointer transition-colors ${
                  active
                    ? "hud-accent-bg hud-accent-text border hud-accent-border"
                    : "text-slate-400 hover:text-white border border-transparent"
                }`}
              >
                {mode}
              </button>
            );
          })}
        </div>

        {/* Live Microphone & TTS Controls */}
        <button
          type="button"
          onClick={onToggleMic}
          aria-pressed={micActive}
          title="Toggle live voice microphone"
          className={`flex items-center gap-1.5 px-2.5 py-1.5 rounded-xl text-xs font-medium border cursor-pointer transition-colors ${
            micActive
              ? "bg-rose-500/20 text-rose-200 border-rose-400/50"
              : "bg-white/[0.04] text-slate-300 border-white/10 hover:text-white"
          }`}
        >
          {micActive ? <Mic className="w-3.5 h-3.5" /> : <MicOff className="w-3.5 h-3.5" />}
          <span className="hidden md:inline">{micActive ? "Mic On" : "Mic"}</span>
        </button>

        <button
          type="button"
          onClick={onToggleTts}
          aria-pressed={ttsEnabled}
          title="Toggle spoken TTS response"
          className={`flex items-center gap-1.5 px-2.5 py-1.5 rounded-xl text-xs font-medium border cursor-pointer transition-colors ${
            ttsEnabled
              ? "hud-accent-bg hud-accent-text hud-accent-border"
              : "bg-white/[0.04] text-slate-300 border-white/10 hover:text-white"
          }`}
        >
          {ttsEnabled ? <Volume2 className="w-3.5 h-3.5" /> : <VolumeX className="w-3.5 h-3.5" />}
          <span className="hidden md:inline">TTS</span>
        </button>

        {/* Power Save Toggle (60fps -> 15fps) */}
        <button
          type="button"
          onClick={onTogglePowerSave}
          aria-pressed={powerSave}
          title={powerSave ? "Power Save ON (15 FPS)" : "Normal Render (60 FPS)"}
          className={`flex items-center gap-1.5 px-2.5 py-1.5 rounded-xl text-xs font-hud-mono border cursor-pointer transition-colors ${
            powerSave
              ? "bg-emerald-500/20 text-emerald-200 border-emerald-400/50"
              : "bg-white/[0.04] text-slate-300 border-white/10 hover:text-white"
          }`}
        >
          {powerSave ? (
            <BatteryCharging className="w-3.5 h-3.5" />
          ) : (
            <Zap className="w-3.5 h-3.5" />
          )}
          <span>{powerSave ? "15FPS" : "60FPS"}</span>
        </button>

        {/* Sync */}
        <button
          type="button"
          onClick={onSync}
          className="flex items-center gap-1.5 px-3 py-1.5 rounded-xl hud-panel text-xs font-medium hud-accent-text hover:text-white cursor-pointer"
        >
          <RefreshCw className="w-3.5 h-3.5" />
          <span className="hidden sm:inline">Sync</span>
        </button>
      </div>
    </header>
  );
}
