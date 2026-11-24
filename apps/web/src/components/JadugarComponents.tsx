"use client";

import React from "react";
import { Wand2, Sparkles, ArrowRight, Crown, BookOpen, Wand } from "lucide-react";
import { motion } from "framer-motion";

export interface JadugarButtonProps {
  label: string;
  icon?: React.ReactNode;
  onClick?: () => void;
  isLoading?: boolean;
  isPrimary?: boolean;
  isDisabled?: boolean;
  className?: string;
}

export function JadugarButton({
  label,
  icon,
  onClick,
  isLoading = false,
  isPrimary = true,
  isDisabled = false,
  className = "",
}: JadugarButtonProps) {
  const handleClick = (e: React.MouseEvent) => {
    if (isDisabled || isLoading || !onClick) return;
    onClick();
  };

  return (
    <button
      onClick={handleClick}
      disabled={isDisabled || isLoading || !onClick}
      className={`
        relative inline-flex items-center justify-center gap-2
        px-6 py-4 rounded-full text-sm font-bold
        transition-all duration-200 active:scale-95
        focus:outline-none focus:ring-3 focus:ring-lavender/50 focus:ring-offset-2
        ${isPrimary
          ? "text-soft-white bg-gradient-to-r from-magical-purple to-midnight-purple shadow-glow-gold hover:shadow-glow-gold/60"
          : "text-magical-purple border-2 border-magical-purple bg-transparent hover:bg-magical-purple/10"}
        ${isDisabled ? "opacity-40 cursor-not-allowed" : ""}
        ${className ?? ""}
      `}
    >
      {isLoading ? (
        <svg className="w-4 h-4 animate-spin text-gold" fill="none" viewBox="0 0 24 24">
          <circle className="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" strokeWidth="4"></circle>
          <path className="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l-0.172 0.062l0.062-0.172A7.962 7.962 0 010 4c0-2.21 0.946-4.158 2.438-5.579l0.071-0.082l0.082-0.071c1.5-1.433 3.527-2.236 5.583-2.434l0.014-0.002l0.002-0.014V2c2.228 0 4.279 0.877 5.579 2.438l0.082 0.071l-0.071 0.082A7.962 7.962 0 0112 18a7.962 7.962 0 015.579-2.438l0.071-0.082l-0.082-0.071c1.433-1.5 2.236-3.527 2.434-5.583l0.002-0.014l0.014-0.002c0.421-1.412 0.64-2.9 0.579-4.391" />
        </svg>
      ) : (
        <>
          {icon && <span className="mr-1">{icon}</span>}
          <span>{label}</span>
        </>
      )}
    </button>
  );
}

export function JadugarCard({
  children,
  className = "",
  padding = "p-6 sm:p-8",
  borderColor = "border-magical-purple/20",
  elevated = false,
}: {
  children: React.ReactNode;
  className?: string;
  padding?: string;
  borderColor?: string;
  elevated?: boolean;
}) {
  return (
    <div
      className={`
        relative rounded-2xl bg-cream-paper text-text-plum
        transition-all duration-300 cubic-bezier(0.16, 1, 0.3, 1)
        ${borderColor}
        ${elevated ? "shadow-card hover:shadow-float hover:-translate-y-2" : ""}
        ${className}
      `}
      style={{ padding }}
    >
      {children}
    </div>
  );
}

export function WandGlow({ active = false, glowColor = "glow-purple" }: { active?: boolean; glowColor?: string }) {
  return (
    <div
      className={`absolute top-1/2 left-1/2 -translate-x-1/2 -translate-y-1/2 w-60 h-60 rounded-full ${active ? "animate-wand-glow" : "opacity-0"} ${glowColor}`}
      style={{ pointerEvents: "none" }}
    />
  );
}

export function SparkleParticle({
  position,
  color = "text-gold",
  size = "w-2 h-2",
  duration = 2,
}: {
  position: { x: number; y: number };
  color?: string;
  size?: string;
  duration?: number;
}) {
  const style = React.useMemo(
    () => ({
      left: position.x,
      top: position.y,
      width: size === "w-2 h-2" ? 8 : 12,
      height: size === "w-2 h-2" ? 8 : 12,
      animationDuration: `${duration}s`,
    }),
    [position, size, duration]
  );

  return (
    <div
      className={`absolute rounded-full bg-gold animate-sparkle pointer-events-none ${color}`}
      style={style}
    />
  );
}

export function MagicalStarsBackground({ starCount = 12 }: { starCount?: number }) {
  return (
    <div className="absolute inset-0 overflow-hidden pointer-events-none">
      {Array.from({ length: starCount }).map((_, i) => {
        const angle = (i * 0.618034) % (Math.PI * 2);
        const distance = 40 + i * 15;
        const x = -distance + (i % 2 === 0 ? distance * 0.5 : distance * 1.5);
        const y = -distance + ((i * 0.381966) % distance);
        return (
          <motion.div
            key={i}
            initial={{ rotate: 0 }}
            animate={{ rotate: 360 }}
            transition={{ duration: 20, repeat: Infinity, ease: "linear" }}
            style={{ left: x, top: y }}
            className="absolute text-gold"
          >
            <Wand2 className="w-4 h-4 text-gold animate-sparkle" />
          </motion.div>
        );
      })}
    </div>
  );
}

export function JadugarMascot({
  expression = "happy",
  size = 120,
  animating = false,
  onTap,
}: {
  expression?: "happy" | "thinking" | "working" | "excited" | "sleeping" | "confused" | "magicalSuccess";
  size?: number;
  animating?: boolean;
  onTap?: () => void;
}) {
  const expressionIcons: Record<string, React.ReactNode> = {
    happy: <Sparkles className="w-5 h-5 text-gold" />,
    thinking: <Wand2 className="w-5 h-5 text-lavender" />,
    working: <Wand2 className="w-5 h-5 text-magical-purple" />,
    excited: <Wand className="w-5 h-5 text-gold" />,
    sleeping: <BookOpen className="w-5 h-5 text-midnight-purple" />,
    confused: <Wand2 className="w-5 h-5 text-pink" />,
    magicalSuccess: <Crown className="w-5 h-5 text-gold" />,
  };

  const expressionColors: Record<string, string> = {
    happy: "text-gold",
    thinking: "text-lavender",
    working: "text-magical-purple",
    excited: "text-gold",
    sleeping: "text-midnight-purple",
    confused: "text-pink",
    magicalSuccess: "text-gold",
  };

  return (
    <motion.div
      onTap={onTap}
      whileTap={{ scale: 0.95 }}
      whileHover={{ scale: 1.05 }}
      animate={animating ? { y: [0, -10, 0] } : {}}
      transition={{ duration: 3, repeat: Infinity, ease: "easeInOut" }}
      className={`relative w-${Math.round(size / 4)} h-${Math.round(size / 4)} flex items-center justify-center`}
    >
      {/* Wizard Hat */}
      <div
        className="absolute top-1/6 left-1/6 w-2/3 h-[40%] rounded-t-xl rounded-bl-md rounded-br-md border-2 border-gold bg-midnight-purple"
      >
        <div className="absolute top-1/5 left-1/5 w-1/3 h-1/2 flex items-center justify-center">
          <Wand2 className="w-4 h-4 text-gold" />
        </div>
      </div>
      {/* Face */}
      <div
        className="absolute top-2/5 w-[52%] h-[52%] bg-[#F5E6D3] rounded-full border-2 border-midnight-purple/30 flex items-center justify-center shadow-lg"
      >
        <div className="flex items-center gap-2">
          <div className="w-[12%] h-[12%] bg-white rounded-full border border-black/40 flex items-center justify-center">
            <div className="w-[50%] h-[50%] bg-black rounded-full" />
          </div>
          <div className="w-[6%] h-[6%] bg-black rounded-full ml-2" />
        </div>
        <div className="absolute bottom-[12%] w-[20%] h-[12%] border-t-2 border-purple-700 rounded-full" />
      </div>
      {/* Robe Collar */}
      <div
        className="absolute top-3/5 w-[85%] h-[25%] bg-magical-purple rounded-[15%] flex items-center justify-center"
      >
        <Wand2 className="w-4 h-4 text-gold opacity-80" />
      </div>
      {/* Expression Badge */}
      <div
        className={`absolute top-1/20 right-1/20 w-[14%] h-[14%] rounded-full ${expressionColors[expression]} shadow-lg flex items-center justify-center`}
      >
        {expressionIcons[expression]}
      </div>
      {/* Sparkles */}
      {animating && (
        <>
          <motion.div
            animate={{ x: [0, -20, 0], y: [0, -20, 0], opacity: [0.4, 1, 0.4] }}
            transition={{ duration: 2, repeat: Infinity }}
            className="absolute -left-[35%] -top-[30%] w-3 h-3 bg-gold rounded-full"
          />
          <motion.div
            animate={{ x: [0, 20, 0], y: [0, -15, 0], opacity: [0.4, 1, 0.4] }}
            transition={{ duration: 1.5, repeat: Infinity, delay: 0.5 }}
            className="absolute right-[25%] -top-[20%] w-2 h-2 bg-lavender rounded-full"
          />
        </>
      )}
    </motion.div>
  );
}

export function MagicalVoiceOrb({
  state = "idle",
  size = 200,
  onTap,
  audioLevel = 0.3,
}: {
  state?: "idle" | "listening" | "wakeDetected" | "transcribing" | "thinking" | "confirmation" | "executing" | "speaking" | "success" | "error" | "cancelled" | "offline";
  size?: number;
  onTap?: () => void;
  audioLevel?: number;
}) {
  const stateColors: Record<string, string> = {
    idle: "text-midnight-purple",
    listening: "text-magical-purple",
    wakeDetected: "text-gold",
    transcribing: "text-lavender",
    thinking: "text-lavender",
    confirmation: "text-lavender",
    executing: "text-lavender",
    speaking: "text-pink",
    success: "text-gold",
    error: "text-red-500",
    cancelled: "text-midnight-purple",
    offline: "text-gray-400",
  };

  const stateIcons: Record<string, React.ReactNode> = {
    idle: <div className="w-2 h-2 bg-current rounded-full" />,
    listening: <Wand2 className="w-4 h-4" />,
    wakeDetected: <Wand2 className="w-4 h-4" />,
    transcribing: <Wand2 className="w-4 h-4" />,
    thinking: <Wand2 className="w-4 h-4" />,
    confirmation: <Wand2 className="w-4 h-4" />,
    executing: <Wand2 className="w-4 h-4" />,
    speaking: <Wand2 className="w-4 h-4" />,
    success: <Crown className="w-4 h-4" />,
    error: <div className="w-4 h-4 bg-current rounded-full" />,
    cancelled: <div className="w-4 h-4 bg-current rounded-full" />,
    offline: <div className="w-4 h-4 bg-current rounded-full" />,
  };

  return (
    <motion.div
      onTap={onTap}
      whileHover={{ scale: 1.05 }}
      animate={{
        scale: state === "listening" || state === "speaking" ? [0.95, 1.05, 0.95] : 1,
        rotate: state === "speaking" || state === "thinking" ? 360 : 0,
      }}
      transition={{
        duration: 3,
        repeat: Infinity,
        ease: "easeInOut",
      }}
      className={`relative w-${Math.round(size / 4)} h-${Math.round(size / 4)} flex items-center justify-center cursor-pointer`}
    >
      {/* Outer glow */}
      <div
        className={`absolute inset-0 rounded-full ${stateColors[state]} opacity-20 animate-pulse ${state === "listening" || state === "speaking" ? "shadow-glow-gold" : ""}`}
      />
      {/* Inner orb */}
      <div
        className={`absolute inset-[15%] rounded-full bg-cream-paper shadow-inner flex items-center justify-center`}
      >
        {stateIcons[state]}
      </div>
    </motion.div>
  );
}

export function JadugarStatusBadge({
  label,
  color,
  icon: Icon,
}: {
  label: string;
  color: string;
  icon: React.ReactNode;
}) {
  return (
    <div className={`inline-flex items-center gap-2 px-3 py-1.5 rounded-full ${color} bg-${color.replace("text-", "")}/10 border border-${color.replace("text-", "")}/50 shadow-sm shadow-${color.replace("text-", "")}/10`}>
      {Icon}
      <span className="text-[11px] font-bold text-current tracking-wider uppercase">{label}</span>
    </div>
  );
}