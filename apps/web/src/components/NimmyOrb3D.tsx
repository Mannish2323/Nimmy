"use client";

import React, { useEffect, useRef, useState, useSyncExternalStore } from "react";
import * as THREE from "three";
import { Mic, BrainCircuit, Volume2, Droplets, Sparkles } from "lucide-react";
import HydroSlimeMascot from "@/components/HydroSlimeMascot";
import {
  DEFAULT_HYDRO_STUDIO_CONFIG,
  readHydroStudioConfig,
  subscribeHydroStudioConfig,
} from "@/lib/hydroStudioConfig";
import { computeFrameIntervalMs } from "@/lib/hudTheme";

const getStudioServerSnapshot = () => DEFAULT_HYDRO_STUDIO_CONFIG;

export type OrbState = "idle" | "listening" | "thinking" | "speaking";

export interface NimmyOrb3DProps {
  /** Controlled state override from parent UI. */
  state?: OrbState;
  /** Initial state when uncontrolled. */
  initialState?: OrbState;
  interactive?: boolean;
  compact?: boolean;
  size?: "sm" | "md" | "lg";
  audioLevel?: number;
  hudMode?: boolean;
  powerSave?: boolean;
  hudAccentColor?: string;
  rotationSpeed?: number;
  distortion?: number;
  className?: string;
  onStateChange?: (state: OrbState) => void;
}

export const ORB_STATE_CONFIG: Record<
  OrbState,
  {
    label: string;
    subtext: string;
    primaryColor: string;
    accentColor: string;
    hydroTint: string;
    glowColor: string;
    speed: number;
    bloomRadius: number;
    turbulence: number;
    icon: React.ComponentType<{ className?: string }>;
  }
> = {
  idle: {
    label: "Hydro Core • Awake",
    subtext: "Say “Hey Nimmy” or tap the sphere",
    primaryColor: "#0ea5e9", // Deep Sky Cyan
    accentColor: "#6366f1",  // Indigo Aurora
    hydroTint: "#bae6fd",
    glowColor: "rgba(14, 165, 233, 0.34)",
    speed: 0.72,
    bloomRadius: 1.0,
    turbulence: 0.32,
    icon: Droplets,
  },
  listening: {
    label: "Listening…",
    subtext: "Hydro acoustic field active",
    primaryColor: "#06b6d4", // Vivid Hydro Cyan
    accentColor: "#2dd4bf",  // Aqua Teal
    hydroTint: "#a5f3fc",
    glowColor: "rgba(6, 182, 212, 0.50)",
    speed: 1.55,
    bloomRadius: 1.08,
    turbulence: 0.72,
    icon: Mic,
  },
  thinking: {
    label: "Thinking…",
    subtext: "Synthesizing context & controlled tools",
    primaryColor: "#8b5cf6", // Luminous Violet
    accentColor: "#38bdf8",  // Electric Hydro Blue
    hydroTint: "#ddd6fe",
    glowColor: "rgba(139, 92, 246, 0.48)",
    speed: 1.75,
    bloomRadius: 1.05,
    turbulence: 0.65,
    icon: BrainCircuit,
  },
  speaking: {
    label: "Speaking",
    subtext: "Fluid natural voice synthesis",
    primaryColor: "#10b981", // Emerald Hydro
    accentColor: "#38bdf8",  // Cerulean Mist
    hydroTint: "#a7f3d0",
    glowColor: "rgba(16, 185, 129, 0.46)",
    speed: 1.38,
    bloomRadius: 1.07,
    turbulence: 0.58,
    icon: Volume2,
  },
};

const HYDRO_VERTEX_SHADER = `
  uniform float uTime;
  uniform float uSpeed;
  uniform float uTurbulence;
  uniform vec2 uPointer;

  varying vec3 vNormal;
  varying vec3 vViewDir;
  varying vec3 vLocalPos;
  varying float vWave;

  void main() {
    vLocalPos = position;
    float t = uTime * (0.65 + uSpeed * 0.35);

    // Smooth low-frequency organic fluid surface tension
    float w1 = sin(position.y * 2.1 + t * 1.4) * cos(position.x * 1.9 - t * 1.1);
    float w2 = sin((position.z - position.x) * 2.6 + t * 1.6) * 0.55;
    float pointerDist = length(position.xy - uPointer * 1.25);
    float pointerRipple = exp(-pointerDist * 1.6) * sin(pointerDist * 4.5 - t * 3.2) * 0.35;

    float disp = (w1 + w2 + pointerRipple) * 0.042 * uTurbulence;
    vWave = disp;

    vec3 displaced = position + normal * disp;
    vec4 mvPos = modelViewMatrix * vec4(displaced, 1.0);
    vNormal = normalize(normalMatrix * normal);
    vViewDir = normalize(-mvPos.xyz);
    gl_Position = projectionMatrix * mvPos;
  }
`;

const HYDRO_FRAGMENT_SHADER = `
  uniform float uTime;
  uniform vec3 uColorA;
  uniform vec3 uColorB;
  uniform vec3 uHydroTint;

  varying vec3 vNormal;
  varying vec3 vViewDir;
  varying vec3 vLocalPos;
  varying float vWave;

  void main() {
    vec3 N = normalize(vNormal);
    vec3 V = normalize(vViewDir);

    float ndotv = clamp(dot(N, V), 0.0, 1.0);
    float fresnel = pow(1.0 - ndotv, 2.8);
    float coreDepth = pow(ndotv, 1.4);

    // Flowing silk-like internal hydro caustics
    float flow1 = sin(vLocalPos.x * 2.4 + vLocalPos.y * 1.8 + uTime * 1.1);
    float flow2 = cos(vLocalPos.y * 2.6 - vLocalPos.z * 2.1 - uTime * 0.85);
    float caustic = smoothstep(-0.6, 0.9, (flow1 + flow2) * 0.5 + vWave * 6.0);

    vec3 deepInterior = mix(vec3(0.03, 0.07, 0.16), uColorB * 0.55, coreDepth * 0.72);
    vec3 auroraBand = mix(uColorA, uColorB, caustic);
    vec3 glassBody = mix(deepInterior, auroraBand, 0.42 + caustic * 0.28);
    vec3 rimGlow = mix(uColorA, uHydroTint, 0.72);

    // Dual studio softbox specular reflections for glossy liquid glass feel
    vec3 keyLight = normalize(vec3(-0.52, 0.76, 0.68));
    vec3 halfKey = normalize(keyLight + V);
    float specPrimary = pow(max(dot(N, halfKey), 0.0), 72.0);
    float specBroad = pow(max(dot(N, halfKey), 0.0), 16.0) * 0.22;

    vec3 fillLight = normalize(vec3(0.58, -0.62, 0.48));
    vec3 halfFill = normalize(fillLight + V);
    float specBounce = pow(max(dot(N, halfFill), 0.0), 22.0) * 0.34;

    vec3 finalColor =
      mix(glassBody, rimGlow, fresnel * 0.92) +
      vec3(0.95, 0.99, 1.0) * (specPrimary * 0.95 + specBroad) +
      uHydroTint * specBounce;

    float alpha = clamp(0.46 + fresnel * 0.48 + specPrimary * 0.45, 0.46, 0.96);
    gl_FragColor = vec4(finalColor, alpha);
  }
`;

export default function NimmyOrb3D({
  state,
  initialState = "idle",
  interactive = true,
  compact = false,
  size = "lg",
  audioLevel = 0.3,
  hudMode = false,
  powerSave = false,
  hudAccentColor,
  rotationSpeed = 1.0,
  distortion = 1.0,
  className = "",
  onStateChange,
}: NimmyOrb3DProps) {
  const containerRef = useRef<HTMLDivElement>(null);
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const [internalState, setInternalState] = useState<OrbState>(state ?? initialState);
  const [hatOverride, setHatOverride] = useState<boolean | null>(null);
  const [pointerPos, setPointerPos] = useState({ x: 0, y: 0 });
  const [webglFailed, setWebglFailed] = useState(false);

  const studioCfg = useSyncExternalStore(
    subscribeHydroStudioConfig,
    readHydroStudioConfig,
    getStudioServerSnapshot
  );

  const activeState = state ?? internalState;
  const showWizardHat = hatOverride ?? activeState !== "idle";
  const stateRef = useRef<OrbState>(activeState);
  const audioRef = useRef<number>(audioLevel);
  const powerSaveRef = useRef<boolean>(powerSave);
  const hudModeRef = useRef<boolean>(hudMode);
  const hudAccentRef = useRef<string | undefined>(hudAccentColor);
  const rotSpeedRef = useRef<number>(rotationSpeed);
  const distortionRef = useRef<number>(distortion);

  const mouseRef = useRef({
    x: 0,
    y: 0,
    targetX: 0,
    targetY: 0,
  });

  useEffect(() => {
    stateRef.current = activeState;
  }, [activeState]);

  useEffect(() => {
    audioRef.current = audioLevel;
  }, [audioLevel]);

  useEffect(() => {
    powerSaveRef.current = powerSave;
  }, [powerSave]);

  useEffect(() => {
    hudModeRef.current = hudMode;
  }, [hudMode]);

  useEffect(() => {
    hudAccentRef.current = hudAccentColor;
  }, [hudAccentColor]);

  useEffect(() => {
    rotSpeedRef.current = rotationSpeed;
  }, [rotationSpeed]);

  useEffect(() => {
    distortionRef.current = distortion;
  }, [distortion]);

  useEffect(() => {
    const canvas = canvasRef.current;
    const container = containerRef.current;
    if (!canvas || !container) return;

    let width = container.clientWidth || 320;
    let height = container.clientHeight || 320;

    let renderer: THREE.WebGLRenderer;
    try {
      renderer = new THREE.WebGLRenderer({
        canvas,
        alpha: true,
        antialias: true,
        powerPreference: "high-performance",
      });
    } catch {
      const raf = requestAnimationFrame(() => setWebglFailed(true));
      return () => cancelAnimationFrame(raf);
    }

    const handleContextLost = (ev: Event) => {
      ev.preventDefault();
      setWebglFailed(true);
    };
    canvas.addEventListener("webglcontextlost", handleContextLost);

    const scene = new THREE.Scene();
    const camera = new THREE.PerspectiveCamera(42, width / height, 0.1, 100);
    camera.position.z = 4.9;

    renderer.setSize(width, height);
    renderer.setPixelRatio(
      Math.min(typeof window !== "undefined" ? window.devicePixelRatio : 1, 2)
    );

    const reducedMotion =
      typeof window !== "undefined" &&
      window.matchMedia("(prefers-reduced-motion: reduce)").matches;

    const initialConfig = ORB_STATE_CONFIG[stateRef.current];
    const baseColorA = new THREE.Color(initialConfig.primaryColor);
    const baseColorB = new THREE.Color(initialConfig.accentColor);
    const baseHydroTint = new THREE.Color(initialConfig.hydroTint);

    // Pre-allocated scratch colors so animate() performs zero heap allocations per frame
    const scratchTargetA = new THREE.Color();
    const scratchTargetB = new THREE.Color();
    const scratchTargetHydro = new THREE.Color();
    const scratchMoteColor = new THREE.Color();

    // 1. Fine Luminous Internal Hydro Motes (220 soft circular points, zero spiky bursts)
    const particleCount = 220;
    const particleGeo = new THREE.BufferGeometry();
    const positions = new Float32Array(particleCount * 3);
    const colors = new Float32Array(particleCount * 3);
    const orbitRadii = new Float32Array(particleCount);
    const orbitPhases = new Float32Array(particleCount);
    const orbitSpeeds = new Float32Array(particleCount);
    const orbitTilts = new Float32Array(particleCount);

    for (let i = 0; i < particleCount; i++) {
      const u = ((i + 0.5) / particleCount) * 2 - 1;
      const theta = Math.PI * (1 + Math.sqrt(5)) * i;
      const radius = 0.48 + ((i * 37) % 100) / 100 * 0.88;
      const xy = Math.sqrt(Math.max(0, 1 - u * u));

      positions[i * 3] = radius * xy * Math.cos(theta);
      positions[i * 3 + 1] = radius * u;
      positions[i * 3 + 2] = radius * xy * Math.sin(theta);

      orbitRadii[i] = radius;
      orbitPhases[i] = theta;
      orbitSpeeds[i] = 0.25 + ((i * 19) % 10) * 0.045;
      orbitTilts[i] = u;

      scratchMoteColor.copy(baseColorA).lerp(baseHydroTint, (i % 5) / 4);
      colors[i * 3] = scratchMoteColor.r;
      colors[i * 3 + 1] = scratchMoteColor.g;
      colors[i * 3 + 2] = scratchMoteColor.b;
    }

    particleGeo.setAttribute("position", new THREE.BufferAttribute(positions, 3));
    particleGeo.setAttribute("color", new THREE.BufferAttribute(colors, 3));

    const pCanvas = document.createElement("canvas");
    pCanvas.width = 64;
    pCanvas.height = 64;
    const ctx = pCanvas.getContext("2d");
    if (ctx) {
      const grad = ctx.createRadialGradient(32, 32, 0, 32, 32, 32);
      grad.addColorStop(0, "rgba(255, 255, 255, 0.95)");
      grad.addColorStop(0.28, "rgba(255, 255, 255, 0.55)");
      grad.addColorStop(0.65, "rgba(255, 255, 255, 0.10)");
      grad.addColorStop(1, "rgba(255, 255, 255, 0)");
      ctx.fillStyle = grad;
      ctx.fillRect(0, 0, 64, 64);
    }
    const particleTexture = new THREE.CanvasTexture(pCanvas);

    const particleMat = new THREE.PointsMaterial({
      size: 0.06,
      map: particleTexture,
      transparent: true,
      opacity: 0.72,
      vertexColors: true,
      blending: THREE.AdditiveBlending,
      depthWrite: false,
    });

    const particleCloud = new THREE.Points(particleGeo, particleMat);
    scene.add(particleCloud);

    // 2. Smooth High-Tessellation Hydro Liquid Glass Sphere
    const bubbleGeo = new THREE.SphereGeometry(1.48, 72, 72);
    const bubbleUniforms = {
      uTime: { value: 0 },
      uSpeed: { value: initialConfig.speed },
      uTurbulence: { value: initialConfig.turbulence },
      uPointer: { value: new THREE.Vector2(0, 0) },
      uColorA: { value: baseColorA.clone() },
      uColorB: { value: baseColorB.clone() },
      uHydroTint: { value: baseHydroTint.clone() },
    };
    const bubbleMat = new THREE.ShaderMaterial({
      vertexShader: HYDRO_VERTEX_SHADER,
      fragmentShader: HYDRO_FRAGMENT_SHADER,
      uniforms: bubbleUniforms,
      transparent: true,
      depthWrite: false,
    });
    const bubbleMesh = new THREE.Mesh(bubbleGeo, bubbleMat);
    scene.add(bubbleMesh);

    // 3. Single Subtle Fresnel Meniscus Rim Halo (sleek specular edge, no clutter)
    const haloGeo = new THREE.RingGeometry(1.53, 1.565, 96);
    const haloMat = new THREE.MeshBasicMaterial({
      color: baseHydroTint,
      transparent: true,
      opacity: 0.22,
      side: THREE.DoubleSide,
      blending: THREE.AdditiveBlending,
      depthWrite: false,
    });
    const haloMesh = new THREE.Mesh(haloGeo, haloMat);
    scene.add(haloMesh);

    // 4. Optional openclaw-jarvis-ui HUD Icosahedron Wireframe Shell
    const wireGeo = new THREE.IcosahedronGeometry(1.76, 2);
    const wireMat = new THREE.MeshBasicMaterial({
      color: baseColorA,
      wireframe: true,
      transparent: true,
      opacity: hudModeRef.current ? 0.24 : 0.0,
      depthWrite: false,
    });
    const wireMesh = new THREE.Mesh(wireGeo, wireMat);
    wireMesh.visible = hudModeRef.current;
    scene.add(wireMesh);

    const handleMouseMove = (e: MouseEvent) => {
      const rect = container.getBoundingClientRect();
      const x = ((e.clientX - rect.left) / rect.width) * 2 - 1;
      const y = -(((e.clientY - rect.top) / rect.height) * 2 - 1);
      mouseRef.current.targetX = x * 0.35;
      mouseRef.current.targetY = y * 0.35;
    };

    const handleMouseLeave = () => {
      mouseRef.current.targetX = 0;
      mouseRef.current.targetY = 0;
    };

    container.addEventListener("mousemove", handleMouseMove);
    container.addEventListener("mouseleave", handleMouseLeave);

    let animationFrameId = 0;
    const clock = new THREE.Clock();
    let currentScale = 1.0;
    let lastRenderTs = 0;

    const animate = (nowTs: number = 0) => {
      animationFrameId = requestAnimationFrame(animate);
      if (typeof document !== "undefined" && document.hidden) return;
      const minInterval = computeFrameIntervalMs(powerSaveRef.current, reducedMotion);
      if (nowTs - lastRenderTs < minInterval) return;
      lastRenderTs = nowTs;

      const rawTime = clock.getElapsedTime();
      const time = reducedMotion ? rawTime * 0.22 : rawTime;

      const config = ORB_STATE_CONFIG[stateRef.current];
      const overrideHex = hudAccentRef.current;
      scratchTargetA.set(overrideHex && stateRef.current === "idle" ? overrideHex : config.primaryColor);
      scratchTargetB.set(config.accentColor);
      scratchTargetHydro.set(overrideHex && stateRef.current === "idle" ? overrideHex : config.hydroTint);

      haloMat.color.lerp(scratchTargetHydro, 0.06);
      bubbleUniforms.uColorA.value.lerp(scratchTargetA, 0.06);
      bubbleUniforms.uColorB.value.lerp(scratchTargetB, 0.06);
      bubbleUniforms.uHydroTint.value.lerp(scratchTargetHydro, 0.06);

      bubbleUniforms.uTime.value = time;
      bubbleUniforms.uSpeed.value +=
        (config.speed * rotSpeedRef.current - bubbleUniforms.uSpeed.value) * 0.06;
      bubbleUniforms.uTurbulence.value +=
        (config.turbulence * distortionRef.current - bubbleUniforms.uTurbulence.value) * 0.06;

      const audioBoost = Math.max(0, Math.min(1, audioRef.current)) * 0.08;
      const targetScale = config.bloomRadius + audioBoost;
      currentScale += (targetScale - currentScale) * 0.06;

      const speed = config.speed;
      const isAwake = stateRef.current !== "idle";

      const posAttr = particleGeo.attributes.position as THREE.BufferAttribute;
      const colorAttr = particleGeo.attributes.color as THREE.BufferAttribute;
      const currentPos = posAttr.array as Float32Array;
      const rColor = colorAttr.array as Float32Array;

      particleMat.size = isAwake ? 0.072 : 0.052;
      particleMat.opacity = powerSaveRef.current ? 0.35 : isAwake ? 0.84 : 0.58;

      for (let i = 0; i < particleCount; i++) {
        const angle = orbitPhases[i] + time * orbitSpeeds[i] * speed;
        const yBase = orbitTilts[i];
        const yFlow = Math.sin(angle * 0.7 + i * 0.13) * 0.12;
        const y = Math.max(-0.98, Math.min(0.98, yBase + yFlow));
        const xy = Math.sqrt(Math.max(0, 1 - y * y));
        const rad = orbitRadii[i] * currentScale * (0.96 + 0.04 * Math.sin(time * 1.6 + i));

        currentPos[i * 3] = rad * xy * Math.cos(angle);
        currentPos[i * 3 + 1] = rad * y;
        currentPos[i * 3 + 2] = rad * xy * Math.sin(angle);

        const blend = (Math.sin(time * 0.9 + orbitPhases[i]) + 1) * 0.5;
        scratchMoteColor.copy(scratchTargetA).lerp(scratchTargetHydro, blend);
        rColor[i * 3] = scratchMoteColor.r;
        rColor[i * 3 + 1] = scratchMoteColor.g;
        rColor[i * 3 + 2] = scratchMoteColor.b;
      }

      posAttr.needsUpdate = true;
      colorAttr.needsUpdate = true;

      const squash = Math.sin(time * 1.45 * speed) * (isAwake ? 0.022 : 0.01);
      bubbleMesh.scale.set(
        currentScale * (1 + squash),
        currentScale * (1 - squash),
        currentScale * (1 + squash * 0.4)
      );

      haloMesh.scale.setScalar(currentScale * (1 + Math.sin(time * 1.8) * 0.014));
      haloMat.opacity = (isAwake ? 0.34 : 0.18) + Math.sin(time * 2.0) * 0.05;

      wireMesh.visible = hudModeRef.current;
      if (wireMesh.visible) {
        wireMat.color.lerp(scratchTargetA, 0.08);
        wireMat.opacity = powerSaveRef.current
          ? 0.2
          : isAwake
          ? 0.42 + audioBoost * 1.6
          : 0.28;
        wireMesh.rotation.y = time * 0.24 * speed * rotSpeedRef.current;
        wireMesh.rotation.x = Math.sin(time * 0.25) * 0.22;
        wireMesh.scale.setScalar(currentScale * (1 + audioBoost * 0.8));
      }

      mouseRef.current.x += (mouseRef.current.targetX - mouseRef.current.x) * 0.08;
      mouseRef.current.y += (mouseRef.current.targetY - mouseRef.current.y) * 0.08;
      bubbleUniforms.uPointer.value.set(mouseRef.current.x, mouseRef.current.y);

      scene.rotation.y = mouseRef.current.x * 0.45;
      scene.rotation.x = -mouseRef.current.y * 0.45;

      renderer.render(scene, camera);
    };

    animate(0);

    const handleResize = () => {
      if (!container) return;
      width = container.clientWidth || 320;
      height = container.clientHeight || 320;
      camera.aspect = width / height;
      camera.updateProjectionMatrix();
      renderer.setSize(width, height);
    };

    const resizeObserver = new ResizeObserver(handleResize);
    resizeObserver.observe(container);

    return () => {
      cancelAnimationFrame(animationFrameId);
      canvas.removeEventListener("webglcontextlost", handleContextLost);
      container.removeEventListener("mousemove", handleMouseMove);
      container.removeEventListener("mouseleave", handleMouseLeave);
      resizeObserver.disconnect();
      renderer.dispose();
      particleGeo.dispose();
      particleMat.dispose();
      bubbleGeo.dispose();
      bubbleMat.dispose();
      haloGeo.dispose();
      haloMat.dispose();
      wireGeo.dispose();
      wireMat.dispose();
      particleTexture.dispose();
    };
  }, []);

  const handleStateClick = (nextState: OrbState) => {
    setInternalState(nextState);
    if (onStateChange) onStateChange(nextState);
  };

  const currentConfig = ORB_STATE_CONFIG[activeState];
  const StateIcon = currentConfig.icon;

  const sizeClasses = {
    sm: "w-[200px] h-[200px]",
    md: "w-[280px] h-[280px]",
    lg: "w-[300px] h-[300px] sm:w-[360px] sm:h-[360px]",
  }[size];

  const mascotSize = {
    sm: 150,
    md: 210,
    lg: 256,
  }[size];

  return (
    <div
      className={`relative flex flex-col items-center select-none ${
        hudMode ? "w-full h-full" : ""
      } ${className}`}
    >
      <div
        ref={containerRef}
        role={interactive ? "button" : undefined}
        tabIndex={interactive ? 0 : undefined}
        aria-label={`Nimmy Hydro Mascot — ${currentConfig.label}`}
        className={`relative ${hudMode ? "w-full h-full" : sizeClasses} flex items-center justify-center ${
          interactive ? "cursor-pointer" : ""
        }`}
        onMouseMove={(e) => {
          const rect = e.currentTarget.getBoundingClientRect();
          const x = ((e.clientX - rect.left) / rect.width) * 2 - 1;
          const y = ((e.clientY - rect.top) / rect.height) * 2 - 1;
          setPointerPos({ x, y });
        }}
        onMouseLeave={() => setPointerPos({ x: 0, y: 0 })}
        onClick={() => {
          if (!interactive) return;
          const states: OrbState[] = ["idle", "listening", "thinking", "speaking"];
          const next = states[(states.indexOf(activeState) + 1) % states.length];
          handleStateClick(next);
        }}
        onKeyDown={(e) => {
          if (!interactive) return;
          if (e.key === "Enter" || e.key === " ") {
            e.preventDefault();
            const states: OrbState[] = ["idle", "listening", "thinking", "speaking"];
            const next = states[(states.indexOf(activeState) + 1) % states.length];
            handleStateClick(next);
          }
        }}
      >
        {webglFailed ? (
          <div
            className="w-3/4 h-3/4 rounded-full border border-white/25 backdrop-blur-xl transition-all duration-500 animate-pulse"
            style={{
              background: `radial-gradient(circle at 30% 25%, rgba(255,255,255,0.45), ${currentConfig.primaryColor}55 48%, ${currentConfig.accentColor}25 100%)`,
              boxShadow: `0 0 56px ${currentConfig.glowColor}`,
            }}
          />
        ) : (
          <canvas
            ref={canvasRef}
            className={`absolute inset-0 w-full h-full block pointer-events-none ${
              hudMode ? "opacity-100" : "opacity-65"
            }`}
          />
        )}

        {hudMode && (
          <div
            aria-hidden="true"
            className="pointer-events-none absolute inset-2 z-20"
          >
            <span className="absolute top-0 left-0 w-5 h-5 border-t-2 border-l-2 hud-accent-border" />
            <span className="absolute top-0 right-0 w-5 h-5 border-t-2 border-r-2 hud-accent-border" />
            <span className="absolute bottom-0 left-0 w-5 h-5 border-b-2 border-l-2 hud-accent-border" />
            <span className="absolute bottom-0 right-0 w-5 h-5 border-b-2 border-r-2 hud-accent-border" />
            <span className="absolute bottom-1.5 left-2.5 font-hud-mono text-[10px] tracking-[0.22em] uppercase hud-accent-text">
              {activeState.toUpperCase()}
            </span>
            <span className="absolute top-1.5 right-2.5 font-hud-mono text-[10px] tracking-widest hud-accent-text opacity-85">
              {powerSave ? "15FPS" : "60FPS"}
            </span>
          </div>
        )}

        {/* Render HydroSlimeMascot only outside JARVIS HUD mode */}
        {!hudMode && (
          <div className="relative z-10 flex items-center justify-center">
            <HydroSlimeMascot
              state={
                studioCfg.sleepMode && activeState === "idle"
                  ? "sleeping"
                  : activeState === "idle"
                  ? studioCfg.mood
                  : activeState
              }
              size={mascotSize}
              showHat={showWizardHat}
              hatMode={hatOverride !== null ? undefined : studioCfg.hat}
              slimeTheme={studioCfg.theme}
              eyeStyle={studioCfg.eyeStyle}
              animationSpeed={studioCfg.animationSpeed}
              showRipples={!compact}
              pointer={pointerPos}
            />
          </div>
        )}

        {/* Ambient Hydro Radial Bloom behind Sphere */}
        <div
          className="absolute inset-6 rounded-full blur-[64px] pointer-events-none transition-all duration-700 -z-10"
          style={{ background: hudAccentColor || currentConfig.glowColor }}
        />
      </div>

      {!compact && !hudMode && (
        <>
          {/* State Badge & Subtext */}
          <div className="mt-2 flex flex-col items-center gap-1.5 text-center">
            <div
              className="inline-flex items-center gap-2 px-3.5 py-1.5 rounded-full text-xs font-semibold backdrop-blur-xl border transition-all duration-300"
              style={{
                borderColor: `${currentConfig.primaryColor}55`,
                background: `${currentConfig.primaryColor}18`,
                color: "#f8fafc",
              }}
            >
              <StateIcon className="w-3.5 h-3.5" />
              <span>{currentConfig.label}</span>
            </div>
            <p className="text-xs text-slate-400 tracking-wide">
              {currentConfig.subtext}
            </p>
          </div>

          {/* Interactive State Selector + Wizard Hat Toggle Pills */}
          {interactive && (
            <div className="mt-4 flex flex-wrap items-center justify-center gap-1.5 bg-white/[0.04] border border-white/10 rounded-full p-1 backdrop-blur-xl shadow-lg shadow-black/20">
              {(["idle", "listening", "thinking", "speaking"] as OrbState[]).map(
                (st) => {
                  const active = activeState === st;
                  return (
                    <button
                      key={st}
                      type="button"
                      onClick={(e) => {
                        e.stopPropagation();
                        handleStateClick(st);
                      }}
                      className={`px-3 py-1.5 rounded-full text-xs font-medium capitalize transition-all duration-200 cursor-pointer ${
                        active
                          ? "bg-sky-400/25 text-sky-100 border border-sky-300/45 shadow-sm"
                          : "text-slate-400 hover:text-white border border-transparent"
                      }`}
                    >
                      {st}
                    </button>
                  );
                }
              )}
              <button
                type="button"
                onClick={(e) => {
                  e.stopPropagation();
                  setHatOverride((prev) =>
                    prev === null ? !showWizardHat : !prev
                  );
                }}
                title="Toggle Jadugar Wizard Hat"
                className={`inline-flex items-center gap-1 px-3 py-1.5 rounded-full text-xs font-medium transition-all duration-200 cursor-pointer ${
                  showWizardHat
                    ? "bg-amber-400/20 text-amber-200 border border-amber-300/40"
                    : "text-slate-400 hover:text-white border border-transparent"
                }`}
              >
                <Sparkles className="w-3 h-3" />
                <span>Hat</span>
              </button>
            </div>
          )}
        </>
      )}
    </div>
  );
}
