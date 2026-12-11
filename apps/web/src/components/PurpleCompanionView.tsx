"use client";

import { useEffect, useImperativeHandle, useRef, useState, type Ref } from "react";
import { Loader2, RotateCcw, RotateCw, ZoomIn, ZoomOut } from "lucide-react";
import PurpleCompanionPoster from "@/components/PurpleCompanionPoster";
import { ORB_STATE_CONFIG, PURPLE_COMPANION_MODEL, type OrbState } from "@/lib/orbState";
import type { PurpleCompanionHandle, PurpleCompanionStatus } from "@/lib/purpleCompanionRuntime";

export type PurpleCompanionViewHandle = Pick<PurpleCompanionHandle, "rotate" | "zoom" | "resetView">;

interface Props {
  state?: OrbState;
  audioLevel?: number;
  motionEnabled?: boolean;
  active?: boolean;
  powerSave?: boolean;
  className?: string;
  controls?: boolean;
  ref?: Ref<PurpleCompanionViewHandle>;
}

export default function PurpleCompanionView({
  state = "idle", audioLevel = 0, motionEnabled = true, active = true,
  powerSave = false, className = "", controls = true, ref,
}: Props) {
  const containerRef = useRef<HTMLDivElement>(null);
  const runtimeRef = useRef<PurpleCompanionHandle | null>(null);
  const pointerRef = useRef<{ id: number; x: number } | null>(null);
  const optionsRef = useRef({ state, audioLevel, motionEnabled, active, powerSave });
  const [status, setStatus] = useState<PurpleCompanionStatus>("loading");
  const [attempt, setAttempt] = useState(0);

  useImperativeHandle(ref, () => ({
    rotate: (delta) => runtimeRef.current?.rotate(delta),
    zoom: (delta) => runtimeRef.current?.zoom(delta),
    resetView: () => runtimeRef.current?.resetView(),
  }), []);

  useEffect(() => {
    optionsRef.current = { state, audioLevel, motionEnabled, active, powerSave };
    runtimeRef.current?.update(optionsRef.current);
  }, [state, audioLevel, motionEnabled, active, powerSave]);

  useEffect(() => {
    const container = containerRef.current;
    if (!container) return;
    let cancelled = false;
    let runtime: PurpleCompanionHandle | null = null;
    // Three and the loader live in a separate chunk; poster-only bubbles never
    // import the renderer. The server can render the same poster immediately.
    void import("@/lib/purpleCompanionRuntime").then(({ createPurpleCompanion }) => {
      if (cancelled) return;
      runtime = createPurpleCompanion(container, {
        modelUrl: PURPLE_COMPANION_MODEL,
        ...optionsRef.current,
        onStatus: (next) => { if (!cancelled) setStatus(next); },
      });
      runtimeRef.current = runtime;
    }).catch(() => { if (!cancelled) setStatus("error"); });
    return () => {
      cancelled = true;
      runtime?.dispose();
      if (runtimeRef.current === runtime) runtimeRef.current = null;
    };
  }, [attempt]);

  const buttonClass = "inline-flex min-h-10 min-w-10 items-center justify-center gap-1 rounded-xl border border-white/15 bg-white/5 px-3 text-xs text-violet-100 hover:bg-white/10 disabled:opacity-40 cursor-pointer focus-visible:outline-2 focus-visible:outline-violet-300";
  return (
    <div className={`flex min-h-0 flex-col ${className}`}>
      <div
        className="relative min-h-0 flex-1 overflow-hidden rounded-3xl focus-visible:outline-2 focus-visible:outline-violet-300"
        style={{ touchAction: "pan-y" }}
        role="group"
        aria-label={`Nimmy 3D companion. ${ORB_STATE_CONFIG[state].label}. Use arrow keys to turn or zoom; Home resets the view.`}
        tabIndex={0}
        onPointerDown={(event) => {
          if (status !== "ready") return;
          pointerRef.current = { id: event.pointerId, x: event.clientX };
          event.currentTarget.setPointerCapture(event.pointerId);
        }}
        onPointerMove={(event) => {
          const previous = pointerRef.current;
          if (!previous || previous.id !== event.pointerId) return;
          runtimeRef.current?.rotate((event.clientX - previous.x) * 0.5);
          previous.x = event.clientX;
        }}
        onPointerUp={() => { pointerRef.current = null; }}
        onPointerCancel={() => { pointerRef.current = null; }}
        onLostPointerCapture={() => { pointerRef.current = null; }}
        onKeyDown={(event) => {
          const actions: Record<string, () => void> = {
            ArrowLeft: () => runtimeRef.current?.rotate(-15),
            ArrowRight: () => runtimeRef.current?.rotate(15),
            ArrowUp: () => runtimeRef.current?.zoom(0.15),
            ArrowDown: () => runtimeRef.current?.zoom(-0.15),
            Home: () => runtimeRef.current?.resetView(),
          };
          if (actions[event.key]) { event.preventDefault(); actions[event.key](); }
        }}
      >
        {status !== "ready" && (
          <div className="pointer-events-none absolute inset-0"><PurpleCompanionPoster alt="" /></div>
        )}
        <div ref={containerRef} className="absolute inset-0" aria-hidden="true" style={{ opacity: status === "ready" ? 1 : 0 }} />
        <div className="absolute bottom-1 left-1/2 -translate-x-1/2 whitespace-nowrap rounded-full border border-violet-300/15 bg-slate-950/80 px-3 py-1 text-[10px] text-violet-100 pointer-events-none">
          {ORB_STATE_CONFIG[state].label}
        </div>
      </div>
      <div role="status" aria-live="polite" className="text-center text-xs text-slate-400">
        {status === "loading" && <span className="inline-flex items-center gap-1.5 py-1"><Loader2 className="h-3 w-3 animate-spin motion-reduce:animate-none" />Loading 3D companion…</span>}
        {status === "error" && <span className="block py-1">3D view unavailable. Showing Nimmy’s image. <button type="button" className="underline text-violet-200 cursor-pointer" onClick={() => { setStatus("loading"); setAttempt((value) => value + 1); }}>Retry 3D</button></span>}
      </div>
      {controls && (
        <div className="mt-3 flex flex-wrap justify-center gap-2" aria-label="Companion view controls">
          <button type="button" className={buttonClass} disabled={status !== "ready"} aria-label="Turn Nimmy left" onClick={() => runtimeRef.current?.rotate(-30)}><RotateCcw className="h-4 w-4" /></button>
          <button type="button" className={buttonClass} disabled={status !== "ready"} aria-label="Turn Nimmy right" onClick={() => runtimeRef.current?.rotate(30)}><RotateCw className="h-4 w-4" /></button>
          <button type="button" className={buttonClass} disabled={status !== "ready"} aria-label="Zoom out" onClick={() => runtimeRef.current?.zoom(-0.15)}><ZoomOut className="h-4 w-4" /></button>
          <button type="button" className={buttonClass} disabled={status !== "ready"} aria-label="Zoom in" onClick={() => runtimeRef.current?.zoom(0.15)}><ZoomIn className="h-4 w-4" /></button>
          <button type="button" className={buttonClass} disabled={status !== "ready"} onClick={() => runtimeRef.current?.resetView()}>Reset view</button>
        </div>
      )}
    </div>
  );
}
