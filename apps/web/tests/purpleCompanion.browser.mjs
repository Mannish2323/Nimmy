// Local, real-browser regression. Requires an existing Chromium binary and a
// running production web server; installs nothing and never changes app data.
// node tests/purpleCompanion.browser.mjs --start-server http://127.0.0.1:3000 /tmp/screens /tmp/evidence.json
// Set NIMMY_CHROMIUM_PATH to an installed Chrome/Chromium executable. Omit
// --start-server to use an already-running production server. Output stays external.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdir, writeFile, readFile } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { launchChromium } from "../../../tools/companion/cdp_client.mjs";

const args = process.argv.slice(2);
const startServer = args.includes("--start-server");
const positional = args.filter((arg) => arg !== "--start-server");
const base = positional[0] || "http://127.0.0.1:3000";
assert.ok(["127.0.0.1", "localhost"].includes(new URL(base).hostname), "Only a local test server may be used");
const outputRoot = resolve(process.env.NIMMY_BROWSER_EVIDENCE_DIR || "/tmp/nimmy-companion-evidence");
const screenshots = resolve(positional[1] || join(outputRoot, "web", "screenshots"));
const evidence = resolve(positional[2] || join(outputRoot, "web", "results.json"));
await mkdir(screenshots, { recursive: true }); await mkdir(dirname(evidence), { recursive: true });
let browser;
let server;
let serverFailure;
const checks = [];
const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const hash = (data) => createHash("sha256").update(data).digest("hex");
const send = (...args) => browser.send(...args);
const evaluate = (...args) => browser.evaluate(...args);
const until = (...args) => browser.until(...args);
let navigationId = 0;
let motionChangeId = 0;

async function setReducedMotion(reduced) {
  const id = ++motionChangeId;
  // CDP acknowledges the emulation command before the document necessarily
  // dispatches MediaQueryList's change event. Observe that real event, then
  // flush rendering observers before measuring a stopped renderer. A fixed
  // wall-clock sleep races software WebGL on a busy hosted runner.
  await evaluate(`(() => {
    const media = matchMedia('(prefers-reduced-motion: reduce)');
    window.__nimmyMotionChange = media.matches === ${reduced} ? ${id} : 0;
    if (media.matches !== ${reduced}) media.addEventListener('change', (event) => {
      if (event.matches === ${reduced}) window.__nimmyMotionChange = ${id};
    }, { once: true });
  })()`);
  await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-reduced-motion", value: reduced ? "reduce" : "no-preference" }] });
  await until(`window.__nimmyMotionChange === ${id} && matchMedia('(prefers-reduced-motion: reduce)').matches === ${reduced}`, "document motion-preference change");
  await evaluate("new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve(true))))");
}

async function startProductionServer() {
  const port = new URL(base).port || "3000";
  assert.match(port, /^\d+$/);
  server = spawn(process.execPath, ["node_modules/next/dist/bin/next", "start", "--hostname", "127.0.0.1", "--port", port], {
    cwd: fileURLToPath(new URL("..", import.meta.url)), stdio: ["ignore", "pipe", "pipe"],
  });
  let logs = "";
  const collect = (chunk) => { logs = (logs + chunk).slice(-8192); };
  server.stdout.on("data", collect); server.stderr.on("data", collect);
  server.once("error", (error) => { serverFailure = error; });
  server.once("exit", (code) => { serverFailure = new Error(`Next server exited (${code}): ${logs}`); });
  for (let attempt = 0; attempt < 100; attempt++) {
    if (serverFailure) throw serverFailure;
    try { const response = await fetch(base, { signal: AbortSignal.timeout(1000) }); if (response.ok) return; } catch {}
    await delay(150);
  }
  throw new Error(`Production server did not become ready: ${logs}`);
}

const ready = "(() => { const c = document.querySelector('canvas[data-purple-companion]'); return c && c.width > 0 && getComputedStyle(c.parentElement).opacity === '1'; })()";
async function navigate(path) {
  const marker = `previous-document-${++navigationId}`;
  await evaluate(`window.__nimmyPreviousDocument = ${JSON.stringify(marker)}`);
  await send("Page.navigate", { url: base + path });
  await until(`window.__nimmyPreviousDocument !== ${JSON.stringify(marker)} && location.pathname === ${JSON.stringify(path)} && document.readyState === 'complete'`, "new page document");
}
async function open(path, width, height = 1000) {
  await send("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: 1, mobile: false });
  await navigate(path);
  await until(ready, "actual 3D model");
  await delay(350);
  assert.equal(await evaluate("document.querySelectorAll('canvas[data-purple-companion]').length"), 1);
  checks.push({ name: `${path} ${width}px: actual model ready, one viewer canvas`, passed: true });
}

async function screenshot(name, clip) {
  const bytes = await browser.screenshot({ clip });
  if (name) await writeFile(join(screenshots, name + ".png"), bytes);
  return hash(bytes);
}

async function clip() {
  return evaluate("(() => { const r = document.querySelector('canvas[data-purple-companion]').getBoundingClientRect(); return { x:r.x, y:r.y, width:r.width, height:r.height, scale:1 }; })()");
}

async function click(label) {
  assert.equal(await evaluate(`(() => { const b = [...document.querySelectorAll('button')].find(b => b.getAttribute('aria-label') === ${JSON.stringify(label)} || b.textContent.trim() === ${JSON.stringify(label)}); if (!b) return false; b.click(); return true; })()`), true, `Button ${label} exists`);
  await delay(180);
}

try {
  if (startServer) await startProductionServer();
  browser = await launchChromium();
  await send("Page.bringToFront");
  await send("Page.addScriptToEvaluateOnNewDocument", { source: `
    window.__companionDraws = 0;
    for (const Kind of [window.WebGLRenderingContext, window.WebGL2RenderingContext]) {
      if (!Kind) continue;
      for (const name of ['drawElements', 'drawArrays']) {
        const original = Kind.prototype[name];
        Kind.prototype[name] = function(...args) { if(this.canvas.dataset.purpleCompanion) window.__companionDraws++; return original.apply(this,args); };
      }
    }
  ` });
  await setReducedMotion(true);
  await open("/studio", 1440);
  await until("(() => { const image = document.querySelector('[aria-label^=\"Open Nimmy AI Assistant\"] img'); return image && image.src.endsWith('nimmy-purple-ai-avatar.webp') && image.complete && image.naturalWidth > 0; })()", "floating assistant portrait");
  checks.push({ name: "Global floating assistant uses the actual-model portrait without another 3D canvas", passed: true });
  await screenshot("studio-desktop");
  const box = await clip();
  // Compare the model's center, excluding the surrounding CSS focus outline
  // and status badge. Full-view screenshots retain all visible UI for review.
  const inset = Math.min(40, box.width / 10, box.height / 10);
  const modelClip = { ...box, x: box.x + inset, y: box.y + inset, width: box.width - inset * 2, height: box.height - inset * 2 };
  const baseline = await screenshot(null, modelClip);
  await click("Turn Nimmy right"); assert.notEqual(await screenshot(null, modelClip), baseline);
  await click("Reset view"); assert.equal(await screenshot(null, modelClip), baseline);
  await click("Zoom in"); assert.notEqual(await screenshot(null, modelClip), baseline);
  await click("Reset view"); assert.equal(await screenshot(null, modelClip), baseline);
  checks.push({ name: "Studio button turn/zoom alter real rendered pixels; reset restores the same pixels", passed: true });
  await evaluate("document.querySelector('canvas[data-purple-companion]').parentElement.parentElement.focus()");
  await send("Input.dispatchKeyEvent", { type: "keyDown", key: "ArrowRight", code: "ArrowRight", windowsVirtualKeyCode: 39 });
  await delay(150); assert.notEqual(await screenshot(null, modelClip), baseline);
  await send("Input.dispatchKeyEvent", { type: "keyDown", key: "Home", code: "Home", windowsVirtualKeyCode: 36 });
  await delay(150); assert.equal(await screenshot(null, modelClip), baseline);
  await send("Input.dispatchMouseEvent", { type: "mousePressed", x: box.x + box.width / 2, y: box.y + box.height / 2, button: "left", clickCount: 1 });
  await send("Input.dispatchMouseEvent", { type: "mouseMoved", x: box.x + box.width / 2 + 60, y: box.y + box.height / 2, button: "left", buttons: 1 });
  await send("Input.dispatchMouseEvent", { type: "mouseReleased", x: box.x + box.width / 2 + 60, y: box.y + box.height / 2, button: "left", clickCount: 1 });
  await delay(150); assert.notEqual(await screenshot(null, modelClip), baseline);
  await click("Reset view"); assert.equal(await screenshot(null, modelClip), baseline);
  checks.push({ name: "Studio keyboard turn/Home and pointer drag control real model", passed: true });
  const beforeReduced = await evaluate("window.__companionDraws"); await delay(450);
  assert.equal(await evaluate("window.__companionDraws"), beforeReduced);
  await setReducedMotion(false);
  await until(`window.__companionDraws > ${beforeReduced}`, "motion restart");
  await setReducedMotion(true);
  const stopped = await evaluate("window.__companionDraws"); await delay(450);
  assert.equal(await evaluate("window.__companionDraws"), stopped);
  checks.push({ name: "Reduced motion produces a static model; preference changes stop/restart real GPU draws", passed: true });
  console.log("Desktop Studio model/control/reduced-motion checks passed");

  await open("/studio", 390, 844); await screenshot("studio-narrow");
  assert.ok(await evaluate("document.documentElement.scrollWidth <= innerWidth"), "No narrow Studio horizontal overflow");
  await setReducedMotion(false);
  await evaluate(`(() => {
    const container = document.querySelector('canvas[data-purple-companion]').parentElement;
    window.__nimmyObservedOffscreen = false;
    const observer = new IntersectionObserver((entries) => {
      if (entries.some(entry => entry.target === container && !entry.isIntersecting)) {
        window.__nimmyObservedOffscreen = true;
        observer.disconnect();
      }
    });
    observer.observe(container);
    window.scrollTo(0, document.documentElement.scrollHeight);
  })()`);
  await until("window.__nimmyObservedOffscreen && document.querySelector('canvas[data-purple-companion]').getBoundingClientRect().bottom < 0", "actual offscreen intersection change");
  await evaluate("new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve(true))))");
  assert.ok(await evaluate("document.querySelector('canvas[data-purple-companion]').getBoundingClientRect().bottom < 0"), "Model is actually offscreen");
  const offscreen = await evaluate("window.__companionDraws"); await delay(450);
  assert.equal(await evaluate("window.__companionDraws"), offscreen);
  await evaluate("window.scrollTo(0,0)"); await until(`window.__companionDraws > ${offscreen}`, "visible model motion restart");
  checks.push({ name: "Narrow Studio has no horizontal overflow and offscreen model stops GPU draws", passed: true });
  await setReducedMotion(true);

  await open("/dashboard", 1440); await screenshot("dashboard-desktop");
  await click("Turn right"); await click("Zoom in"); await click("Reset view");
  await open("/dashboard", 390, 844); await screenshot("dashboard-narrow");
  assert.ok(await evaluate("document.documentElement.scrollWidth <= innerWidth"), "No narrow Dashboard horizontal overflow");
  checks.push({ name: "Dashboard desktop controls and narrow layout render the actual companion", passed: true });
  console.log("Desktop/narrow Studio and Dashboard checks passed");

  await send("Network.setBlockedURLs", { urls: ["*/models/nimmy-purple-ai.glb"] });
  await send("Network.setCacheDisabled", { cacheDisabled: true });
  await navigate("/studio");
  await until("document.body.innerText.includes('3D view unavailable')", "fallback status");
  assert.equal(await evaluate("document.querySelectorAll('canvas[data-purple-companion]').length"), 0);
  await until("[...document.images].some(i=>i.src.endsWith('nimmy-purple-ai-poster.webp') && i.complete && i.naturalWidth>0)", "fallback poster image");
  await screenshot("studio-fallback");
  await send("Network.setBlockedURLs", { urls: [] });
  await click("Retry 3D"); await until(ready, "retried actual model");
  assert.equal(await evaluate("document.querySelectorAll('canvas[data-purple-companion]').length"), 1);
  checks.push({ name: "Blocked model shows real poster/error without canvas; Retry loads one live model", passed: true });
  assert.deepEqual(browser.exceptions, []);
  checks.push({ name: "No uncaught browser JavaScript exceptions", passed: true });
  console.log(`All ${checks.length} real-browser checks passed`);
} catch (error) {
  checks.push({ name: "Browser regression", passed: false, error: error.message });
  try { await screenshot("failure"); } catch {}
  process.exitCode = 1;
  console.error(error);
} finally {
  const runtimePath = new URL("../src/lib/purpleCompanionRuntime.ts", import.meta.url);
  const modelPath = new URL("../public/models/nimmy-purple-ai.glb", import.meta.url);
  await writeFile(evidence, JSON.stringify({
    outcome: !browser ? "blocked" : checks.some((check) => !check.passed) ? "failed" : "passed",
    browserExecuted: Boolean(browser),
    environment: "Local headless Chromium with SwiftShader software WebGL; not physical device/GPU evidence",
    browserVersion: browser?.browserVersion, runtimeSha256: hash(await readFile(runtimePath)), modelSha256: hash(await readFile(modelPath)),
    checks, uncaughtExceptions: browser?.exceptions || [], assetResponses: browser?.assetResponses || [], screenshotDirectory: screenshots,
  }, null, 2) + "\n");
  await browser?.close();
  server?.kill("SIGTERM");
}
