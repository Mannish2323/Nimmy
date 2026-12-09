import test from "node:test";
import assert from "node:assert/strict";
import {
  DEFAULT_HYDRO_STUDIO_CONFIG,
  sanitizeHydroStudioConfig,
} from "../src/lib/hydroStudioConfig.ts";

test("sanitizeHydroStudioConfig falls back to safe defaults for invalid fields", () => {
  const cfg = sanitizeHydroStudioConfig({
    theme: "unknown_theme" as never,
    hat: "bad_hat" as never,
    eyeStyle: "laser" as never,
    bubbleSize: 400,
    animationSpeed: -2,
    language: "klingon" as never,
  });

  assert.equal(cfg.theme, DEFAULT_HYDRO_STUDIO_CONFIG.theme);
  assert.equal(cfg.hat, DEFAULT_HYDRO_STUDIO_CONFIG.hat);
  assert.equal(cfg.eyeStyle, DEFAULT_HYDRO_STUDIO_CONFIG.eyeStyle);
  assert.equal(cfg.bubbleSize, 96);
  assert.equal(cfg.animationSpeed, 0.5);
  assert.equal(cfg.language, DEFAULT_HYDRO_STUDIO_CONFIG.language);
});

test("sanitizeHydroStudioConfig preserves valid customization selections", () => {
  const cfg = sanitizeHydroStudioConfig({
    theme: "purple_magic",
    hat: "crown",
    eyeStyle: "chibi",
    bubbleSize: 82,
    animationSpeed: 1.4,
    sleepMode: true,
    batterySaver: true,
    language: "hinglish",
  });

  assert.deepEqual(cfg, {
    theme: "purple_magic",
    hat: "crown",
    eyeStyle: "chibi",
    mood: "happy",
    bubbleSize: 82,
    animationSpeed: 1.4,
    sleepMode: true,
    ttsEnabled: true,
    language: "hinglish",
    batterySaver: true,
  });
});
