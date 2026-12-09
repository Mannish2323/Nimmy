import test from "node:test";
import assert from "node:assert/strict";
import {
  clampBubblePosition,
  computeBinCenter,
  computeBinProximity,
  createShatterParticles,
  snapBubbleToHorizontalEdge,
  stepShatterParticles,
} from "../src/lib/hydroBubblePhysics.ts";

test("clampBubblePosition keeps bubble inside viewport safe bounds", () => {
  const bounds = { width: 400, height: 800, margin: 16, bottomSafeInset: 24 };

  assert.deepEqual(clampBubblePosition({ x: -40, y: -15 }, 74, bounds), {
    x: 16,
    y: 16,
  });

  assert.deepEqual(clampBubblePosition({ x: 999, y: 999 }, 74, bounds), {
    x: 400 - 74 - 16,
    y: 800 - 74 - 24,
  });
});

test("snapBubbleToHorizontalEdge snaps to closer left or right edge", () => {
  const bounds = { width: 400, height: 800, margin: 16 };

  const snappedLeft = snapBubbleToHorizontalEdge({ x: 100, y: 200 }, 74, bounds);
  assert.equal(snappedLeft.x, 16);
  assert.equal(snappedLeft.y, 200);

  const snappedRight = snapBubbleToHorizontalEdge({ x: 260, y: 200 }, 74, bounds);
  assert.equal(snappedRight.x, 400 - 74 - 16);
});

test("computeBinProximity enters capture zone when dragged near bottom bin", () => {
  const bounds = { width: 400, height: 800 };
  const binCenter = computeBinCenter(bounds, 28, 70);

  const far = computeBinProximity({ x: 20, y: 100 }, 74, binCenter, 82);
  assert.equal(far.inCaptureZone, false);
  assert.equal(far.proximity, 0);

  const centeredBubbleTopLeft = {
    x: binCenter.x - 37,
    y: binCenter.y - 37,
  };
  const inside = computeBinProximity(centeredBubbleTopLeft, 74, binCenter, 82);
  assert.equal(inside.inCaptureZone, true);
  assert.equal(inside.proximity, 1);
  assert.equal(inside.binScale, 1.24);
});

test("shatter particles burst radially and dissolve cleanly over simulation steps", () => {
  const initial = createShatterParticles(200, 700, "#38bdf8", "#fbbf24", 36, 1337);
  assert.equal(initial.length, 36);
  assert.ok(initial.some((p) => p.kind === "beam"));
  assert.ok(initial.some((p) => p.kind === "droplet"));

  let particles = initial;
  for (let i = 0; i < 6; i++) {
    particles = stepShatterParticles(particles, 0.03);
  }
  assert.ok(particles.length > 0);
  assert.ok(particles.every((p) => p.alpha < 1));

  for (let i = 0; i < 60; i++) {
    particles = stepShatterParticles(particles, 0.03);
  }
  assert.equal(particles.length, 0);
});
