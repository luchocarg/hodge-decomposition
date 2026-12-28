#!/usr/bin/env node
/**
 * End-to-end WASI Reactor smoke test for Engine.wasm (0.2.0.0 ABI) via `sdk/hodge-wasm.js`.
 *
 * Usage:
 *   node scripts/wasm-smoke-test.mjs [path/to/Engine.wasm]
 *
 * Verifies the real `HodgeEngine` SDK wrapper (`init`, `decompose`, `hodgeRank`,
 * `decomposeCsv`, `hodgeRankCsv`) directly against the compiled WASI reactor,
 * enforcing the Host Memory Ownership Protocol from docs/typst/chapters/06_api_and_wasm.typ.
 */

import assert from "node:assert/strict";
import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { WASI } from "node:wasi";
import { HodgeEngine } from "../sdk/hodge-wasm.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");
const wasmPath = process.argv[2]
  ? path.resolve(process.argv[2])
  : path.join(repoRoot, "Engine.wasm");

async function readExample(relPath) {
  return fs.readFile(path.join(repoRoot, relPath), "utf8");
}

async function main() {
  const wasmBytes = await fs.readFile(wasmPath);
  const wasi = new WASI({
    version: "preview1",
    args: ["Engine.wasm"],
    env: {},
  });

  const engine = new HodgeEngine();
  assert.equal(engine.isReady, false);
  await engine.init(wasmBytes, wasi);
  assert.equal(engine.isReady, true);
  // Idempotent init should return immediately without re-instantiating
  await engine.init(wasmBytes, wasi);

  // 1. Condorcet 3-cycle decomposition (JSON object)
  const triReq = JSON.parse(await readExample("examples/condorcet_triangle.json"));
  const triRes = engine.decompose(triReq);
  assert.equal(triRes.ok, true);
  assert.equal(triRes.result.isConservative, false);
  assert.equal(triRes.result.diagnostics.triangleCount, 1);
  assert.equal("labels" in triRes.result, false, "Numeric decompose should omit labels");
  assert.ok(Math.abs(triRes.result.energy.curlRatio - 1.0) < 1e-9);
  console.log("[OK] SDK decompose: examples/condorcet_triangle.json (curlRatio=1.0)");

  // 2. Chordless 4-cycle decomposition (JSON object)
  const c4Req = JSON.parse(await readExample("examples/harmonic_4cycle.json"));
  const c4Res = engine.decompose(c4Req);
  assert.equal(c4Res.ok, true);
  assert.equal(c4Res.result.diagnostics.triangleCount, 0);
  assert.ok(Math.abs(c4Res.result.energy.harmonicRatio - 1.0) < 1e-9);
  console.log("[OK] SDK decompose: examples/harmonic_4cycle.json (harmonicRatio=1.0)");

  // 3. HodgeRank tournament (JSON object)
  const hrReq = JSON.parse(await readExample("examples/hodgerank_tournament.json"));
  const hrRes = engine.hodgeRank(hrReq);
  assert.equal(hrRes.ok, true);
  assert.equal(hrRes.result.ranking[0].item, 1);
  assert.equal(hrRes.result.metrics.isConnected, true);
  assert.equal("labels" in hrRes.result, false, "Numeric hodgeRank should omit labels");
  assert.deepEqual(hrRes.result.topInconsistentTriangles[0].nodes, [1, 2, 3]);
  console.log(
    "[OK] SDK hodgeRank: examples/hodgerank_tournament.json (R^2=" +
      hrRes.result.metrics.globalConsistency.toFixed(4) +
      ")"
  );

  // 4. Real-world HodgeRank JSON: FIFA World Cup 2022 Group E
  const wcJsonReq = JSON.parse(await readExample("examples/wc2022_group_e.json"));
  const wcJsonRes = engine.hodgeRank(wcJsonReq);
  assert.equal(wcJsonRes.ok, true);
  assert.equal(wcJsonRes.result.ranking.length, 4);
  assert.ok(Math.abs(wcJsonRes.result.metrics.globalConsistency - 25.5 / 56.0) < 1e-9);
  console.log(
    "[OK] SDK hodgeRank: examples/wc2022_group_e.json (R^2=" +
      wcJsonRes.result.metrics.globalConsistency.toFixed(4) +
      ")"
  );

  // 5. End-to-end labeled CSV -> WASM via SDK hodgeRankCsv (WC 2022 Goal Diff)
  const wcCsv = await readExample("examples/wc2022_group_e.csv");
  const wcCsvRes = engine.hodgeRankCsv(wcCsv);
  assert.equal(wcCsvRes.ok, true);
  assert.equal(wcCsvRes.result.labels[wcCsvRes.result.ranking[0].item], "Spain");
  assert.deepEqual(
    wcCsvRes.result.topInconsistentTriangles[0].nodes.map((id) => wcCsvRes.result.labels[id]),
    ["Costa Rica", "Japan", "Spain"]
  );
  assert.deepEqual(wcCsvRes.result.decomposition.labels, wcCsvRes.result.labels);
  assert.ok(Math.abs(wcCsvRes.result.metrics.globalConsistency - 25.5 / 56.0) < 1e-9);
  assert.ok(Math.abs(wcCsvRes.result.metrics.localInconsistency - 30.5 / 56.0) < 1e-9);
  console.log("[OK] SDK hodgeRankCsv: examples/wc2022_group_e.csv (Spain #1, R^2=45.54%)");

  // 6. End-to-end labeled CSV -> WASM via SDK hodgeRankCsv (WC 2022 WDL contrast)
  const wcWdlCsv = await readExample("examples/wc2022_group_e_wdl.csv");
  const wcWdlRes = engine.hodgeRankCsv(wcWdlCsv);
  assert.equal(wcWdlRes.ok, true);
  assert.equal(wcWdlRes.result.labels[wcWdlRes.result.ranking[0].item], "Japan");
  assert.ok(Math.abs(Math.abs(wcWdlRes.result.topInconsistentTriangles[0].flowCurl) - 3.0) < 1e-9);
  console.log("[OK] SDK hodgeRankCsv: examples/wc2022_group_e_wdl.csv (Japan #1, |flowCurl|=3)");

  // 7. End-to-end labeled TSV -> WASM via SDK decomposeCsv
  const labeledTsv = "from\tto\tflow\nAlpha\tBeta\t4.0\nBeta\tGamma\t4.0\nGamma\tAlpha\t4.0\n";
  const decompCsvRes = engine.decomposeCsv(labeledTsv);
  assert.equal(decompCsvRes.ok, true);
  assert.deepEqual(decompCsvRes.result.labels, { 1: "Alpha", 2: "Beta", 3: "Gamma" });
  assert.equal(decompCsvRes.result.diagnostics.triangleCount, 1);
  assert.ok(Math.abs(decompCsvRes.result.energy.curlRatio - 1.0) < 1e-9);
  console.log("[OK] SDK decomposeCsv: labeled TSV 3-cycle (curlRatio=1.0, labels attached)");

  // 8. Error envelope safety (raw malformed JSON, CSV parse error, WASM semantic validation error)
  const rawErrRes = engine.decompose('{"nodes": "bad\\"\\\\');
  assert.equal(rawErrRes.ok, false);
  assert.equal(rawErrRes.error.code, "JSON_DECODE_ERROR");

  const csvParseErrRes = engine.hodgeRankCsv("Japan,Spain,notanumber\n");
  assert.equal(csvParseErrRes.ok, false);
  assert.equal(csvParseErrRes.error.code, "JSON_DECODE_ERROR");

  const selfCompErrRes = engine.hodgeRankCsv("Japan,Japan,1.0\n");
  assert.equal(selfCompErrRes.ok, false);
  assert.equal(selfCompErrRes.error.code, "SELF_COMPARISON");
  console.log("[OK] SDK error envelopes: malformed JSON, CSV parse error, and SELF_COMPARISON");

  console.log("All SDK + WASM WASI reactor smoke tests passed.");
}

main().catch((err) => {
  console.error("WASM smoke test failed:", err);
  process.exit(1);
});
