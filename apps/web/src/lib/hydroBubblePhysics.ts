/**
 * Pure physics, geometry, and particle helpers for the floating Hydro AI Bubble
 * and drag-to-bin shatter/dissolve behavior.
 */

export interface BubblePosition {
  x: number;
  y: number;
}

export interface ViewportBounds {
  width: number;
  height: number;
  margin?: number;
  bottomSafeInset?: number;
}

export interface BinProximityResult {
  distance: number;
  proximity: number;
  inCaptureZone: boolean;
  binScale: number;
}

export interface ShatterParticle {
  x: number;
  y: number;
  vx: number;
  vy: number;
  radius: number;
  alpha: number;
  decay: number;
  color: string;
  kind: "droplet" | "beam";
}

function createSeededRandom(seed: number): () => number {
  let state = seed >>> 0;
  return () => {
    state = (1664525 * state + 1013904223) >>> 0;
    return state / 0xffffffff;
  };
}

/**
 * Clamp bubble coordinates strictly within safe viewport bounds.
 */
export function clampBubblePosition(
  pos: BubblePosition,
  bubbleSize: number,
  bounds: ViewportBounds
): BubblePosition {
  const margin = bounds.margin ?? 16;
  const bottomInset = bounds.bottomSafeInset ?? margin;
  const maxX = Math.max(margin, bounds.width - bubbleSize - margin);
  const maxY = Math.max(margin, bounds.height - bubbleSize - bottomInset);

  return {
    x: Math.min(Math.max(pos.x, margin), maxX),
    y: Math.min(Math.max(pos.y, margin), maxY),
  };
}

/**
 * Snap the bubble horizontally to whichever viewport edge is closer while
 * clamping vertically inside safe bounds.
 */
export function snapBubbleToHorizontalEdge(
  pos: BubblePosition,
  bubbleSize: number,
  bounds: ViewportBounds
): BubblePosition {
  const clamped = clampBubblePosition(pos, bubbleSize, bounds);
  const margin = bounds.margin ?? 16;
  const centerX = clamped.x + bubbleSize / 2;
  const targetX =
    centerX < bounds.width / 2
      ? margin
      : Math.max(margin, bounds.width - bubbleSize - margin);

  return {
    x: targetX,
    y: clamped.y,
  };
}

/**
 * Compute the screen-space center of the bottom drag-to-bin dismiss target.
 */
export function computeBinCenter(
  bounds: ViewportBounds,
  binBottomOffset: number = 32,
  binSize: number = 68
): BubblePosition {
  return {
    x: bounds.width / 2,
    y: bounds.height - binBottomOffset - binSize / 2,
  };
}

/**
 * Evaluate proximity between the dragged bubble center and the bottom bin center.
 */
export function computeBinProximity(
  bubblePos: BubblePosition,
  bubbleSize: number,
  binCenter: BubblePosition,
  captureRadius: number = 78
): BinProximityResult {
  const bubbleCenterX = bubblePos.x + bubbleSize / 2;
  const bubbleCenterY = bubblePos.y + bubbleSize / 2;
  const dx = bubbleCenterX - binCenter.x;
  const dy = bubbleCenterY - binCenter.y;
  const distance = Math.hypot(dx, dy);

  const influenceRadius = captureRadius * 2.1;
  const rawProximity = Math.max(0, Math.min(1, 1 - distance / influenceRadius));
  const inCaptureZone = distance <= captureRadius;
  const binScale = inCaptureZone ? 1.24 : 1 + rawProximity * 0.14;

  return {
    distance,
    proximity: rawProximity,
    inCaptureZone,
    binScale,
  };
}

/**
 * Generate radial hydro droplets and glowing beam sparks for the bin shatter burst.
 */
export function createShatterParticles(
  originX: number,
  originY: number,
  primaryColor: string,
  accentColor: string,
  count: number = 44,
  seed?: number
): ShatterParticle[] {
  const rand = seed !== undefined ? createSeededRandom(seed) : Math.random;
  const particles: ShatterParticle[] = [];

  for (let i = 0; i < count; i++) {
    const angle = (i / count) * Math.PI * 2 + (rand() - 0.5) * 0.35;
    const isBeam = i % 3 === 0;
    const speed = isBeam ? 210 + rand() * 240 : 110 + rand() * 190;

    particles.push({
      x: originX + (rand() - 0.5) * 14,
      y: originY + (rand() - 0.5) * 14,
      vx: Math.cos(angle) * speed,
      vy: Math.sin(angle) * speed - 45,
      radius: isBeam ? 2.4 + rand() * 2.2 : 3.2 + rand() * 4.5,
      alpha: 1,
      decay: isBeam ? 1.45 + rand() * 0.55 : 1.15 + rand() * 0.45,
      color: i % 2 === 0 ? primaryColor : accentColor,
      kind: isBeam ? "beam" : "droplet",
    });
  }

  return particles;
}

/**
 * Advance shatter particles by `dtSeconds` with fluid air drag and gravity.
 */
export function stepShatterParticles(
  particles: ShatterParticle[],
  dtSeconds: number
): ShatterParticle[] {
  const dt = Math.min(Math.max(dtSeconds, 0), 0.05);
  const drag = Math.pow(0.22, dt);
  const gravity = 360;
  const next: ShatterParticle[] = [];

  for (const p of particles) {
    const alpha = p.alpha - p.decay * dt;
    if (alpha <= 0.02) continue;

    const vx = p.vx * drag;
    const vy = p.vy * drag + gravity * dt;

    next.push({
      ...p,
      x: p.x + vx * dt,
      y: p.y + vy * dt,
      vx,
      vy,
      alpha,
    });
  }

  return next;
}
