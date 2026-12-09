"use client";

import React, { useEffect, useRef } from "react";
import { computeFrameIntervalMs, type VisualizerMode } from "@/lib/hudTheme";

export interface AudioVisualizerHUDProps {
  mode: VisualizerMode;
  active: boolean;
  audioLevel: number;
  frequencyBins?: Uint8Array | null;
  powerSave?: boolean;
  accentRgb?: string;
  hue?: number;
  className?: string;
}

/**
 * Three-layer Audio Visualizer (Ring, Spectrum, Waveform) adapted from
 * openclaw-jarvis-ui/src/components/spectrum.js with power-save & reduced-motion support.
 */
export default function AudioVisualizerHUD({
  mode,
  active,
  audioLevel,
  frequencyBins,
  powerSave = false,
  accentRgb = "56, 189, 248",
  hue = 199,
  className = "",
}: AudioVisualizerHUDProps) {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const propsRef = useRef({ mode, active, audioLevel, frequencyBins, powerSave, accentRgb, hue });

  useEffect(() => {
    propsRef.current = { mode, active, audioLevel, frequencyBins, powerSave, accentRgb, hue };
  }, [mode, active, audioLevel, frequencyBins, powerSave, accentRgb, hue]);

  useEffect(() => {
    if (mode === "off") return;
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext("2d");
    if (!ctx) return;

    const reducedMotion =
      typeof window !== "undefined" &&
      window.matchMedia("(prefers-reduced-motion: reduce)").matches;

    const syncSize = () => {
      const w = canvas.offsetWidth || 280;
      const h = canvas.offsetHeight || 96;
      if (canvas.width !== w || canvas.height !== h) {
        canvas.width = w;
        canvas.height = h;
      }
    };
    syncSize();
    const ro = new ResizeObserver(syncSize);
    ro.observe(canvas);

    let rafId = 0;
    let lastDraw = 0;
    let phase = 0;

    const sampleBin = (index: number, count: number): number => {
      const { frequencyBins: bins, active: isActive, audioLevel: level } = propsRef.current;
      if (bins && bins.length > 0 && isActive) {
        const mapped = Math.min(bins.length - 1, Math.floor((index / count) * (bins.length * 0.65)));
        return bins[mapped] / 255;
      }
      if (!isActive) {
        const idlePulse =
          0.11 +
          Math.sin(phase * 0.9 + index * 0.22) * 0.045 +
          Math.cos(phase * 0.5 - index * 0.14) * 0.025;
        return Math.max(0.05, idlePulse);
      }
      const wave =
        Math.sin(phase * 2.3 + index * 0.28) * 0.35 +
        Math.cos(phase * 1.4 - index * 0.19) * 0.25 +
        0.4;
      return Math.max(0.05, Math.min(1, wave * Math.max(0.2, level)));
    };

    const draw = (ts: number = 0) => {
      rafId = requestAnimationFrame(draw);
      if (typeof document !== "undefined" && document.hidden) return;
      const { mode: m, powerSave: ps, accentRgb: rgb, hue: h } = propsRef.current;
      if (m === "off") return;

      const interval = computeFrameIntervalMs(ps, reducedMotion);
      if (ts - lastDraw < interval) return;
      lastDraw = ts;
      phase += reducedMotion ? 0.02 : ps ? 0.14 : 0.07;

      const width = canvas.width;
      const height = canvas.height;
      ctx.clearRect(0, 0, width, height);

      if (m === "spectrum") {
        const bars = 48;
        const barWidth = width / bars;
        ctx.strokeStyle = `rgba(${rgb}, 0.16)`;
        ctx.lineWidth = 1;
        for (let r = 1; r <= 3; r++) {
          const gy = (height * r) / 4;
          ctx.beginPath();
          ctx.moveTo(0, gy);
          ctx.lineTo(width, gy);
          ctx.stroke();
        }
        for (let i = 0; i < bars; i++) {
          const val = sampleBin(i, bars);
          const bh = Math.max(3, val * (height - 18));
          const barHue = (h + (i / bars) * 26) % 360;
          ctx.fillStyle = `hsla(${barHue}, 95%, 60%, 0.85)`;
          ctx.fillRect(i * barWidth + 1, height - 14 - bh, Math.max(2, barWidth - 2), bh);
        }
        ctx.fillStyle = `rgba(${rgb}, 0.72)`;
        ctx.font = '10px "Share Tech Mono", monospace';
        ctx.textAlign = "center";
        const labels = ["0", "1K", "2K", "4K", "8K", "16K"];
        labels.forEach((lbl, idx) => {
          const lx = Math.max(12, Math.min(width - 12, (width / (labels.length - 1)) * idx));
          ctx.fillText(lbl, lx, height - 2);
        });
      } else if (m === "waveform") {
        const pts = 72;
        ctx.beginPath();
        for (let i = 0; i < pts; i++) {
          const x = (i / (pts - 1)) * width;
          const amp = sampleBin(i, pts) * (height * 0.38);
          const y = height / 2 + Math.sin(phase * 3 + i * 0.35) * amp;
          if (i === 0) ctx.moveTo(x, y);
          else ctx.lineTo(x, y);
        }
        ctx.strokeStyle = `rgba(${rgb}, 0.92)`;
        ctx.lineWidth = 2;
        ctx.stroke();
      } else if (m === "ring") {
        const cx = width / 2;
        const cy = height / 2;
        const baseR = Math.min(width, height) * 0.34;
        const numPts = 96;
        for (let ring = 0; ring < 3; ring++) {
          const ringR = baseR * (0.76 + ring * 0.14);
          ctx.beginPath();
          for (let i = 0; i < numPts; i++) {
            const val = sampleBin((i + ring * 11) % numPts, numPts);
            const dynR = ringR * (1 + val * 0.22);
            const ang = (i / numPts) * Math.PI * 2;
            const px = cx + Math.cos(ang) * dynR;
            const py = cy + Math.sin(ang) * dynR;
            if (i === 0) ctx.moveTo(px, py);
            else ctx.lineTo(px, py);
          }
          ctx.closePath();
          ctx.strokeStyle = `rgba(${rgb}, ${0.65 - ring * 0.18})`;
          ctx.lineWidth = 2 - ring * 0.35;
          ctx.stroke();
        }
      }
    };

    rafId = requestAnimationFrame(draw);
    return () => {
      cancelAnimationFrame(rafId);
      ro.disconnect();
    };
  }, [mode]);

  if (mode === "off") return null;

  return (
    <canvas
      ref={canvasRef}
      aria-label={`Audio ${mode} visualizer`}
      className={`w-full h-full block pointer-events-none ${className}`}
    />
  );
}
