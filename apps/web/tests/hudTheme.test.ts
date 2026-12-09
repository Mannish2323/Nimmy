import test from "node:test";
import assert from "node:assert/strict";
import {
  computeFrameIntervalMs,
  computeHudPalette,
  DEFAULT_HUD_HUE,
  HUD_THEME_PRESETS,
  hslToRgb,
  sanitizeHudHue,
} from "../src/lib/hudTheme.ts";

test("sanitizeHudHue wraps angles and falls back to default for invalid inputs", () => {
  assert.equal(sanitizeHudHue(undefined), DEFAULT_HUD_HUE);
  assert.equal(sanitizeHudHue("not-a-number"), DEFAULT_HUD_HUE);
  assert.equal(sanitizeHudHue(365), 5);
  assert.equal(sanitizeHudHue(-20), 340);
});

test("hslToRgb and computeHudPalette produce valid hex and rgb strings", () => {
  const red = hslToRgb(0, 100, 50);
  assert.deepEqual(red, { r: 255, g: 0, b: 0 });

  for (const preset of HUD_THEME_PRESETS) {
    const palette = computeHudPalette(preset.hue);
    assert.match(palette.primaryHex, /^#[0-9a-f]{6}$/);
    assert.match(palette.primaryRgb, /^\d+, \d+, \d+$/);
  }
});

test("computeFrameIntervalMs throttles cleanly in power-save and reduced-motion modes", () => {
  assert.ok(Math.abs(computeFrameIntervalMs(false, false) - 1000 / 60) < 0.01);
  assert.ok(Math.abs(computeFrameIntervalMs(true, false) - 1000 / 15) < 0.01);
  assert.equal(computeFrameIntervalMs(false, true), 1000);
});
