# Hodge Engine JS/TS WASM Client SDK (`sdk/`)

Framework-agnostic ES module wrapper for `Engine.wasm` (`0.2.0.0` WASI Reactor ABI), intended for consumption by external web applications (e.g., a separate Vercel frontend repo) or Node.js tools.

## Files

- `package.json` — Minimal ES module manifest (`"type": "module"`, `"types"`, `"exports"`) for direct consumption from web frontends (e.g., Vercel apps via git/path dependency) without copying files manually.
- `hodge-wasm.js` — `HodgeEngine` wrapper enforcing UTF-8 NUL-terminated memory ownership, post-call `Uint8Array` view recreation, and guaranteed `free_haskell_string` cleanup.
- `hodge-wasm.d.ts` — Complete TypeScript declarations for all `0.2.0.0` request/response envelopes and labeled CSV helpers (type-checked in CI with `tsc --noEmit -p sdk/tsconfig.json` / `make sdk-typecheck`).
- `csv-parser.js` — Pure CSV/TSV parser matching `Hodge.IO.CsvParser` (strict finite decimal/scientific numeric grammar, Unicode header detection, and deterministic Unicode code-point sorted `label <-> 1..n` mapping). Parity with Haskell is verified in CI against `test/fixtures/csv-parity.json` via `make csv-parity-test` (`node scripts/csv-parity-test.mjs`).

## Browser / Vercel Usage (`@bjorn3/browser_wasi_shim`)

```js
import { WASI, File, OpenFile, ConsoleStdout } from "@bjorn3/browser_wasi_shim";
import { HodgeEngine } from "./sdk/hodge-wasm.js";

const wasi = new WASI(["Engine.wasm"], [], [
  new OpenFile(new File([])),
  ConsoleStdout.lineBuffered((msg) => console.log("[WASM]", msg)),
  ConsoleStdout.lineBuffered((msg) => console.warn("[WASM]", msg)),
]);

const engine = new HodgeEngine();
await engine.init("/Engine.wasm", wasi);

const csv = `from,to,score,weight
Japan,Germany,1,1
Spain,Costa Rica,7,1
Costa Rica,Japan,1,1
Spain,Germany,0,1
Japan,Spain,1,1
Germany,Costa Rica,2,1`;

const response = engine.hodgeRankCsv(csv);
if (response.ok) {
  const { ranking, metrics, topInconsistentTriangles, labels } = response.result;
  console.log("R^2:", metrics.globalConsistency, "Local Curl:", metrics.localInconsistency);
  console.log("Top item:", labels[ranking[0].item], ranking[0].score);
  console.log(
    "Dominant Condorcet cycle:",
    topInconsistentTriangles[0].nodes.map((id) => labels[id])
  );
}
```

## Vercel Static Header Recommendation (`vercel.json`)

```json
{
  "headers": [
    {
      "source": "/(.*)\\.wasm",
      "headers": [
        { "key": "Content-Type", "value": "application/wasm" },
        { "key": "Cache-Control", "value": "public, max-age=31536000, immutable" }
      ]
    }
  ]
}
```
