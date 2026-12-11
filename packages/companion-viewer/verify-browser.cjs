#!/usr/bin/env node
"use strict";

// Actual software-WebGL acceptance check using existing Chrome and Node 24 CDP.
// No browser downloads, Playwright dependency, user profile or external server.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const http = require("node:http");
const path = require("node:path");
const crypto = require("node:crypto");
const { pathToFileURL } = require("node:url");

const root = path.resolve(__dirname, "../..");
const assets = path.join(root, "apps/mobile/android/app/src/main/assets/companion");
const outputDirectory = process.env.NIMMY_BROWSER_EVIDENCE_DIR
  ? path.join(process.env.NIMMY_BROWSER_EVIDENCE_DIR, "offline")
  : path.join(root, "docs/evidence/2026-12-11-purple-companion");
const evidencePath = path.join(outputDirectory,
  process.env.NIMMY_BROWSER_EVIDENCE_DIR ? "results.json" : "browser-software-webgl.json");
const screenshotDirectory = process.env.NIMMY_VIEWER_SCREENSHOTS ||
  (process.env.NIMMY_BROWSER_EVIDENCE_DIR ? path.join(outputDirectory, "screenshots") : path.resolve(root, "../nimmy-purple-viewer-check"));
const files = {
  "/index.html": "text/html; charset=utf-8",
  "/viewer.js": "application/javascript; charset=utf-8",
  "/nimmy-purple-ai.glb": "model/gltf-binary",
  "/nimmy-purple-ai-poster.webp": "image/webp",
};
const headers = {
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
  "Content-Security-Policy": "default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' blob: data:; connect-src 'self' blob:; frame-src 'none'; worker-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'",
};
const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const hash = (bytes) => crypto.createHash("sha256").update(bytes).digest("hex");
const evidence = {
  observed_at_utc: new Date().toISOString(),
  status: "IN_PROGRESS",
  kind: "Chromium software WebGL over Node 24 CDP, not an Android device",
  build_manifest_sha256: null,
  browser: null,
  webgl: null,
  checks: {},
  requests: [],
  unexpected_requests: [],
  page_errors: [],
  screenshots: [],
  runtime_observations: [],
};

function instrument(native) {
  const trace = { frames: 0, statuses: [], contexts: [] };
  window.__nimmyViewerCheck = trace;
  const requestFrame = window.requestAnimationFrame.bind(window);
  window.requestAnimationFrame = (callback) => requestFrame((time) => { trace.frames++; callback(time); });
  const getContext = HTMLCanvasElement.prototype.getContext;
  HTMLCanvasElement.prototype.getContext = function (...args) {
    const context = getContext.apply(this, args);
    if (context && (args[0] === "webgl2" || args[0] === "webgl")) {
      const extension = context.getExtension("WEBGL_debug_renderer_info");
      trace.contexts.push({
        kind: args[0],
        renderer: context.getParameter(extension?.UNMASKED_RENDERER_WEBGL || context.RENDERER),
        vendor: context.getParameter(extension?.UNMASKED_VENDOR_WEBGL || context.VENDOR),
        version: context.getParameter(context.VERSION),
      });
    }
    return context;
  };
  if (native) window.NimmyCompanionBridge = { postMessage: (message) => { trace.statuses.push(JSON.parse(message)); } };
}

async function main() {
  const { launchChromium } = await import(pathToFileURL(path.join(root, "tools/companion/cdp_client.mjs")).href);
  // Sharp is an existing Next dependency, used only to compare actual screenshots.
  const sharp = require(require.resolve("sharp", { paths: [path.join(root, "apps/web")] }));
  for (const name of [...Object.keys(files).map((file) => file.slice(1)), "viewer-build.json"]) {
    if (!fs.existsSync(path.join(assets, name))) throw new Error(`Missing generated asset: ${name}`);
  }
  evidence.build_manifest_sha256 = hash(fs.readFileSync(path.join(assets, "viewer-build.json")));
  fs.mkdirSync(screenshotDirectory, { recursive: true });
  const serverRequests = new Set();
  let failModel = false;
  const server = http.createServer((request, response) => {
    const pathname = request.url;
    if (request.method !== "GET" || !Object.hasOwn(files, pathname)) {
      response.writeHead(403, { ...headers, "Content-Type": "text/plain" });
      response.end();
      return;
    }
    serverRequests.add(pathname);
    if (failModel && pathname === "/nimmy-purple-ai.glb") {
      response.writeHead(404, { ...headers, "Content-Type": "text/plain" });
      response.end();
      return;
    }
    response.writeHead(200, { ...headers, "Content-Type": files[pathname] });
    fs.createReadStream(path.join(assets, pathname.slice(1))).pipe(response);
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const origin = `http://127.0.0.1:${server.address().port}`;
  let client;
  let initializationScript;
  const collectBrowserEvidence = () => {
    const requests = client?.requests || [];
    evidence.unexpected_requests = [];
    for (const request of requests) {
      if (request === "about:blank" || request.startsWith(`blob:${origin}/`)) continue;
      try {
        const url = new URL(request);
        if (url.origin !== origin || url.search ||
            (url.pathname !== "/favicon.ico" && !Object.hasOwn(files, url.pathname))) {
          evidence.unexpected_requests.push(request);
        }
      } catch {
        evidence.unexpected_requests.push(request);
      }
    }
    evidence.requests = Array.from(new Set(requests)).filter((url) => url !== "about:blank")
      .map((url) => url.startsWith(origin) ? url.slice(origin.length) : url.startsWith(`blob:${origin}/`) ? "blob:local-texture" : url).sort();
    evidence.page_errors = [...(client?.exceptions || [])];
    evidence.checks.served_assets = Array.from(serverRequests).sort();
  };
  const observeRuntime = async (phase) => {
    if (!client) return;
    try {
      const observation = await client.evaluate(`(() => {
        const surface = document.querySelector('#companion-surface');
        const canvas = surface?.querySelector('canvas');
        const rect = surface?.getBoundingClientRect();
        const trace = window.__nimmyViewerCheck;
        return {
          visibility: document.visibilityState,
          hidden: document.hidden,
          focused: document.hasFocus(),
          reducedMotion: matchMedia('(prefers-reduced-motion: reduce)').matches,
          viewerStatus: document.querySelector('#companion-stage')?.dataset.status ?? null,
          frameCount: trace?.frames ?? null,
          statuses: trace?.statuses ?? [],
          viewport: { width: innerWidth, height: innerHeight },
          surface: rect ? { x: rect.x, y: rect.y, width: rect.width, height: rect.height, bottom: rect.bottom,
            visibility: getComputedStyle(surface).visibility } : null,
          canvas: canvas ? { width: canvas.width, height: canvas.height } : null,
          previewAnimationEnabled: document.querySelector('#animation-enabled')?.checked ?? null
        };
      })()`);
      evidence.runtime_observations.push({ phase, ...observation });
    } catch (error) {
      evidence.runtime_observations.push({ phase, observation_error: error.message.slice(0, 1000) });
    }
  };
  const recordScreenshot = async (name) => {
    const bytes = await client.screenshot();
    fs.writeFileSync(path.join(screenshotDirectory, name), bytes);
    evidence.screenshots.push({ name, bytes: bytes.length, sha256: hash(bytes) });
    return bytes;
  };
  const changedFraction = async (left, right) => {
    const decode = (bytes) => sharp(bytes).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
    const [a, b] = await Promise.all([decode(left), decode(right)]);
    assert.deepEqual(a.info, b.info);
    let changed = 0;
    for (let index = 0; index < a.data.length; index += 4) {
      if ([0, 1, 2].some((channel) => Math.abs(a.data[index + channel] - b.data[index + channel]) > 8)) changed++;
    }
    return changed / (a.info.width * a.info.height);
  };
  const navigate = async (native, expectedStatus) => {
    if (initializationScript) await client.send("Page.removeScriptToEvaluateOnNewDocument", { identifier: initializationScript });
    initializationScript = (await client.send("Page.addScriptToEvaluateOnNewDocument", {
      source: `(${instrument.toString()})(${JSON.stringify(native)});`,
    })).identifier;
    // Clear the old document before reusing the fixed URL; no query or path alias.
    await client.send("Page.navigate", { url: "about:blank" });
    await client.until("location.href === 'about:blank'", "blank transition");
    await client.send("Page.navigate", { url: `${origin}/index.html` });
    await client.until(`document.querySelector('#companion-stage')?.dataset.status === ${JSON.stringify(expectedStatus)}`,
      `${expectedStatus} viewer`, 45000);
    await observeRuntime(`${native ? "native" : "preview"}-${expectedStatus}-navigation`);
    // Establish the visible test surface only if Chrome reports this new
    // document hidden. Preserve that observation instead of changing app flags.
    if (await client.evaluate("document.hidden")) {
      await client.send("Page.bringToFront");
      await client.until("!document.hidden", "visible viewer document");
      await observeRuntime("navigation-brought-to-front");
    }
    await delay(150);
  };
  const frameDelta = async (milliseconds = 260) => {
    await delay(120);
    const before = await client.evaluate("window.__nimmyViewerCheck.frames");
    await delay(milliseconds);
    return await client.evaluate("window.__nimmyViewerCheck.frames") - before;
  };
  const startAnimation = async (phase, expression) => {
    await observeRuntime(`${phase}-before`);
    const before = await client.evaluate("window.__nimmyViewerCheck.frames");
    assert.ok(Number.isInteger(before), "Viewer frame instrumentation is available");
    await client.evaluate(expression);
    try {
      // Require successive real runtime callbacks. No test-created RAF is used,
      // and a busy software renderer gets a bounded opportunity to execute.
      await client.until(`document.querySelector('#companion-stage')?.dataset.status === 'error' ||
        window.__nimmyViewerCheck.frames >= ${before + 2}`, `${phase}: two actual animation callbacks`, 10000);
      assert.equal(await client.evaluate("document.querySelector('#companion-stage').dataset.status"), "ready");
      const observed = await client.evaluate("window.__nimmyViewerCheck.frames") - before;
      assert.ok(observed >= 2, `${phase} must execute at least two runtime animation callbacks`);
      return observed;
    } finally {
      await observeRuntime(`${phase}-after`);
    }
  };
  try {
    client = await launchChromium();
    evidence.browser = client.browserVersion;
    await client.send("Page.bringToFront");
    await client.send("Emulation.setDeviceMetricsOverride", { width: 390, height: 640, deviceScaleFactor: 1, mobile: false });
    await client.send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-reduced-motion", value: "no-preference" }] });
    await client.send("Network.setCacheDisabled", { cacheDisabled: true });
    await navigate(true, "ready");
    const initial = await client.evaluate(`({
      statuses: window.__nimmyViewerCheck.statuses,
      contexts: window.__nimmyViewerCheck.contexts,
      controlsHidden: document.querySelector('#preview-controls').hidden,
      canvases: document.querySelectorAll('#companion-surface canvas').length
    })`);
    assert.deepEqual(initial.statuses, [{ type: "loading" }, { type: "ready" }]);
    assert.equal(initial.controlsHidden, true);
    assert.equal(initial.canvases, 1);
    assert.ok(initial.contexts.some((context) => /SwiftShader|llvmpipe|Software/i.test(context.renderer)));
    evidence.webgl = initial.contexts;
    evidence.checks.loading_then_ready = true;
    evidence.checks.native_controls_hidden = true;
    evidence.checks.initial_inactive_raf_callbacks = await frameDelta();
    assert.equal(evidence.checks.initial_inactive_raf_callbacks, 0);
    const ready = await recordScreenshot("viewer-ready.png");

    await client.evaluate("window.NimmyCompanion.rotate(35)");
    await delay(100);
    const rotated = await recordScreenshot("viewer-rotated.png");
    evidence.checks.rotation_changed_pixel_fraction = await changedFraction(ready, rotated);
    assert.ok(evidence.checks.rotation_changed_pixel_fraction > 0.01);
    await client.evaluate("window.NimmyCompanion.zoom(0.2)");
    await delay(100);
    const zoomed = await recordScreenshot("viewer-zoomed.png");
    evidence.checks.zoom_changed_pixel_fraction = await changedFraction(rotated, zoomed);
    assert.ok(evidence.checks.zoom_changed_pixel_fraction > 0.01);
    await client.evaluate("window.NimmyCompanion.resetView()");
    await delay(100);
    const reset = await recordScreenshot("viewer-reset.png");
    evidence.checks.reset_changed_pixel_fraction = await changedFraction(ready, reset);
    assert.ok(evidence.checks.reset_changed_pixel_fraction < 0.001);

    evidence.checks.active_raf_callbacks = await startAnimation("native-active",
      "window.NimmyCompanion.update({ active: true, motionEnabled: true, state: 'speaking', audioLevel: 0.6 })");
    await client.evaluate("window.NimmyCompanion.update({ active: false })");
    evidence.checks.paused_raf_callbacks = await frameDelta();
    assert.equal(evidence.checks.paused_raf_callbacks, 0);
    await client.evaluate("window.NimmyCompanion.update({ active: true, motionEnabled: false })");
    evidence.checks.motion_disabled_raf_callbacks = await frameDelta();
    assert.equal(evidence.checks.motion_disabled_raf_callbacks, 0);
    await client.evaluate("window.NimmyCompanion.dispose()");
    assert.equal(await client.evaluate("document.querySelectorAll('#companion-surface canvas').length"), 0);
    await client.evaluate("window.NimmyCompanion.update({active:true}); window.NimmyCompanion.rotate(20)");
    evidence.checks.disposed_raf_callbacks = await frameDelta();
    assert.equal(evidence.checks.disposed_raf_callbacks, 0);
    const empty = await recordScreenshot("viewer-disposed.png");
    evidence.checks.rendered_model_pixel_fraction = await changedFraction(ready, empty);
    assert.ok(evidence.checks.rendered_model_pixel_fraction > 0.01);
    evidence.checks.disposed_canvas_count = await client.evaluate("document.querySelectorAll('#companion-surface canvas').length");
    assert.deepEqual(await client.evaluate("window.__nimmyViewerCheck.statuses"), initial.statuses);
    await observeRuntime("native-disposed");

    failModel = true;
    await navigate(true, "error");
    assert.deepEqual(await client.evaluate("window.__nimmyViewerCheck.statuses"), [
      { type: "loading" }, { type: "error", message: "viewer_unavailable" },
    ]);
    await client.until("document.querySelector('.poster').complete && document.querySelector('.poster').naturalWidth > 0", "poster fallback");
    assert.equal(await client.evaluate("getComputedStyle(document.querySelector('.poster')).visibility"), "visible");
    assert.equal(await client.evaluate("document.querySelectorAll('#companion-surface canvas').length"), 0);
    await recordScreenshot("viewer-model-error.png");
    evidence.checks.model_error_poster_fallback = true;

    failModel = false;
    await navigate(false, "ready");
    assert.equal(await client.evaluate("document.querySelector('#preview-controls').hidden"), false);
    assert.equal(await client.evaluate("document.querySelector('#animation-enabled').checked"), false);
    await client.evaluate("document.querySelector('#rotate-left').click()");
    evidence.checks.preview_active_raf_callbacks = await startAnimation("preview-active",
      "document.querySelector('#animation-enabled').click()");
    await client.evaluate("document.querySelector('#animation-enabled').click()");
    evidence.checks.preview_paused_raf_callbacks = await frameDelta();
    assert.equal(evidence.checks.preview_paused_raf_callbacks, 0);
    evidence.checks.browser_preview_controls = true;

    collectBrowserEvidence();
    assert.deepEqual(evidence.checks.served_assets, Object.keys(files).sort());
    assert.deepEqual(evidence.unexpected_requests, []);
    assert.deepEqual(evidence.page_errors, []);
    evidence.checks.local_requests_only = true;
    evidence.status = "VERIFIED";
  } finally {
    // Preserve diagnostics even when an earlier assertion or timeout prevented
    // the successful-path request/status checks from being reached.
    await observeRuntime("final");
    collectBrowserEvidence();
    await client?.close();
    server.closeAllConnections();
    await new Promise((resolve) => server.close(resolve));
  }
}

main().catch((error) => {
  evidence.status = "FAILED";
  evidence.failure = error.message.slice(0, 3000);
  process.exitCode = 1;
}).finally(() => {
  fs.mkdirSync(path.dirname(evidencePath), { recursive: true });
  fs.writeFileSync(evidencePath, JSON.stringify(evidence, null, 2) + "\n");
  console.log(`${evidence.status}: ${evidencePath}`);
  console.log(`Screenshots: ${screenshotDirectory}`);
  console.log(JSON.stringify(evidence.checks, null, 2));
  if (evidence.failure) console.error(evidence.failure);
});
