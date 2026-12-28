export type ErrorCode =
  | "JSON_DECODE_ERROR"
  | "EMPTY_GRAPH"
  | "DUPLICATE_NODE_ID"
  | "DUPLICATE_EDGE_ID"
  | "UNKNOWN_ENDPOINT"
  | "NON_FINITE_FLOW"
  | "INVALID_WEIGHT"
  | "SELF_COMPARISON"
  | "INVALID_SOLVER_CONFIG";

export interface ApiError {
  code: ErrorCode | string;
  message: string;
}

export type ApiResponse<T> =
  | { ok: true; result: T }
  | { ok: false; error: ApiError };

export interface SolverOptions {
  tolerance?: number;
  maxIterations?: number;
}

export interface CsvOptions extends SolverOptions {
  delimiter?: "," | "\t" | null;
}

export interface EdgeInput {
  id: number;
  from: number;
  to: number;
  flow: number;
  weight?: number;
}

export interface DecompositionRequest extends SolverOptions {
  nodes: number[];
  edges: EdgeInput[];
}

export interface NodeResult {
  id: number;
  divergence: number;
  potential: number;
  component: number;
}

export interface EdgeResult {
  id: number;
  from: number;
  to: number;
  flow: number;
  weight: number;
  gradient: number;
  curl: number;
  harmonic: number;
}

export interface TriangleResult {
  nodes: [number, number, number];
  curlPotential: number;
  flowCurl: number;
}

export interface EnergyBreakdown {
  total: number;
  gradient: number;
  curl: number;
  harmonic: number;
  gradientRatio: number;
  curlRatio: number;
  harmonicRatio: number;
}

export interface SolverDiagnostics {
  iterations: number;
  converged: boolean;
  residualInf: number;
  residualL2: number;
}

export interface DecompositionDiagnostics {
  connectedComponents: number;
  triangleCount: number;
  potentialSolver: SolverDiagnostics;
  curlSolver: SolverDiagnostics;
  orthogonalityError: number;
}

export interface DecompositionResult {
  nodes: NodeResult[];
  edges: EdgeResult[];
  triangles: TriangleResult[];
  energy: EnergyBreakdown;
  isConservative: boolean;
  diagnostics: DecompositionDiagnostics;
  labels?: Record<string, string>;
}

export interface ComparisonInput {
  from: number;
  to: number;
  score: number;
  weight?: number;
}

export interface HodgeRankRequest extends SolverOptions {
  items?: number[];
  comparisons: ComparisonInput[];
}

export interface RankingEntry {
  rank: number;
  item: number;
  score: number;
  component: number;
}

export interface HodgeRankMetrics {
  globalConsistency: number;
  localInconsistency: number;
  globalInconsistency: number;
  totalInconsistency: number;
  isConnected: boolean;
  connectedComponents: number;
}

export interface HodgeRankResult {
  ranking: RankingEntry[];
  metrics: HodgeRankMetrics;
  topInconsistentTriangles: TriangleResult[];
  decomposition: DecompositionResult;
  labels?: Record<string, string>;
}

export interface LabeledEdgeRow {
  from: string;
  to: string;
  value: number;
  weight: number;
}

export type ParsedDelimitedResult =
  | {
      ok: true;
      delimiter: "," | "\t";
      idToLabel: Record<number, string>;
      labelToId: Record<string, number>;
      rows: LabeledEdgeRow[];
    }
  | { ok: false; error: ApiError };

export interface WasiPreview1Like {
  wasiImport: WebAssembly.ModuleImports;
  initialize(instance: WebAssembly.Instance): void;
}

export function parseDelimitedTable(
  rawText: string,
  delimiter?: "," | "\t" | null
): ParsedDelimitedResult;

export function toHodgeRankRequest(
  dataset: Extract<ParsedDelimitedResult, { ok: true }>,
  solverOptions?: SolverOptions
): HodgeRankRequest;

export function toDecompositionRequest(
  dataset: Extract<ParsedDelimitedResult, { ok: true }>,
  solverOptions?: SolverOptions
): DecompositionRequest;

export class HodgeEngine {
  readonly isReady: boolean;

  init(
    wasmSource:
      | string
      | URL
      | Response
      | ArrayBuffer
      | Uint8Array
      | WebAssembly.Module,
    wasi: WasiPreview1Like
  ): Promise<this>;

  decompose(request: DecompositionRequest): ApiResponse<DecompositionResult>;
  hodgeRank(request: HodgeRankRequest): ApiResponse<HodgeRankResult>;
  decomposeCsv(csvText: string, options?: CsvOptions): ApiResponse<DecompositionResult>;
  hodgeRankCsv(csvText: string, options?: CsvOptions): ApiResponse<HodgeRankResult>;
}
