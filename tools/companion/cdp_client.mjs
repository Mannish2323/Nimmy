/** Small CDP client for testing our local viewers with an existing Chrome binary.
 * Uses only Node built-ins. No browser download, npm dependency or user profile.
 */
import { spawn } from "node:child_process";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";

const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

export async function launchChromium({ executable = process.env.NIMMY_CHROMIUM_PATH || "chromium" } = {}) {
  const profile = await mkdtemp(join(tmpdir(), "nimmy-companion-browser-"));
  const chromium = spawn(executable, [
    "--headless", "--no-sandbox", "--disable-dev-shm-usage", "--disable-background-networking", "--no-first-run",
    "--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--remote-debugging-port=0",
    `--user-data-dir=${profile}`, "about:blank",
  ], { stdio: ["ignore", "ignore", "pipe"] });
  let socket;
  let session;
  let seq = 0;
  const pending = new Map();
  const exceptions = [];
  const assetResponses = [];
  const requests = [];

  async function close() {
    for (const request of pending.values()) { clearTimeout(request.timer); request.reject(new Error("Browser closed")); }
    pending.clear();
    socket?.close();
    chromium.kill("SIGTERM");
    await delay(200);
    await rm(profile, { recursive: true, force: true }).catch(() => {});
  }

  function send(method, params = {}, sessionId = session) {
    return new Promise((resolve, reject) => {
      const id = ++seq;
      const timer = setTimeout(() => { pending.delete(id); reject(new Error(`Timed out: ${method}`)); }, 30000);
      pending.set(id, { resolve, reject, timer });
      socket.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }));
    });
  }

  async function evaluate(expression) {
    const reply = await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true });
    if (reply.exceptionDetails) throw new Error(reply.exceptionDetails.exception?.description || reply.exceptionDetails.text);
    return reply.result.value;
  }

  async function until(expression, label, timeout = 30000) {
    const end = Date.now() + timeout;
    do {
      try { if (await evaluate(expression)) return; }
      catch (error) {
        // Navigation destroys the old JS realm before the next one is ready.
        // Other JavaScript errors remain actual test failures.
        if (!/context was destroyed|Cannot find context|Inspected target navigated/i.test(error.message)) throw error;
      }
      await delay(120);
    } while (Date.now() < end);
    throw new Error(`Timed out waiting for ${label}`);
  }

  try {
    const endpoint = await new Promise((resolve, reject) => {
      let output = "";
      const timer = setTimeout(() => reject(new Error("Chrome did not expose a local DevTools endpoint")), 15000);
      chromium.stderr.on("data", (chunk) => {
        output = (output + chunk).slice(-16384);
        const match = output.match(/DevTools listening on (ws:\/\/[^\s]+)/);
        if (match) { clearTimeout(timer); resolve(match[1]); }
      });
      chromium.once("error", (error) => { clearTimeout(timer); reject(error); });
      chromium.once("exit", (code) => { clearTimeout(timer); reject(new Error(`Chrome exited before connecting (${code}); set NIMMY_CHROMIUM_PATH to an existing executable`)); });
    });
    socket = new WebSocket(endpoint);
    await new Promise((resolve, reject) => { socket.addEventListener("open", resolve, { once: true }); socket.addEventListener("error", reject, { once: true }); });
    socket.addEventListener("message", (event) => {
      const message = JSON.parse(String(event.data));
      if (message.id) {
        const request = pending.get(message.id); if (!request) return;
        clearTimeout(request.timer); pending.delete(message.id);
        if (message.error) request.reject(new Error(JSON.stringify(message.error))); else request.resolve(message.result);
      } else if (message.method === "Network.requestWillBeSent") {
        requests.push(message.params.request.url);
      } else if (message.method === "Runtime.exceptionThrown") {
        const detail = message.params.exceptionDetails;
        exceptions.push(detail.exception?.description || detail.text);
      } else if (message.method === "Network.responseReceived" && /(?:\/models\/|nimmy-purple-ai)/.test(message.params.response.url)) {
        assetResponses.push({ path: new URL(message.params.response.url).pathname, status: message.params.response.status });
      }
    });
    const browserVersion = await send("Browser.getVersion");
    const { targetId } = await send("Target.createTarget", { url: "about:blank" });
    session = (await send("Target.attachToTarget", { targetId, flatten: true })).sessionId;
    await send("Page.enable"); await send("Runtime.enable"); await send("Network.enable");
    return {
      send, evaluate, until, browserVersion, exceptions, assetResponses, requests, close,
      async screenshot({ clip } = {}) {
        const capture = await send("Page.captureScreenshot", { format: "png", ...(clip ? { clip } : {}) });
        return Buffer.from(capture.data, "base64");
      },
    };
  } catch (error) { await close(); throw error; }
}
