/**
 * Type-level contract check validating `sdk/hodge-wasm.d.ts` against `sdk/hodge-wasm.js`
 * and `sdk/csv-parser.js` via `tsc --noEmit -p sdk/tsconfig.json`.
 */

import {
  HodgeEngine,
  parseDelimitedTable,
  toDecompositionRequest,
  toHodgeRankRequest,
  type ApiResponse,
  type CsvOptions,
  type DecompositionRequest,
  type DecompositionResult,
  type HodgeRankRequest,
  type HodgeRankResult,
  type ParsedDelimitedResult,
  type WasiPreview1Like,
} from "../sdk/hodge-wasm.js";

async function verifyContracts(wasi: WasiPreview1Like, wasmBytes: Uint8Array): Promise<void> {
  const engine = new HodgeEngine();
  const readyBefore: boolean = engine.isReady;
  void readyBefore;

  await engine.init(wasmBytes, wasi);

  const parsed: ParsedDelimitedResult = parseDelimitedTable("A,B,1.0,2.0\n", ",");
  if (parsed.ok) {
    const decompReq: DecompositionRequest = toDecompositionRequest(parsed, {
      tolerance: 1e-10,
      maxIterations: 500,
    });
    const hrReq: HodgeRankRequest = toHodgeRankRequest(parsed, { tolerance: 1e-10 });

    const decompRes: ApiResponse<DecompositionResult> = engine.decompose(decompReq);
    if (decompRes.ok) {
      const ratio: number = decompRes.result.energy.curlRatio;
      const labels: Record<string, string> | undefined = decompRes.result.labels;
      void ratio;
      void labels;
    }

    const hrRes: ApiResponse<HodgeRankResult> = engine.hodgeRank(hrReq);
    if (hrRes.ok) {
      const r2: number = hrRes.result.metrics.globalConsistency;
      const topNodes: [number, number, number] | undefined =
        hrRes.result.topInconsistentTriangles[0]?.nodes;
      void r2;
      void topNodes;
    }
  } else {
    const errCode: string = parsed.error.code;
    void errCode;
  }

  const csvOpts: CsvOptions = { delimiter: "\t", tolerance: 1e-9, maxIterations: 1000 };
  const csvDecomp: ApiResponse<DecompositionResult> = engine.decomposeCsv("A\tB\t1\n", csvOpts);
  const csvRank: ApiResponse<HodgeRankResult> = engine.hodgeRankCsv("A\tB\t1\n", csvOpts);
  void csvDecomp;
  void csvRank;
}

void verifyContracts;
