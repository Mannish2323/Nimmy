#!/usr/bin/env node
// Decode the user-supplied GLB for Blender without changing mesh attributes.
// Uses the exact Meshopt decoder supplied by the web app's locked Three.js.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { MeshoptDecoder } from '../../apps/web/node_modules/three/examples/jsm/libs/meshopt_decoder.module.js';

const [inputPath, outputPath] = process.argv.slice(2);
if (!inputPath || !outputPath) throw new Error('Usage: node decode_meshopt.mjs input.glb output.glb');
const source = fs.readFileSync(inputPath);
if (source.toString('ascii', 0, 4) !== 'glTF' || source.readUInt32LE(4) !== 2 || source.readUInt32LE(8) !== source.length) {
  throw new Error('Expected an intact glTF 2.0 binary');
}
let gltf;
let binary;
for (let offset = 12; offset + 8 <= source.length;) {
  const length = source.readUInt32LE(offset);
  const type = source.readUInt32LE(offset + 4);
  offset += 8;
  if (offset + length > source.length) throw new Error('Truncated GLB chunk');
  if (type === 0x4e4f534a) gltf = JSON.parse(source.subarray(offset, offset + length).toString('utf8'));
  if (type === 0x004e4942) binary = source.subarray(offset, offset + length);
  offset += length;
}
if (!gltf || !binary) throw new Error('Expected JSON and embedded binary chunks');
if ((gltf.images ?? []).some(image => image.uri) || (gltf.buffers ?? []).some(buffer => buffer.uri)) {
  throw new Error('External resources are outside this import contract');
}
await MeshoptDecoder.ready;
const pieces = [];
let byteOffset = 0;
let decodedViews = 0;
for (const view of gltf.bufferViews ?? []) {
  const compression = view.extensions?.EXT_meshopt_compression;
  let data;
  if (compression) {
    if (compression.buffer !== 0) throw new Error('Expected compressed data in embedded buffer 0');
    const expected = compression.count * compression.byteStride;
    if (!Number.isSafeInteger(expected) || expected !== view.byteLength || expected > 256 * 1024 * 1024) {
      throw new Error('Unexpected decoded buffer size');
    }
    const start = compression.byteOffset ?? 0;
    if (start < 0 || start + compression.byteLength > binary.length) throw new Error('Compressed view out of bounds');
    data = Buffer.alloc(expected);
    MeshoptDecoder.decodeGltfBuffer(data, compression.count, compression.byteStride,
      binary.subarray(start, start + compression.byteLength), compression.mode, compression.filter ?? 'NONE');
    delete view.extensions.EXT_meshopt_compression;
    if (!Object.keys(view.extensions).length) delete view.extensions;
    decodedViews++;
  } else {
    if (view.buffer !== 0) throw new Error('Unsupported external/fallback buffer');
    const start = view.byteOffset ?? 0;
    if (start < 0 || start + view.byteLength > binary.length) throw new Error('Buffer view out of bounds');
    data = Buffer.from(binary.subarray(start, start + view.byteLength));
  }
  view.buffer = 0;
  view.byteOffset = byteOffset;
  pieces.push(data);
  byteOffset += data.length;
  const padding = (4 - byteOffset % 4) % 4;
  if (padding) { pieces.push(Buffer.alloc(padding)); byteOffset += padding; }
}
gltf.buffers = [{ byteLength: byteOffset }];
for (const field of ['extensionsUsed', 'extensionsRequired']) {
  gltf[field] = (gltf[field] ?? []).filter(name => name !== 'EXT_meshopt_compression');
  if (!gltf[field].length) delete gltf[field];
}
let json = Buffer.from(JSON.stringify(gltf));
json = Buffer.concat([json, Buffer.alloc((4 - json.length % 4) % 4, 0x20)]);
const bin = Buffer.concat(pieces);
const header = Buffer.alloc(12);
header.write('glTF'); header.writeUInt32LE(2, 4); header.writeUInt32LE(12 + 8 + json.length + 8 + bin.length, 8);
const chunk = (bytes, type) => {
  const h = Buffer.alloc(8); h.writeUInt32LE(bytes.length); h.writeUInt32LE(type, 4);
  return Buffer.concat([h, bytes]);
};
const output = Buffer.concat([header, chunk(json, 0x4e4f534a), chunk(bin, 0x004e4942)]);
fs.mkdirSync(path.dirname(outputPath), { recursive: true });
fs.writeFileSync(outputPath, output);
const sha256 = data => crypto.createHash('sha256').update(data).digest('hex');
console.log(JSON.stringify({ input: path.basename(inputPath), inputBytes: source.length, inputSha256: sha256(source), output: path.basename(outputPath), outputBytes: output.length, outputSha256: sha256(output), decodedViews, remainingRequiredExtensions: gltf.extensionsRequired ?? [] }, null, 2));
