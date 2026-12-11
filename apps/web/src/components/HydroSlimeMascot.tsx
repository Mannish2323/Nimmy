"use client";

import React, { useId } from "react";
import { motion } from "framer-motion";
import type { OrbState } from "@/lib/orbState";
import {
  SLIME_THEMES,
  type WebSlimeEyeId,
  type WebSlimeHatId,
  type WebSlimeMood,
  type WebSlimeThemeId,
} from "@/lib/hydroStudioConfig";

export type SlimeExpression = OrbState | WebSlimeMood;

interface HydroSlimeMascotProps {
  state?: SlimeExpression;
  size?: number;
  showHat?: boolean;
  hatMode?: WebSlimeHatId;
  slimeTheme?: WebSlimeThemeId;
  eyeStyle?: WebSlimeEyeId;
  animationSpeed?: number;
  peeking?: boolean;
  showRipples?: boolean;
  inBinZone?: boolean;
  pointer?: { x: number; y: number };
  className?: string;
}

const STATE_LABEL_MAP: Record<SlimeExpression, string | null> = {
  idle: null,
  listening: "Oh!",
  thinking: "Hmm...",
  speaking: "Yay!",
  sleeping: "Zzz",
  happy: "Hello!",
  excited: "Yay!",
  surprised: "Whoa!",
  sad: "Aww...",
  love: "Love ♥",
  angry: "Hmph!",
  winking: "Hehe ;)",
};

/**
 * Glossy translucent water-droplet mascot ("Nimmy Jadugar")
 * matching the HydroAssistantBubble expressive slime + optional starry wizard hat.
 */
/** Legacy vector mascot. The primary companion now uses the uploaded GLB. */
export default function HydroSlimeMascot({
  state = "idle",
  size = 180,
  showHat = false,
  hatMode,
  slimeTheme = "magic_blue",
  eyeStyle = "starry",
  animationSpeed = 1.0,
  peeking = false,
  showRipples = false,
  inBinZone = false,
  pointer = { x: 0, y: 0 },
  className = "",
}: HydroSlimeMascotProps) {
  const uid = useId().replace(/:/g, "");

  const isSpeaking = state === "speaking" || state === "excited";
  const isListening = state === "listening" || state === "surprised";
  const isThinking = state === "thinking";
  const isSleeping = state === "sleeping";
  const isSad = state === "sad";
  const isLove = state === "love";
  const isAngry = state === "angry";
  const isWinking = state === "winking";
  const showHappyEyes = isSpeaking || eyeStyle === "happy" || state === "happy";

  const px = Math.max(-1, Math.min(1, pointer.x)) * 3.5;
  const py = Math.max(-1, Math.min(1, pointer.y)) * 2.5;

  const palette = SLIME_THEMES[slimeTheme] ?? SLIME_THEMES.magic_blue;
  const primaryStop = inBinZone ? "#fb7185" : palette.primary;
  const deepStop = inBinZone ? "#e11d48" : palette.deep;
  const edgeStop = inBinZone ? "#fecdd3" : palette.edge;

  const showCrown = hatMode === "crown";
  const showSunHat = hatMode === "sun_hat";
  const showPartyHat = hatMode === "party_hat";
  const effectiveWizardHat =
    hatMode === "wizard_hat"
      ? true
      : hatMode === "none" || showCrown || showSunHat || showPartyHat
      ? false
      : showHat;

  const viewBox = peeking ? "0 0 220 140" : "0 0 220 210";
  const aspectHeight = peeking ? Math.round(size * (140 / 220)) : size;
  const speedDivisor = Math.max(0.5, animationSpeed);

  return (
    <motion.div
      style={{ width: size, height: aspectHeight }}
      animate={
        isSpeaking
          ? { y: [0, -5, 0], scaleX: [1, 1.03, 0.98, 1], scaleY: [1, 0.96, 1.04, 1] }
          : isListening
          ? { scale: [1, 1.04, 1], y: [0, -2, 0] }
          : isThinking
          ? { rotate: [-2, 2, -2], y: [0, -2, 0] }
          : { y: [0, -3, 0], scaleY: [1, 1.02, 1] }
      }
      transition={{
        duration: (isSpeaking ? 0.95 : isListening ? 1.4 : 2.6) / speedDivisor,
        repeat: Infinity,
        ease: "easeInOut",
      }}
      className={`relative select-none pointer-events-none ${className}`}
    >
      <svg
        viewBox={viewBox}
        className="w-full h-full overflow-visible drop-shadow-[0_10px_24px_rgba(14,165,233,0.42)]"
        aria-hidden="true"
      >
        <defs>
          <radialGradient id={`body-${uid}`} cx="38%" cy="32%" r="68%">
            <stop offset="0%" stopColor="#e0f7ff" stopOpacity="0.96" />
            <stop offset="28%" stopColor={primaryStop} stopOpacity="0.88" />
            <stop offset="72%" stopColor={deepStop} stopOpacity="0.92" />
            <stop offset="100%" stopColor="#075985" stopOpacity="0.96" />
          </radialGradient>

          <linearGradient id={`rim-${uid}`} x1="0%" y1="0%" x2="100%" y2="100%">
            <stop offset="0%" stopColor="#ffffff" stopOpacity="0.95" />
            <stop offset="50%" stopColor={edgeStop} stopOpacity="0.85" />
            <stop offset="100%" stopColor="#38bdf8" stopOpacity="0.9" />
          </linearGradient>

          <radialGradient id={`eye-${uid}`} cx="50%" cy="60%" r="55%">
            <stop offset="0%" stopColor="#1d4ed8" />
            <stop offset="65%" stopColor="#0f172a" />
            <stop offset="100%" stopColor="#020617" />
          </radialGradient>

          <linearGradient id={`hat-${uid}`} x1="0%" y1="0%" x2="100%" y2="100%">
            <stop offset="0%" stopColor="#4338ca" />
            <stop offset="55%" stopColor="#1e1b4b" />
            <stop offset="100%" stopColor="#0f172a" />
          </linearGradient>

          <radialGradient id={`glow-${uid}`} cx="50%" cy="55%" r="50%">
            <stop offset="0%" stopColor={primaryStop} stopOpacity="0.45" />
            <stop offset="100%" stopColor={primaryStop} stopOpacity="0" />
          </radialGradient>
        </defs>

        {/* Ambient Halo */}
        <ellipse
          cx="110"
          cy={peeking ? 95 : 118}
          rx="88"
          ry={peeking ? 48 : 74}
          fill={`url(#glow-${uid})`}
        />

        {/* Water Ripples underneath Hero Mascot */}
        {showRipples && !peeking && (
          <g opacity="0.85">
            <ellipse
              cx="110"
              cy="176"
              rx="86"
              ry="16"
              fill="none"
              stroke="#7dd3fc"
              strokeWidth="1.6"
              strokeOpacity="0.45"
            />
            <ellipse
              cx="110"
              cy="176"
              rx="66"
              ry="11"
              fill="none"
              stroke="#e0f2fe"
              strokeWidth="1.4"
              strokeOpacity="0.55"
            />
          </g>
        )}

        {/* Side Splash Droplets */}
        <g opacity="0.9">
          <path
            d="M36 96 C26 90 22 80 28 76 C33 73 39 84 36 96 Z"
            fill={`url(#body-${uid})`}
            stroke="#e0f2fe"
            strokeWidth="1.1"
          />
          <circle cx="24" cy="112" r="4" fill="#bae6fd" opacity="0.75" />
          <path
            d="M184 98 C194 91 198 81 192 77 C187 74 181 85 184 98 Z"
            fill={`url(#body-${uid})`}
            stroke="#e0f2fe"
            strokeWidth="1.1"
          />
          <circle cx="196" cy="116" r="3.5" fill="#7dd3fc" opacity="0.8" />
        </g>

        {/* Top Water-Droplet Splash Antennae (visible cleanly when hat is off or peeking beside hat) */}
        <g>
          <path
            d="M104 49 C96 27 104 12 114 14 C122 16 117 34 111 49 Z"
            fill={`url(#body-${uid})`}
            stroke={`url(#rim-${uid})`}
            strokeWidth="1.4"
          />
          <path
            d="M114 51 C124 31 142 26 146 34 C149 41 131 48 119 54 Z"
            fill={`url(#body-${uid})`}
            stroke={`url(#rim-${uid})`}
            strokeWidth="1.3"
          />
          <circle cx="107" cy="21" r="2.6" fill="#ffffff" opacity="0.85" />
          <circle cx="138" cy="34" r="2" fill="#ffffff" opacity="0.8" />
        </g>

        {/* Main Glossy Water Droplet Dome Body */}
        <path
          d={
            peeking
              ? "M44 134 C42 82 70 46 110 46 C150 46 178 82 176 134 Z"
              : "M42 132 C40 80 70 46 110 46 C150 46 180 80 178 132 C176 164 148 176 110 176 C72 176 44 164 42 132 Z"
          }
          fill={`url(#body-${uid})`}
          stroke={`url(#rim-${uid})`}
          strokeWidth="2.4"
        />

        {/* Wet Specular Glass Highlights on Dome */}
        <path
          d="M60 96 C64 72 80 58 100 56"
          fill="none"
          stroke="#ffffff"
          strokeWidth="5.5"
          strokeLinecap="round"
          opacity="0.82"
        />
        <circle cx="56" cy="109" r="3.2" fill="#ffffff" opacity="0.8" />
        <path
          d="M150 148 C162 140 168 128 169 114"
          fill="none"
          stroke="#bae6fd"
          strokeWidth="3"
          strokeLinecap="round"
          opacity="0.55"
        />

        {/* Optional Royal Jadugar Crown */}
        {showCrown && (
          <g transform="translate(82, 16)">
            <path
              d="M4 32 L0 10 L18 22 L28 2 L38 22 L56 10 L52 32 Z"
              fill="#fbbf24"
              stroke="#fef08a"
              strokeWidth="1.6"
              strokeLinejoin="round"
            />
            <circle cx="28" cy="21" r="4" fill={primaryStop} stroke="#ffffff" strokeWidth="1" />
          </g>
        )}

        {/* Optional Summer Sun Hat */}
        {showSunHat && (
          <g transform="translate(0, -4) rotate(-5 110 56)">
            <ellipse
              cx="110"
              cy="60"
              rx="52"
              ry="13"
              fill="#f59e0b"
              stroke="#fef3c7"
              strokeWidth="1.8"
            />
            <path
              d="M78 57 C82 34 138 34 142 57 Z"
              fill="#fbbf24"
              stroke="#d97706"
              strokeWidth="1.6"
            />
            <path
              d="M79 54 Q110 61 141 54"
              fill="none"
              stroke="#0ea5e9"
              strokeWidth="4"
              strokeLinecap="round"
            />
          </g>
        )}

        {/* Optional Festive Party Hat */}
        {showPartyHat && (
          <g transform="translate(6, -6) rotate(10 110 54)">
            <polygon
              points="88,58 112,8 136,58"
              fill="#ec4899"
              stroke="#fbcfe8"
              strokeWidth="1.8"
              strokeLinejoin="round"
            />
            <line x1="96" y1="42" x2="128" y2="42" stroke="#fde047" strokeWidth="3.5" />
            <line x1="103" y1="26" x2="121" y2="26" stroke="#38bdf8" strokeWidth="3" />
            <circle cx="112" cy="8" r="6" fill="#fde047" stroke="#ffffff" strokeWidth="1.2" />
          </g>
        )}

        {/* Optional Starry Jadugar Wizard Hat (active/toggled mode from Image 2) */}
        {effectiveWizardHat && (
          <g transform="translate(8, -8) rotate(8 115 56)">
            {/* Hat Brim */}
            <ellipse
              cx="116"
              cy="64"
              rx="48"
              ry="13"
              fill={`url(#hat-${uid})`}
              stroke="#fbbf24"
              strokeWidth="2"
            />
            {/* Hat Cone */}
            <path
              d="M84 61 C92 34 112 10 146 6 C140 24 138 36 150 61 Z"
              fill={`url(#hat-${uid})`}
              stroke="#6366f1"
              strokeWidth="1.5"
            />
            {/* Gold Hat Ribbon */}
            <path
              d="M86 57 Q117 65 148 57"
              fill="none"
              stroke="#fbbf24"
              strokeWidth="4.5"
              strokeLinecap="round"
            />
            {/* Stars on Hat & Dangling Tip Star */}
            <circle cx="112" cy="36" r="2.8" fill="#fde047" />
            <circle cx="128" cy="24" r="2.2" fill="#fde047" />
            <circle cx="102" cy="48" r="1.8" fill="#fef08a" />
            <path
              d="M152 10 L155 17 L162 18 L156 23 L158 30 L152 26 L146 30 L148 23 L142 18 L149 17 Z"
              fill="#fde047"
              stroke="#f59e0b"
              strokeWidth="0.9"
            />
          </g>
        )}

        {/* Expressive Eyes + Rosy Cheek Blushes */}
        <g transform={`translate(${px}, ${py})`}>
          {/* Blush Marks */}
          <g stroke="#fb7185" strokeWidth="2.1" strokeLinecap="round" opacity="0.65">
            <line x1="64" y1="126" x2="68" y2="120" />
            <line x1="70" y1="126" x2="74" y2="120" />
            <line x1="146" y1="126" x2="150" y2="120" />
            <line x1="152" y1="126" x2="156" y2="120" />
          </g>

          {isSleeping ? (
            <>
              <path
                d="M72 108 Q84 117 96 108"
                fill="none"
                stroke="#0f172a"
                strokeWidth="3.8"
                strokeLinecap="round"
              />
              <path
                d="M124 108 Q136 117 148 108"
                fill="none"
                stroke="#0f172a"
                strokeWidth="3.8"
                strokeLinecap="round"
              />
            </>
          ) : isWinking ? (
            <>
              {/* Left Starry Eye + Right Playful Wink */}
              <ellipse
                cx={84}
                cy={107}
                rx="14.5"
                ry="16.5"
                fill={`url(#eye-${uid})`}
                stroke="#020617"
                strokeWidth="1.5"
              />
              <circle cx={79} cy={99} r="4.8" fill="#ffffff" />
              <circle cx={90} cy={112} r="2.2" fill="#ffffff" opacity="0.9" />
              <path
                d="M148 99 L126 108 L148 117"
                fill="none"
                stroke="#0f172a"
                strokeWidth="4.4"
                strokeLinecap="round"
                strokeLinejoin="round"
              />
            </>
          ) : showHappyEyes ? (
            <>
              {/* Happy > < Eyes (Image 1 & 2 Yay!) */}
              <path
                d="M72 99 L92 108 L72 117"
                fill="none"
                stroke="#0f172a"
                strokeWidth="4.4"
                strokeLinecap="round"
                strokeLinejoin="round"
              />
              <path
                d="M148 99 L128 108 L148 117"
                fill="none"
                stroke="#0f172a"
                strokeWidth="4.4"
                strokeLinecap="round"
                strokeLinejoin="round"
              />
            </>
          ) : (
            <>
              {/* Big Glossy Starry Anime Eyes */}
              {[84, 136].map((ex) => (
                <g key={ex}>
                  <ellipse
                    cx={ex}
                    cy={isThinking ? 105 : 107}
                    rx="14.5"
                    ry={isListening ? 17.5 : 16.5}
                    fill={`url(#eye-${uid})`}
                    stroke="#020617"
                    strokeWidth="1.5"
                  />
                  {/* Bottom Iris Crescent Glow */}
                  {eyeStyle === "starry" && (
                    <path
                      d={`M ${ex - 9} ${isThinking ? 113 : 115} Q ${ex} ${isThinking ? 120 : 122} ${ex + 9} ${isThinking ? 113 : 115}`}
                      fill="none"
                      stroke={primaryStop}
                      strokeWidth="2.8"
                      strokeLinecap="round"
                      opacity="0.85"
                    />
                  )}
                  {/* Big White Specular Glints + Star Glint */}
                  <circle cx={ex - 5} cy={99} r="4.8" fill="#ffffff" />
                  <circle cx={ex + 6} cy={112} r="2.2" fill="#ffffff" opacity="0.9" />
                  {eyeStyle === "starry" && (
                    <path
                      d={`M ${ex} 102 L ${ex + 1.6} 105.5 L ${ex + 5} 107 L ${ex + 1.6} 108.5 L ${ex} 112 L ${ex - 1.6} 108.5 L ${ex - 5} 107 L ${ex - 1.6} 105.5 Z`}
                      fill="#bae6fd"
                      opacity="0.8"
                    />
                  )}
                </g>
              ))}
            </>
          )}

          {/* Optional Angry or Sad Brow Accents */}
          {isAngry && (
            <g stroke="#0f172a" strokeWidth="3.6" strokeLinecap="round">
              <line x1="70" y1="84" x2="96" y2="93" />
              <line x1="150" y1="84" x2="124" y2="93" />
            </g>
          )}
          {isSad && (
            <g stroke="#0f172a" strokeWidth="3.0" strokeLinecap="round">
              <line x1="70" y1="90" x2="94" y2="83" />
              <line x1="150" y1="90" x2="126" y2="83" />
            </g>
          )}

          {/* Expressive Mouth */}
          {isSleeping ? (
            <path
              d="M104 123 Q107 127 110 123 Q113 127 116 123"
              fill="none"
              stroke="#0f172a"
              strokeWidth="2.4"
              strokeLinecap="round"
            />
          ) : isListening ? (
            <ellipse
              cx="110"
              cy="126"
              rx="6.5"
              ry="8"
              fill="#9f1239"
              stroke="#0f172a"
              strokeWidth="2"
            />
          ) : isSad || isAngry ? (
            <path
              d="M101 129 Q110 119 119 129"
              fill="none"
              stroke="#0f172a"
              strokeWidth="2.8"
              strokeLinecap="round"
            />
          ) : isThinking ? (
            <path
              d="M104 126 Q110 121 116 126"
              fill="none"
              stroke="#0f172a"
              strokeWidth="2.6"
              strokeLinecap="round"
            />
          ) : (
            <g>
              <path
                d="M99 120 Q110 137 121 120 Z"
                fill="#881337"
                stroke="#0f172a"
                strokeWidth="1.8"
                strokeLinejoin="round"
              />
              <path
                d="M103 126 Q110 133 117 126 Q110 124 103 126 Z"
                fill="#fb7185"
              />
            </g>
          )}
        </g>

        {/* Bubbly Water-Droplet Paws (Grip top rim when peeking, rest softly when hero) */}
        {peeking ? (
          <g>
            {[64, 156].map((hx) => (
              <g key={hx}>
                <ellipse
                  cx={hx}
                  cy="132"
                  rx="13"
                  ry="9.5"
                  fill={`url(#body-${uid})`}
                  stroke="#e0f2fe"
                  strokeWidth="1.8"
                />
                <circle cx={hx - 4} cy="128" r="2.2" fill="#ffffff" opacity="0.8" />
              </g>
            ))}
          </g>
        ) : (
          <g>
            {[62, 158].map((hx) => (
              <g key={hx}>
                <ellipse
                  cx={hx}
                  cy="158"
                  rx="17"
                  ry="12.5"
                  fill={`url(#body-${uid})`}
                  stroke="#e0f2fe"
                  strokeWidth="1.8"
                />
                <circle cx={hx - 5} cy="153" r="3" fill="#ffffff" opacity="0.75" />
              </g>
            ))}
          </g>
        )}

        {/* Expressive State Accents (! sparks, ? spark, or Zzz) */}
        {(isSpeaking || isListening) && (
          <g fill="#fde047" stroke="#f59e0b" strokeWidth="0.8">
            <rect x="26" y="54" width="14" height="5" rx="2.5" transform="rotate(28 26 54)" />
            <rect x="18" y="68" width="13" height="5" rx="2.5" transform="rotate(6 18 68)" />
            <rect x="176" y="56" width="14" height="5" rx="2.5" transform="rotate(-26 176 56)" />
          </g>
        )}

        {isThinking && (
          <text
            x="168"
            y="52"
            fill="#fde047"
            fontSize="28"
            fontWeight="800"
            style={{ filter: "drop-shadow(0 2px 6px rgba(251,191,36,0.55))" }}
          >
            ?
          </text>
        )}

        {isSleeping && (
          <text x="158" y="48" fill="#bae6fd" fontSize="18" fontWeight="700">
            Zzz
          </text>
        )}

        {isLove && (
          <g fill="#f43f5e">
            <path d="M40 62 C36 55 26 57 28 65 C30 71 40 77 40 77 C40 77 50 71 52 65 C54 57 44 55 40 62 Z" />
            <path d="M180 56 C177 51 170 53 172 58 C173 63 180 67 180 67 C180 67 187 63 188 58 C190 53 183 51 180 56 Z" />
          </g>
        )}

        {isAngry && (
          <path
            d="M168 48 L173 56 L181 51 M172 62 L177 57 L185 62"
            fill="none"
            stroke="#fb7185"
            strokeWidth="2.8"
            strokeLinecap="round"
            strokeLinejoin="round"
          />
        )}

        {isSad && (
          <path
            d="M72 122 C69 128 75 133 77 128 C78 125 75 122 72 122 Z"
            fill="#bae6fd"
            opacity="0.9"
          />
        )}

        {/* Cute Floating State Tag Pill (Hero non-peeking mode only) */}
        {showRipples && !peeking && STATE_LABEL_MAP[state] && (
          <g transform="translate(76, 184)">
            <rect
              width="68"
              height="22"
              rx="11"
              fill="rgba(255,255,255,0.9)"
              stroke="#7dd3fc"
              strokeWidth="1.2"
            />
            <text
              x="34"
              y="14.5"
              textAnchor="middle"
              fill="#0f172a"
              fontSize="11"
              fontWeight="700"
            >
              {STATE_LABEL_MAP[state]}
            </text>
          </g>
        )}
      </svg>
    </motion.div>
  );
}
