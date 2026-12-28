#!/usr/bin/env node
/**
 * Shared CSV/TSV parser parity test for `sdk/csv-parser.js`.
 *
 * Executes every fixture in `test/fixtures/csv-parity.json` (the exact same
 * fixture suite executed by `test/Hodge/IO/CsvParserSpec.hs`) and verifies
 * deterministic IDs, parsed rows, error messages, and request mappers.
 *
 * Usage:
 *   node scripts/csv-parity-test.mjs
 */

import assert from "node:assert/strict";
import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import {
  parseDelimitedTable,
  toDecompositionRequest,
  toHodgeRankRequest,
} from "../sdk/csv-parser.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");
const fixturePath = path.join(repoRoot, "test/fixtures/csv-parity.json");

async function loadInput(tc) {
  if (typeof tc.input === "string") {
    return tc.input;
  }
  if (typeof tc.inputFile === "string") {
    return fs.readFile(path.join(repoRoot, tc.inputFile), "utf8");
  }
  throw new Error(`Fixture '${tc.name}' must define 'input' or 'inputFile'.`);
}

function assertClose(actual, expected, label) {
  assert.ok(
    Math.abs(actual - expected) <= 1e-12,
    `${label}: expected ${expected}, got ${actual}`
  );
  // Ensure -0 is normalized to +0 for strict parity
  if (expected === 0) {
    assert.ok(!Object.is(actual, -0), `${label}: expected +0, got -0`);
  }
}

async function main() {
  const raw = await fs.readFile(fixturePath, "utf8");
  const suite = JSON.parse(raw);
  assert.ok(Array.isArray(suite.cases) && suite.cases.length > 0, "Parity fixture list is empty.");

  let passed = 0;

  for (const tc of suite.cases) {
    const text = await loadInput(tc);
    const actual = parseDelimitedTable(text, tc.delimiter);

    if (tc.expect.ok) {
      assert.equal(
        actual.ok,
        true,
        `[${tc.name}] expected ok=true, got error: ${JSON.stringify(actual.error)}`
      );

      // Verify idToLabel and inverse labelToId bijection
      const expectedIdToLabel = tc.expect.idToLabel;
      const actualIdToLabel = Object.fromEntries(
        Object.entries(actual.idToLabel).map(([k, v]) => [String(k), v])
      );
      assert.deepEqual(actualIdToLabel, expectedIdToLabel, `[${tc.name}] idToLabel mismatch`);

      const expectedLabelToId = Object.fromEntries(
        Object.entries(expectedIdToLabel).map(([k, v]) => [v, Number(k)])
      );
      assert.deepEqual(actual.labelToId, expectedLabelToId, `[${tc.name}] labelToId mismatch`);

      // Verify parsed rows
      assert.equal(
        actual.rows.length,
        tc.expect.rows.length,
        `[${tc.name}] row count mismatch`
      );
      for (let i = 0; i < tc.expect.rows.length; i++) {
        const expRow = tc.expect.rows[i];
        const actRow = actual.rows[i];
        assert.equal(actRow.from, expRow.from, `[${tc.name}] row[${i}].from`);
        assert.equal(actRow.to, expRow.to, `[${tc.name}] row[${i}].to`);
        assertClose(actRow.value, expRow.value, `[${tc.name}] row[${i}].value`);
        assertClose(actRow.weight, expRow.weight, `[${tc.name}] row[${i}].weight`);
      }

      // Verify SDK request converters preserve deterministic IDs & row counts
      const hrReq = toHodgeRankRequest(actual, { tolerance: 1e-9, maxIterations: 500 });
      assert.equal(hrReq.items.length, Object.keys(expectedIdToLabel).length, `[${tc.name}] hrReq.items`);
      assert.equal(hrReq.comparisons.length, tc.expect.rows.length, `[${tc.name}] hrReq.comparisons`);
      assert.equal(hrReq.tolerance, 1e-9);
      assert.equal(hrReq.maxIterations, 500);

      const decompReq = toDecompositionRequest(actual);
      assert.equal(decompReq.nodes.length, Object.keys(expectedIdToLabel).length, `[${tc.name}] decompReq.nodes`);
      assert.equal(decompReq.edges.length, tc.expect.rows.length, `[${tc.name}] decompReq.edges`);
    } else {
      assert.equal(actual.ok, false, `[${tc.name}] expected ok=false, got ok=true`);
      assert.equal(actual.error.code, "JSON_DECODE_ERROR", `[${tc.name}] error code`);
      assert.equal(
        actual.error.message,
        tc.expect.errorMessage,
        `[${tc.name}] error message mismatch`
      );
    }

    passed++;
    console.log(`  [OK] [${tc.category}] ${tc.name}`);
  }

  console.log(`All ${passed}/${suite.cases.length} JS SDK CSV parity fixtures passed.`);
}

main().catch((err) => {
  console.error("CSV parity test failed:", err);
  process.exit(1);
});
