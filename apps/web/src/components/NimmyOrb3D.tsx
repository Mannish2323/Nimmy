"use client";

import React, { useEffect, useRef, useState } from "react";
import * as THREE from "three";
import { Mic, Sparkles, BrainCircuit, Volume2 } from "lucide-react";

export type OrbState = "idle" | "listening" | "thinking" | "speaking";

interface NimmyOrb3DProps {
  initialState?: OrbState;
  interactive?: boolean;
  size?: "sm" | "md" | "lg";
  className?: string;
  onStateChange?: (state: OrbState) => void;
}

const STATE_CONFIG: Record<
  OrbState,
  {
    label: string;
    subtext: string;
    primaryColor: string;
    accentColor: string;
    glowColor: string;
    speed: number;
    bloomRadius: number;
    particleSpread: number;
    particleCount: number;
    icon: React.ComponentType<{ className?: string }>;
  }
> = {
  idle: {
    label: "Awake & Listening",
    subtext: "Say “Hey Nimmy” or speak anytime",
    primaryColor: "#f59e0b", // Warm Ghibli Amber Firefly
    accentColor: "#fbbf24",  // Celestial Lantern Gold
    glowColor: "rgba(245, 158, 11, 0.45)",
    speed: 0.85,
    bloomRadius: 1.15,
    particleSpread: 1.6,
    particleCount: 950,
    icon: Sparkles,
  },
  listening: {
    label: "Capturing Voice…",
    subtext: "Voice stream active • 48 kHz",
    primaryColor: "#38bdf8", // Ghibli Sky Cerulean
    accentColor: "#34d399",  // Meadow Mist Green
    glowColor: "rgba(56, 189, 248, 0.6)",
    speed: 2.2,
    bloomRadius: 1.85,
    particleSpread: 2.3,
    particleCount: 1200,
    icon: Mic,
  },
  thinking: {
    label: "Synthesizing Intelligence…",
    subtext: "Multi-lingual cognitive reasoning",
    primaryColor: "#ea580c", // Calcifer Sunset Ember
    accentColor: "#fbbf24",  // Radiant Warm Gold
    glowColor: "rgba(234, 88, 12, 0.58)",
    speed: 2.5,
    bloomRadius: 1.65,
    particleSpread: 2.1,
    particleCount: 1100,
    icon: BrainCircuit,
  },
  speaking: {
    label: "Nimmy Speaking",
    subtext: "Fluid natural voice audio",
    primaryColor: "#10b981", // Enchanted Forest Emerald
    accentColor: "#fde047",  // Sunlit Blossom Gold
    glowColor: "rgba(16, 185, 129, 0.55)",
    speed: 1.9,
    bloomRadius: 1.75,
    particleSpread: 2.2,
    particleCount: 1150,
    icon: Volume2,
  },
};

export default function NimmyOrb3D({
  initialState = "idle",
  interactive = true,
  size = "lg",
  className = "",
  onStateChange,
}: NimmyOrb3DProps) {
  const containerRef = useRef<HTMLDivElement>(null);
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const [currentState, setCurrentState] = useState<OrbState>(initialState);
  const stateRef = useRef<OrbState>(initialState);
  stateRef.current = currentState;

  const mouseRef = useRef({ x: 0, y: 0, targetX: 0, targetY: 0, isHovering: false });

  useEffect(() => {
    const canvas = canvasRef.current;
    const container = containerRef.current;
    if (!canvas || !container) return;

    let width = container.clientWidth || 380;
    let height = container.clientHeight || 380;

    // 1. Scene & Camera Setup
    const scene = new THREE.Scene();
    const camera = new THREE.PerspectiveCamera(45, width / height, 0.1, 100);
    camera.position.z = 4.8;

    // 2. High-Performance WebGL Renderer (Additive Blending, No heavy textures)
    const renderer = new THREE.WebGLRenderer({
      canvas,
      alpha: true,
      antialias: true,
      powerPreference: "high-performance",
    });
    renderer.setSize(width, height);
    renderer.setPixelRatio(Math.min(typeof window !== "undefined" ? window.devicePixelRatio : 1, 2));

    // 3. Fluid ChatGPT-Style Particle Sphere Cloud (1200 Points)
    const particleCount = 1200;
    const particleGeo = new THREE.BufferGeometry();
    const positions = new Float32Array(particleCount * 3);
    const originalPositions = new Float32Array(particleCount * 3);
    const colors = new Float32Array(particleCount * 3);
    const phaseOffsets = new Float32Array(particleCount);

    const baseColorA = new THREE.Color(STATE_CONFIG[currentState].primaryColor);
    const baseColorB = new THREE.Color(STATE_CONFIG[currentState].accentColor);

    for (let i = 0; i < particleCount; i++) {
      // Golden Spiral Spherical Distribution
      const phi = Math.acos(1 - (2 * (i + 0.5)) / particleCount);
      const theta = Math.PI * (1 + Math.sqrt(5)) * i;
      const r = 1.25 + (Math.random() - 0.5) * 0.35;

      const x = r * Math.sin(phi) * Math.cos(theta);
      const y = r * Math.sin(phi) * Math.sin(theta);
      const z = r * Math.cos(phi);

      positions[i * 3] = x;
      positions[i * 3 + 1] = y;
      positions[i * 3 + 2] = z;

      originalPositions[i * 3] = x;
      originalPositions[i * 3 + 1] = y;
      originalPositions[i * 3 + 2] = z;

      phaseOffsets[i] = Math.random() * Math.PI * 2;

      // Color variation between primary and accent
      const mixRatio = Math.random();
      const mixed = baseColorA.clone().lerp(baseColorB, mixRatio);
      colors[i * 3] = mixed.r;
      colors[i * 3 + 1] = mixed.g;
      colors[i * 3 + 2] = mixed.b;
    }

    particleGeo.setAttribute("position", new THREE.BufferAttribute(positions, 3));
    particleGeo.setAttribute("color", new THREE.BufferAttribute(colors, 3));

    // Circular soft particle texture created with canvas
    const createParticleTexture = () => {
      const pCanvas = document.createElement("canvas");
      pCanvas.width = 64;
      pCanvas.height = 64;
      const ctx = pCanvas.getContext("2d");
      if (ctx) {
        const grad = ctx.createRadialGradient(32, 32, 0, 32, 32, 32);
        grad.addColorStop(0, "rgba(255, 255, 255, 1)");
        grad.addColorStop(0.35, "rgba(255, 255, 255, 0.8)");
        grad.addColorStop(0.7, "rgba(255, 255, 255, 0.2)");
        grad.addColorStop(1, "rgba(255, 255, 255, 0)");
        ctx.fillStyle = grad;
        ctx.fillRect(0, 0, 64, 64);
      }
      return new THREE.CanvasTexture(pCanvas);
    };

    const particleTexture = createParticleTexture();

    const particleMat = new THREE.PointsMaterial({
      size: 0.085,
      map: particleTexture,
      transparent: true,
      vertexColors: true,
      blending: THREE.AdditiveBlending,
      depthWrite: false,
    });

    const particleCloud = new THREE.Points(particleGeo, particleMat);
    scene.add(particleCloud);

    // 4. Inner Luminous Core (Soft glowing energy center)
    const coreGeo = new THREE.SphereGeometry(0.75, 32, 32);
    const coreMat = new THREE.MeshBasicMaterial({
      color: baseColorA,
      transparent: true,
      opacity: 0.35,
      blending: THREE.AdditiveBlending,
    });
    const coreMesh = new THREE.Mesh(coreGeo, coreMat);
    scene.add(coreMesh);

    // Mouse Tracking
    const handleMouseMove = (e: MouseEvent) => {
      const rect = container.getBoundingClientRect();
      const x = ((e.clientX - rect.left) / rect.width) * 2 - 1;
      const y = -(((e.clientY - rect.top) / rect.height) * 2 - 1);
      mouseRef.current.targetX = x * 0.45;
      mouseRef.current.targetY = y * 0.45;
      mouseRef.current.isHovering = true;
    };

    const handleMouseLeave = () => {
      mouseRef.current.targetX = 0;
      mouseRef.current.targetY = 0;
      mouseRef.current.isHovering = false;
    };

    container.addEventListener("mousemove", handleMouseMove);
    container.addEventListener("mouseleave", handleMouseLeave);

    // 60 FPS Fluid Harmonic Animation Loop
    let animationFrameId: number;
    let clock = new THREE.Clock();
    let currentScale = 1.0;

    const animate = () => {
      animationFrameId = requestAnimationFrame(animate);
      const delta = clock.getDelta();
      const time = clock.getElapsedTime();

      const config = STATE_CONFIG[stateRef.current];
      const targetColorA = new THREE.Color(config.primaryColor);
      const targetColorB = new THREE.Color(config.accentColor);

      // Smooth color transitions across points
      coreMat.color.lerp(targetColorA, 0.08);

      const colorAttr = particleGeo.attributes.color as THREE.BufferAttribute;
      const posAttr = particleGeo.attributes.position as THREE.BufferAttribute;
      const currentPos = posAttr.array as Float32Array;

      // Expand / bloom scale based on voice state
      const targetScale = config.bloomRadius;
      currentScale += (targetScale - currentScale) * 0.06;

      const speed = config.speed;

      const isAwake =
        stateRef.current === "listening" ||
        stateRef.current === "speaking" ||
        stateRef.current === "thinking";

      // Dynamically adjust particle size on awake command
      particleMat.size = isAwake ? 0.125 : 0.085;

      for (let i = 0; i < particleCount; i++) {
        const ox = originalPositions[i * 3];
        const oy = originalPositions[i * 3 + 1];
        const oz = originalPositions[i * 3 + 2];
        const offset = phaseOffsets[i];

        // Fluid undulating harmonic wave displacement
        const wave = Math.sin(time * 2.4 * speed + offset) * 0.14 * currentScale;
        const wave2 = Math.cos(time * 1.8 * speed + ox * 2.0) * 0.09;

        // Floating particle beam vertical drift on awake command
        const upwardFloat = isAwake
          ? Math.sin(time * 2.5 + offset * 2.0) * 0.28 + (Math.cos(time * 1.5 + ox) * 0.15)
          : 0.0;

        // Beam particle outward flare for a subset of particles
        const beamBurst = (isAwake && i % 4 === 0)
          ? 1.35 + Math.sin(time * 4.0 + offset) * 0.25
          : 1.0;

        const dynamicR = (currentScale + wave + wave2) * beamBurst;

        currentPos[i * 3] = ox * dynamicR;
        currentPos[i * 3 + 1] = (oy * dynamicR) + upwardFloat;
        currentPos[i * 3 + 2] = oz * dynamicR;

        // Dynamic color breathing & golden beam sparkle
        const rColor = (colorAttr.array as Float32Array);
        const lerpFactor = (Math.sin(time * speed + offset) + 1) / 2;
        const col = targetColorA.clone().lerp(targetColorB, lerpFactor);

        // Extra golden beam sparkle for awake particles
        if (isAwake && i % 5 === 0) {
          col.addScalar(0.2);
        }

        rColor[i * 3] = Math.min(col.r, 1.0);
        rColor[i * 3 + 1] = Math.min(col.g, 1.0);
        rColor[i * 3 + 2] = Math.min(col.b, 1.0);
      }

      posAttr.needsUpdate = true;
      colorAttr.needsUpdate = true;

      // Smooth particle rotation
      particleCloud.rotation.y = time * 0.12 * speed;
      particleCloud.rotation.x = Math.sin(time * 0.08 * speed) * 0.15;

      // Mouse Parallax Follow
      mouseRef.current.x += (mouseRef.current.targetX - mouseRef.current.x) * 0.08;
      mouseRef.current.y += (mouseRef.current.targetY - mouseRef.current.y) * 0.08;
      scene.rotation.y = mouseRef.current.x;
      scene.rotation.x = -mouseRef.current.y;

      // Core pulse
      const corePulse = 1.0 + Math.sin(time * 3.2 * speed) * 0.06 * currentScale;
      coreMesh.scale.set(corePulse, corePulse, corePulse);

      renderer.render(scene, camera);
    };

    animate();

    const handleResize = () => {
      if (!container || !renderer || !camera) return;
      width = container.clientWidth;
      height = container.clientHeight;
      camera.aspect = width / height;
      camera.updateProjectionMatrix();
      renderer.setSize(width, height);
    };

    const resizeObserver = new ResizeObserver(handleResize);
    resizeObserver.observe(container);

    return () => {
      cancelAnimationFrame(animationFrameId);
      container.removeEventListener("mousemove", handleMouseMove);
      container.removeEventListener("mouseleave", handleMouseLeave);
      resizeObserver.disconnect();
      renderer.dispose();
      particleGeo.dispose();
      particleMat.dispose();
      coreGeo.dispose();
      coreMat.dispose();
      particleTexture.dispose();
    };
  }, []);

  const handleStateClick = (state: OrbState) => {
    setCurrentState(state);
    stateRef.current = state;
    if (onStateChange) onStateChange(state);
  };

  const currentConfig = STATE_CONFIG[currentState];
  const StateIcon = currentConfig.icon;

  const sizeClasses = {
    sm: "w-[240px] h-[240px]",
    md: "w-[320px] h-[320px]",
    lg: "w-[360px] h-[360px] sm:w-[440px] sm:h-[440px]",
  }[size];

  return (
    <div className={`relative flex flex-col items-center select-none ${className}`}>
      {/* 3D Canvas Container */}
      <div
        ref={containerRef}
        className={`relative ${sizeClasses} flex items-center justify-center cursor-pointer`}
        onClick={() => {
          // Cycle states on click for interactive testing
          const states: OrbState[] = ["idle", "listening", "thinking", "speaking"];
          const next = states[(states.indexOf(currentState) + 1) % states.length];
          handleStateClick(next);
        }}
      >
        <canvas ref={canvasRef} className="w-full h-full block" />

        {/* Ambient Radial Bloom behind Orb */}
        <div
          className="absolute inset-0 rounded-full blur-[70px] pointer-events-none transition-all duration-700 -z-10"
          style={{ background: currentConfig.glowColor }}
        />
      </div>

      {/* State Badge & Feedback */}
      <div className="mt-4 flex flex-col items-center gap-1.5 text-center">
        <div
          className="inline-flex items-center gap-2 px-3.5 py-1.5 rounded-full text-xs font-semibold backdrop-blur-md border transition-all duration-300"
          style={{
            borderColor: currentConfig.primaryColor + "55",
            background: currentConfig.primaryColor + "15",
            color: "#ffffff",
          }}
        >
          <StateIcon className="w-3.5 h-3.5 animate-pulse" />
          <span>{currentConfig.label}</span>
        </div>
        <p className="text-xs text-zinc-400 font-mono tracking-wide">
          {currentConfig.subtext}
        </p>
      </div>

      {/* Interactive State Selector Pills */}
      {interactive && (
        <div className="mt-5 flex items-center gap-2 bg-white/5 border border-white/10 rounded-full p-1 backdrop-blur-lg">
          {(["idle", "listening", "thinking", "speaking"] as OrbState[]).map(
            (st) => {
              const active = currentState === st;
              return (
                <button
                  key={st}
                  onClick={(e) => {
                    e.stopPropagation();
                    handleStateClick(st);
                  }}
                  className={`px-3 py-1 rounded-full text-xs font-medium capitalize transition-all duration-200 ${
                    active
                      ? "bg-white/20 text-white shadow-sm"
                      : "text-zinc-400 hover:text-white"
                  }`}
                >
                  {st}
                </button>
              );
            }
          )}
        </div>
      )}
    </div>
  );
}
