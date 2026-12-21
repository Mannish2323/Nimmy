"use client";

import { useState, useSyncExternalStore } from "react";
import { RotateCcw, Sliders, Volume2 } from "lucide-react";
import Navbar from "@/components/Navbar";
import PurpleCompanionView from "@/components/PurpleCompanionView";
import PurpleCompanionPoster from "@/components/PurpleCompanionPoster";
import { ORB_STATE_CONFIG, type OrbState } from "@/lib/orbState";
import {
  DEFAULT_HYDRO_STUDIO_CONFIG, readHydroStudioConfig,
  subscribeHydroStudioConfig, writeHydroStudioConfig, type WebSlimeLanguage,
} from "@/lib/hydroStudioConfig";

const getServerSnapshot = () => DEFAULT_HYDRO_STUDIO_CONFIG;

export default function BubbleStudioPage() {
  const cfg = useSyncExternalStore(subscribeHydroStudioConfig, readHydroStudioConfig, getServerSnapshot);
  const [previewState, setPreviewState] = useState<OrbState>("idle");
  return (
    <div className="min-h-screen bg-[#080611] text-slate-100 magical-canvas">
      <Navbar />
      <main className="mx-auto max-w-6xl px-4 py-10 sm:px-6 lg:px-8">
        <header className="mb-8 flex flex-wrap items-start justify-between gap-4">
          <div>
            <p className="mb-2 flex items-center gap-2 text-xs font-semibold text-violet-300"><Sliders className="h-4 w-4" />Companion Studio</p>
            <h1 className="text-3xl font-bold sm:text-4xl">Meet your purple Nimmy</h1>
            <p className="mt-2 max-w-xl text-sm text-slate-400">Your uploaded character, in 3D. Turn it around, adjust your view, and choose how it moves. Preferences are saved in this browser.</p>
          </div>
          <button type="button" onClick={() => writeHydroStudioConfig(DEFAULT_HYDRO_STUDIO_CONFIG)} className="flex min-h-11 items-center gap-2 rounded-xl border border-white/15 px-4 text-sm hover:bg-white/5 cursor-pointer"><RotateCcw className="h-4 w-4" />Reset preferences</button>
        </header>
        <div className="grid items-start gap-8 lg:grid-cols-2">
          <section className="rounded-3xl border border-violet-300/15 bg-gradient-to-b from-violet-500/10 to-transparent p-4 sm:p-6" aria-label="3D companion preview">
            <PurpleCompanionView className="h-[420px] sm:h-[510px]" state={previewState} motionEnabled={!cfg.sleepMode} powerSave={cfg.batterySaver} audioLevel={0} />
            <p className="mt-4 text-center text-xs text-slate-400">Drag to turn. The uploaded model’s purple materials and shape stay intact.</p>
            <fieldset className="mt-6 border-t border-white/10 pt-4">
              <legend className="text-xs text-slate-400">State preview · does not start microphone or AI</legend>
              <div className="mt-2 flex flex-wrap gap-2">
                {(Object.keys(ORB_STATE_CONFIG) as OrbState[]).map((state) => (
                  <button type="button" key={state} aria-pressed={previewState === state} onClick={() => setPreviewState(state)} className={`min-h-10 rounded-xl border px-3 text-xs cursor-pointer ${previewState === state ? "border-violet-300/60 bg-violet-400/20 text-white" : "border-white/10 text-slate-400 hover:bg-white/5"}`}>{ORB_STATE_CONFIG[state].label}</button>
                ))}
              </div>
              <p className="mt-3 text-xs leading-relaxed text-slate-500">The character uses gentle whole-body motion. Facial expressions and lip sync are not part of this model.</p>
            </fieldset>
          </section>
          <section className="space-y-6 rounded-3xl border border-white/10 bg-white/[0.025] p-6 sm:p-8" aria-label="Companion preferences">
            <h2 className="text-lg font-semibold">Make yourself comfortable</h2>
            <label className="flex min-h-12 items-center justify-between gap-4 text-sm"><span>Companion motion<span className="mt-1 block text-xs text-slate-500">Your device’s reduced motion setting is always respected.</span></span><input type="checkbox" className="h-5 w-5 accent-violet-400" checked={!cfg.sleepMode} onChange={(event) => writeHydroStudioConfig({ sleepMode: !event.target.checked })} /></label>
            <label className="flex min-h-12 items-center justify-between gap-4 text-sm"><span>Battery saver<span className="mt-1 block text-xs text-slate-500">Uses less detail and fewer animated frames.</span></span><input type="checkbox" className="h-5 w-5 accent-violet-400" checked={cfg.batterySaver} onChange={(event) => writeHydroStudioConfig({ batterySaver: event.target.checked })} /></label>
            <div className="border-t border-white/10 pt-5">
              <div className="mb-4 flex items-center gap-4">
                <div style={{ width: cfg.bubbleSize, height: cfg.bubbleSize }} className="shrink-0"><PurpleCompanionPoster portrait /></div>
                <p className="text-xs leading-relaxed text-slate-400">The floating assistant uses a portrait of this same model to stay light while you work.</p>
              </div>
              <label className="text-sm" htmlFor="companion-bubble-size">Floating assistant size <span className="float-right text-violet-300">{cfg.bubbleSize} px</span></label>
              <input id="companion-bubble-size" type="range" min={56} max={96} step={2} value={cfg.bubbleSize} onChange={(event) => writeHydroStudioConfig({ bubbleSize: Number(event.target.value) })} className="mt-3 w-full accent-violet-400" />
            </div>
            <div className="space-y-4 border-t border-white/10 pt-5">
              <h3 className="text-sm font-semibold">Floating assistant voice</h3>
              <label className="flex min-h-11 items-center justify-between text-sm"><span className="flex items-center gap-2"><Volume2 className="h-4 w-4 text-violet-300" />Read replies aloud</span><input type="checkbox" className="h-5 w-5 accent-violet-400" checked={cfg.ttsEnabled} onChange={(event) => writeHydroStudioConfig({ ttsEnabled: event.target.checked })} /></label>
              <label className="flex items-center justify-between gap-3 text-sm">Voice language<select value={cfg.language} onChange={(event) => writeHydroStudioConfig({ language: event.target.value as WebSlimeLanguage })} className="min-h-11 rounded-xl border border-white/15 bg-slate-950 px-3 text-violet-100"><option value="english">English</option><option value="hindi">Hindi</option><option value="hinglish">Hinglish</option></select></label>
            </div>
          </section>
        </div>
      </main>
    </div>
  );
}
