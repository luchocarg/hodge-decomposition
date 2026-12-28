#import "../template.typ": warning, remark

= JSON API, WebAssembly ABI, and CLI <sec:api>

Version `0.2.0.0` replaces the verbose `0.1.0.0` field names (`incomingGraphNodes`, `outgoingEdgeResultRotational`, etc.) with a concise, self-consistent JSON contract shared across the WebAssembly FFI boundary (`Hodge.IO.Api`) and the native CLI (`hodge-cli`).

== Unified Response Envelope

Every call to `run_decomposition` or `run_hodgerank` returns valid UTF-8 JSON serialized via `Data.Aeson.encode` (never manual string concatenation):

```json
// Success
{ "ok": true, "result": { ... } }

// Failure (JSON decode error or semantic validation error)
{ "ok": false, "error": { "code": "EMPTY_GRAPH", "message": "Graph must contain at least one node." } }
```

=== Machine-Readable Error Codes

#table(
  columns: (30%, 70%),
  [Error Code], [Trigger Condition],
  [`JSON_DECODE_ERROR`], [Malformed JSON, missing required fields, or incompatible JSON types.],
  [`EMPTY_GRAPH`], [`nodes` (or inferred `items`) is empty.],
  [`DUPLICATE_NODE_ID`], [Repeated vertex identifier in `nodes` or `items`.],
  [`DUPLICATE_EDGE_ID`], [Repeated edge identifier in `edges`.],
  [`UNKNOWN_ENDPOINT`], [Edge `from` or `to` is not declared in `nodes` (or `items`).],
  [`NON_FINITE_FLOW`], [Any flow or comparison score is `NaN` or `Infinity`.],
  [`INVALID_WEIGHT`], [Any edge or comparison weight is `<= 0` or non-finite.],
  [`SELF_COMPARISON`], [A HodgeRank comparison has `from == to`.],
  [`INVALID_SOLVER_CONFIG`], [`tolerance <= 0`, non-finite tolerance, or `maxIterations <= 0`.],
)

== Decomposition Endpoint (`run_decomposition`)

=== Request Schema

```json
{
  "nodes": [1, 2, 3],
  "edges": [
    { "id": 1, "from": 1, "to": 2, "flow": 4.0, "weight": 1.0 },
    { "id": 2, "from": 2, "to": 3, "flow": 4.0, "weight": 1.0 },
    { "id": 3, "from": 3, "to": 1, "flow": 4.0, "weight": 1.0 }
  ],
  "tolerance": 1e-10,
  "maxIterations": 1000
}
```
Fields `weight` (default `1.0`), `tolerance` (default `1e-10`), and `maxIterations` (default `max(500, 2 * n)`) are optional.

=== Response Result Schema

```json
{
  "ok": true,
  "result": {
    "nodes": [
      { "id": 1, "divergence": 0.0, "potential": 0.0, "component": 0 }
    ],
    "edges": [
      {
        "id": 1, "from": 1, "to": 2, "flow": 4.0, "weight": 1.0,
        "gradient": 0.0, "curl": 4.0, "harmonic": 0.0
      }
    ],
    "triangles": [
      { "nodes": [1, 2, 3], "curlPotential": 4.0, "flowCurl": 12.0 }
    ],
    "energy": {
      "total": 48.0, "gradient": 0.0, "curl": 48.0, "harmonic": 0.0,
      "gradientRatio": 0.0, "curlRatio": 1.0, "harmonicRatio": 0.0
    },
    "isConservative": false,
    "diagnostics": {
      "connectedComponents": 1,
      "triangleCount": 1,
      "potentialSolver": { "iterations": 0, "converged": true, "residualInf": 0.0, "residualL2": 0.0 },
      "curlSolver": { "iterations": 1, "converged": true, "residualInf": 0.0, "residualL2": 0.0 },
      "orthogonalityError": 0.0
    }
  }
}
```

== HodgeRank Endpoint (`run_hodgerank`)

=== Request Schema

```json
{
  "items": [1, 2, 3, 4],
  "comparisons": [
    { "from": 1, "to": 2, "score": 3.0, "weight": 2.0 },
    { "from": 2, "to": 3, "score": 2.0, "weight": 1.0 },
    { "from": 3, "to": 1, "score": 1.0, "weight": 1.0 }
  ],
  "tolerance": 1e-10,
  "maxIterations": 1000
}
```
If `items` is omitted, the item universe is inferred from `comparisons`. Multiple comparisons between the same unordered pair are aggregated via @eq:hr-agg.

=== Response Result Schema

```json
{
  "ok": true,
  "result": {
    "ranking": [
      { "rank": 1, "item": 1, "score": 1.25, "component": 0 }
    ],
    "metrics": {
      "globalConsistency": 0.82,
      "localInconsistency": 0.18,
      "globalInconsistency": 0.0,
      "totalInconsistency": 0.18,
      "isConnected": true,
      "connectedComponents": 1
    },
    "topInconsistentTriangles": [
      { "nodes": [1, 2, 3], "flowCurl": 6.0, "curlPotential": 2.0 }
    ],
    "decomposition": { ... }
  }
}
```

#remark("Optional String Label Dictionary (Labeled CSV/TSV)")[
  Both `DecompositionResult` and `HodgeRankResult` support an optional `"labels"` object (`Record<string, string>`, mapping 1-based numeric IDs back to original string labels). Standard numeric JSON calls omit `"labels"` completely (`omitNothingFields = True`), preserving 100% `0.2.0.0` backward compatibility; labeled CSV/TSV pipelines (`hodge-cli --csv/--tsv` and `sdk/hodge-wasm.js` helpers) attach `"labels"` automatically using deterministic Unicode code-point sorting.
]

== WebAssembly Reactor ABI

Compiled with `-fwasm`, `exe:Engine` produces `Engine.wasm` exporting:
- `hs_init`, `malloc`, `free` — GHC/WASI runtime and linear memory management.
- `run_decomposition(const char *input_json) -> char *output_json`
- `run_hodgerank(const char *input_json) -> char *output_json`
- `free_haskell_string(char *output_json) -> void`

=== Host Memory Ownership Protocol

1. Initialize the WASI reactor and Haskell RTS once per module instance according to the exact GHC WASM release loader.
2. UTF-8 encode the input JSON with a trailing `0x00` NUL byte into linear memory allocated via `malloc`.
3. Invoke `run_decomposition(inputPtr)` or `run_hodgerank(inputPtr)` and check for a non-zero output pointer.
4. Decode the NUL-terminated UTF-8 string from linear memory before releasing it.
5. Release `outputPtr` *exactly once* with `free_haskell_string(outputPtr)` and `inputPtr` with `free(inputPtr)`.
6. Serialize calls per WASM instance (concurrent reentrancy on one instance is not guaranteed).

#warning("Avoid Pointer Misuse")[
  Never call `free` on a pointer returned by Haskell (use `free_haskell_string`), never call `free_haskell_string` twice on the same pointer, and always recreate JavaScript `Uint8Array` views after WASM linear memory growth.
]

=== Standalone JS/TS Client SDK (`sdk/`)

To simplify integration with external web frontends (such as browser apps using `@bjorn3/browser_wasi_shim`) and Node.js hosts, the repository bundles a framework-agnostic ES module SDK under `sdk/`:
- `sdk/hodge-wasm.js` & `sdk/hodge-wasm.d.ts` — `HodgeEngine` wrapper enforcing the exact Host Memory Ownership Protocol above, exposing `decompose`, `hodgeRank`, `decomposeCsv`, and `hodgeRankCsv`.
- `sdk/csv-parser.js` — zero-dependency RFC-4180 CSV/TSV parser (`parseDelimitedTable`, `toDecompositionRequest`, `toHodgeRankRequest`) matching `Hodge.IO.CsvParser` across numeric grammar, Unicode header detection, and Unicode code-point label ID assignment.

== Native Command-Line Interface (`hodge-cli`)

`hodge-cli` exposes the same pure `Hodge.IO.Api` handlers for local analysis, scripting, and Docker verification:

```sh
# JSON decomposition from file or stdin
hodge-cli decompose examples/condorcet_triangle.json
hodge-cli decompose < examples/harmonic_4cycle.json

# Text syntax (u -> v : flow [@ weight])
hodge-cli decompose --text < examples/sample.graph

# Labeled CSV / TSV decomposition or HodgeRank (attaches "labels")
hodge-cli rank --csv examples/wc2022_group_e.csv
hodge-cli rank --csv examples/wc2022_group_e_wdl.csv
hodge-cli decompose --tsv --tolerance 1e-12 < flows.tsv

# Numeric JSON pairwise HodgeRank
hodge-cli rank examples/hodgerank_tournament.json
```

Exit code is `0` when `"ok": true` and `1` when `"ok": false` (decode or validation failure).
