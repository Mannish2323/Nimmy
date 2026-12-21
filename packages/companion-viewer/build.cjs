#!/usr/bin/env node
"use strict";

// Uses only dependencies already pinned by apps/web/package-lock.json.
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const crypto = require("node:crypto");
const { pathToFileURL } = require("node:url");

const root = path.resolve(__dirname, "../..");
const dependencies = path.join(root, "apps/web/node_modules");
const destination = path.join(root, "apps/mobile/android/app/src/main/assets/companion");
const runtimePath = path.join(root, "apps/web/src/lib/purpleCompanionRuntime.ts");
const entryPath = path.join(__dirname, "src/viewer.ts");
const args = process.argv.slice(2);
if (args.some((arg) => arg !== "--check") || args.length > 1) {
  console.error("Usage: node packages/companion-viewer/build.cjs [--check]");
  process.exit(2);
}
const checkOnly = args.includes("--check");

function relative(file) {
  return path.relative(root, file).split(path.sep).join("/");
}

function sha256(bytes) {
  return crypto.createHash("sha256").update(bytes).digest("hex");
}

function digestFile(file) {
  const bytes = fs.readFileSync(file);
  return { sha256: sha256(bytes), bytes: bytes.length };
}

function loadBuildDependency(name) {
  try {
    return require(require.resolve(name, { paths: [path.join(root, "apps/web")] }));
  } catch (error) {
    throw new Error(`Missing local build dependency ${name}. Run npm ci in apps/web with the committed lockfile before building.`, { cause: error });
  }
}

function typecheck(ts) {
  const program = ts.createProgram([entryPath], {
    target: ts.ScriptTarget.ES2020,
    module: ts.ModuleKind.ESNext,
    moduleResolution: ts.ModuleResolutionKind.Bundler,
    lib: ["lib.es2020.d.ts", "lib.dom.d.ts", "lib.dom.iterable.d.ts"],
    types: [],
    strict: true,
    noEmit: true,
    skipLibCheck: true,
    isolatedModules: true,
    allowImportingTsExtensions: true,
  });
  const errors = ts.getPreEmitDiagnostics(program).filter(
    (diagnostic) => diagnostic.category === ts.DiagnosticCategory.Error,
  );
  if (errors.length) {
    throw new Error(ts.formatDiagnosticsWithColorAndContext(errors, {
      getCanonicalFileName: (file) => file,
      getCurrentDirectory: () => root,
      getNewLine: () => "\n",
    }));
  }
  return program.getSourceFiles().map((file) => path.resolve(file.fileName))
    .filter((file) => file.startsWith(`${root}${path.sep}`) && !file.includes(`${path.sep}node_modules${path.sep}`));
}

function compile(webpack, directory) {
  const allowedSources = new Set([
    entryPath,
    runtimePath,
    path.join(__dirname, "src/protocol.ts"),
  ]);
  const threeRoot = path.join(dependencies, "three") + path.sep;
  return new Promise((resolve, reject) => {
    const compiler = webpack({
      mode: "production",
      context: root,
      target: ["web", "es2020"],
      entry: entryPath,
      devtool: false,
      cache: false,
      output: {
        path: directory,
        filename: "viewer.js",
        publicPath: "",
        iife: true,
        chunkLoading: false,
      },
      resolve: {
        extensions: [".ts", ".js"],
        modules: [dependencies],
      },
      module: {
        rules: [{
          test: /\.ts$/,
          include: Array.from(allowedSources),
          use: [{ loader: path.join(__dirname, "typescript-loader.cjs") }],
        }],
      },
      optimization: {
        minimize: false,
        moduleIds: "deterministic",
        chunkIds: "deterministic",
        runtimeChunk: false,
        splitChunks: false,
      },
      performance: false,
      stats: "errors-warnings",
    });
    compiler.run((error, stats) => {
      compiler.close((closeError) => {
        if (error || closeError) {
          reject(error || closeError);
          return;
        }
        if (!stats || stats.hasErrors() || stats.hasWarnings()) {
          reject(new Error(stats?.toString({ all: false, errors: true, warnings: true }) || "Webpack returned no result"));
          return;
        }
        try {
          const assets = stats.compilation.getAssets().map((asset) => asset.name);
          if (assets.length !== 1 || assets[0] !== "viewer.js") {
            throw new Error(`The offline viewer must produce one fixed script; received ${assets.join(", ")}`);
          }
          const resources = new Set();
          const inspect = (modules) => {
            for (const module of modules) {
              if (module.constructor?.name === "ExternalModule") {
                throw new Error("External runtime modules are not allowed in the offline viewer");
              }
              if (module.resource) {
                const resource = path.resolve(module.resource.split("?")[0]);
                if (!allowedSources.has(resource) && !resource.startsWith(threeRoot)) {
                  throw new Error(`Unexpected offline viewer import: ${relative(resource)}`);
                }
                resources.add(resource);
              }
              if (module.modules) inspect(module.modules);
            }
          };
          inspect(stats.compilation.modules);
          resolve(Array.from(resources));
        } catch (inspectionError) {
          reject(inspectionError);
        }
      });
    });
  });
}

async function main() {
  const ts = loadBuildDependency("typescript");
  const webpack = loadBuildDependency("next/dist/compiled/webpack/webpack").webpack;
  const { minify } = loadBuildDependency("next/dist/compiled/terser");
  if (typeof webpack !== "function" || typeof minify !== "function") {
    throw new Error("The installed Next build tools have an incompatible API");
  }
  const sourceFiles = typecheck(ts);
  const modelPath = path.join(destination, "nimmy-purple-ai.glb");
  const posterPath = path.join(destination, "nimmy-purple-ai-poster.webp");
  if (!fs.existsSync(modelPath) || !fs.existsSync(posterPath)) {
    throw new Error("The optimized nimmy-purple-ai.glb and nimmy-purple-ai-poster.webp must exist in the Android companion asset directory first");
  }
  // Use the production validator, so a model accepted by the bundler has the
  // same embedded-resource and decoder requirements as the live renderer.
  const { validateEmbeddedGlb } = await import(pathToFileURL(runtimePath).href);
  const model = fs.readFileSync(modelPath);
  validateEmbeddedGlb(model.buffer.slice(model.byteOffset, model.byteOffset + model.byteLength));
  const poster = fs.readFileSync(posterPath);
  if (poster.length < 12 || poster.toString("ascii", 0, 4) !== "RIFF" || poster.toString("ascii", 8, 12) !== "WEBP") {
    throw new Error("The companion poster is not a WebP file");
  }

  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "nimmy-companion-build-"));
  try {
    const resources = await compile(webpack, temporary);
    const minimized = await minify(fs.readFileSync(path.join(temporary, "viewer.js"), "utf8"), {
      ecma: 2020,
      module: false,
      compress: { passes: 2 },
      mangle: true,
      format: { comments: false, ascii_only: true },
    });
    if (!minimized.code) throw new Error("The viewer bundle is empty");
    if (/\beval\s*\(|\bnew\s+Function\s*\(|\bimport\s*\(/.test(minimized.code)) {
      throw new Error("The offline viewer may not evaluate code or load dynamic script chunks");
    }
    const threeLicense = fs.readFileSync(path.join(dependencies, "three/LICENSE"), "utf8").trim();
    const webpackLicensePath = path.join(dependencies, "next/dist/compiled/webpack/LICENSE");
    const webpackLicense = fs.readFileSync(webpackLicensePath, "utf8").trim();
    const notices = `THREE.JS — MIT LICENSE\n\n${threeLicense}\n\nWEBPACK RUNTIME — MIT LICENSE\n\n${webpackLicense}\n`;
    const javascript = `/*! Nimmy offline purple companion.\n${notices.replace(/\*\//g, "* /")}*/\n${minimized.code}\n`;
    const template = fs.readFileSync(path.join(__dirname, "index.html"), "utf8");
    const styles = [...template.matchAll(/<style>([\s\S]*?)<\/style>/g)];
    if (styles.length !== 1 || (template.match(/__STYLE_POLICY__/g) || []).length !== 1) {
      throw new Error("The viewer HTML must have one hashed stylesheet and one CSP placeholder");
    }
    const styleHash = crypto.createHash("sha256").update(styles[0][1]).digest("base64");
    const html = template.replace("__STYLE_POLICY__", `'sha256-${styleHash}'`);
    const output = new Map([
      ["viewer.js", Buffer.from(javascript)],
      ["index.html", Buffer.from(html)],
      ["THIRD_PARTY_NOTICES.txt", Buffer.from(notices)],
    ]);
    const inputFiles = new Set([
      ...resources,
      ...sourceFiles,
      __filename,
      path.join(__dirname, "typescript-loader.cjs"),
      path.join(__dirname, "index.html"),
      path.join(root, "apps/web/package.json"),
      path.join(root, "apps/web/package-lock.json"),
      path.join(dependencies, "three/LICENSE"),
      webpackLicensePath,
      modelPath,
      posterPath,
    ]);
    const readPackage = (file) => JSON.parse(fs.readFileSync(file, "utf8")).version;
    const provenance = {
      schema_version: 1,
      generator: "packages/companion-viewer/build.cjs",
      runtime_source: relative(runtimePath),
      tools: {
        next: readPackage(path.join(dependencies, "next/package.json")),
        webpack: webpack.version,
        typescript: ts.version,
        three: readPackage(path.join(dependencies, "three/package.json")),
      },
      origin: "https://nimmy-companion.local",
      served_files: ["index.html", "viewer.js", "nimmy-purple-ai.glb", "nimmy-purple-ai-poster.webp"],
      initial_active: false,
      status_limit_bytes: 256,
      inputs: Object.fromEntries(Array.from(inputFiles).sort().map((file) => [relative(file), digestFile(file)])),
      outputs: Object.fromEntries(Array.from(output).map(([name, bytes]) => [name, { sha256: sha256(bytes), bytes: bytes.length }])),
    };
    output.set("viewer-build.json", Buffer.from(JSON.stringify(provenance, null, 2) + "\n"));

    const mismatches = [];
    for (const [name, bytes] of output) {
      const file = path.join(destination, name);
      if (checkOnly) {
        if (!fs.existsSync(file) || !fs.readFileSync(file).equals(bytes)) mismatches.push(name);
      } else {
        fs.writeFileSync(file, bytes);
      }
    }
    if (mismatches.length) {
      throw new Error(`Generated companion files differ from their sources: ${mismatches.join(", ")}. Run node packages/companion-viewer/build.cjs and commit the reviewed output.`);
    }
    console.log(`${checkOnly ? "PASS" : "BUILT"}: offline companion ${checkOnly ? "files match the current sources" : "bundle and provenance"}; ${resources.length} source modules, no external modules or dynamic chunks.`);
    for (const [name, bytes] of output) console.log(`${name}: ${bytes.length} bytes; sha256 ${sha256(bytes)}`);
  } finally {
    fs.rmSync(temporary, { recursive: true, force: true });
  }
}

main().catch((error) => {
  console.error(`FAIL: ${error.message}`);
  process.exitCode = 1;
});
