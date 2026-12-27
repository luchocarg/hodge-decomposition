#!/usr/bin/env node
/**
 * WASI Reactor smoke test for Engine.wasm (0.2.0.0 ABI).
 *
 * Usage:
 *   node scripts/wasm-smoke-test.mjs [path/to/Engine.wasm]
 *
 * Verifies the exact Host Memory Ownership Protocol from docs/typst/chapters/06_api_and_wasm.typ:
 *   - wasi.initialize(instance) + hs_init(0, 0)
 *   - UTF-8 NUL-terminated input via malloc / free
 *   - UTF-8 NUL-terminated output decoded after recreating Uint8Array view
 *   - Output released exactly once via free_haskell_string
 */

import assert from "node:assert/strict";
import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { WASI } from "node:wasi";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");
const wasmPath = process.argv[2]
  ? path.resolve(process.argv[2])
  : path.join(repoRoot, "Engine.wasm");

const encoder = new TextEncoder();
const decoder = new TextDecoder("utf-8", { fatal: true });

function readCString(memory, ptr) {
  const bytes = new Uint8Array(memory.buffer);
  let end = ptr;
  while (end < bytes.length && bytes[end] !== 0) {
    end++;
  }
  return decoder.decode(bytes.subarray(ptr, end));
}

function callWasmEndpoint(exports, fnName, inputStr) {
  const encoded = encoder.encode(inputStr);
  const inPtr = exports.malloc(encoded.length + 1);
  assert.notEqual(inPtr, 0, "malloc returned null pointer");

  let outPtr = 0;
  try {
    const view = new Uint8Array(exports.memory.buffer, inPtr, encoded.length + 1);
    view.set(encoded);
    view[encoded.length] = 0;

    outPtr = exports[fnName](inPtr);
    assert.notEqual(outPtr, 0, `${fnName} returned null pointer`);

    // Always recreate view over exports.memory.buffer after WASM call (memory may have grown).
    const rawJson = readCString(exports.memory, outPtr);
    return JSON.parse(rawJson);
  } finally {
    if (outPtr !== 0) {
      exports.free_haskell_string(outPtr);
    }
    exports.free(inPtr);
  }
}

async function main() {
  const wasmBytes = await fs.readFile(wasmPath);
  const wasi = new WASI({
    version: "preview1",
    args: ["Engine.wasm"],
    env: {},
  });

  const { instance } = await WebAssembly.instantiate(wasmBytes, {
    wasi_snapshot_preview1: wasi.wasiImport,
  });

  wasi.initialize(instance);
  const exports = instance.exports;

  for (const sym of [
    "memory",
    "malloc",
    "free",
    "hs_init",
    "run_decomposition",
    "run_hodgerank",
    "free_haskell_string",
  ]) {
    assert.ok(sym in exports, `Missing required WASM export: ${sym}`);
  }

  exports.hs_init(0, 0);

  // 1. Condorcet 3-cycle decomposition
  const triJson = await fs.readFile(path.join(repoRoot, "examples/condorcet_triangle.json"), "utf8");
  const triRes = callWasmEndpoint(exports, "run_decomposition", triJson);
  assert.equal(triRes.ok, true);
  assert.equal(triRes.result.isConservative, false);
  assert.equal(triRes.result.diagnostics.triangleCount, 1);
  assert.ok(Math.abs(triRes.result.energy.curlRatio - 1.0) < 1e-9);
  console.log("[OK] WASM run_decomposition: examples/condorcet_triangle.json (curlRatio=1.0)");

  // 2. Chordless 4-cycle decomposition
  const c4Json = await fs.readFile(path.join(repoRoot, "examples/harmonic_4cycle.json"), "utf8");
  const c4Res = callWasmEndpoint(exports, "run_decomposition", c4Json);
  assert.equal(c4Res.ok, true);
  assert.equal(c4Res.result.diagnostics.triangleCount, 0);
  assert.ok(Math.abs(c4Res.result.energy.harmonicRatio - 1.0) < 1e-9);
  console.log("[OK] WASM run_decomposition: examples/harmonic_4cycle.json (harmonicRatio=1.0)");

  // 3. HodgeRank tournament
  const hrJson = await fs.readFile(path.join(repoRoot, "examples/hodgerank_tournament.json"), "utf8");
  const hrRes = callWasmEndpoint(exports, "run_hodgerank", hrJson);
  assert.equal(hrRes.ok, true);
  assert.equal(hrRes.result.ranking[0].item, 1);
  assert.equal(hrRes.result.metrics.isConnected, true);
  assert.deepEqual(hrRes.result.topInconsistentTriangles[0].nodes, [1, 2, 3]);
  console.log("[OK] WASM run_hodgerank: examples/hodgerank_tournament.json (R^2=" + hrRes.result.metrics.globalConsistency.toFixed(4) + ")");

  // 4. Real-world HodgeRank: FIFA World Cup 2022 Group E
  const wcJson = await fs.readFile(path.join(repoRoot, "examples/wc2022_group_e.json"), "utf8");
  const wcRes = callWasmEndpoint(exports, "run_hodgerank", wcJson);
  assert.equal(wcRes.ok, true);
  assert.equal(wcRes.result.ranking.length, 4);
  console.log("[OK] WASM run_hodgerank: examples/wc2022_group_e.json (R^2=" + wcRes.result.metrics.globalConsistency.toFixed(4) + ")");

  // 5. Malformed JSON error envelope safety
  const errRes = callWasmEndpoint(exports, "run_decomposition", '{"nodes": "bad\\"\\\\');
  assert.equal(errRes.ok, false);
  assert.equal(errRes.error.code, "JSON_DECODE_ERROR");
  console.log("[OK] WASM error envelope: malformed JSON -> JSON_DECODE_ERROR");

  console.log("All WASM WASI reactor smoke tests passed.");
}

main().catch((err) => {
  console.error("WASM smoke test failed:", err);
  process.exit(1);
});
