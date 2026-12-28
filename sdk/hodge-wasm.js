/**
 * Framework-agnostic ES module wrapper for the Hodge-Decomposition & HodgeRank
 * GHC/WASI Reactor (`Engine.wasm`, ABI 0.2.0.0).
 *
 * Works in browsers (with `@bjorn3/browser_wasi_shim`) and Node.js (with `node:wasi`).
 * Enforces the exact Host Memory Ownership Protocol from docs/typst/chapters/06_api_and_wasm.typ:
 *   - UTF-8 NUL-terminated input allocated via `malloc` and released via `free`
 *   - `Uint8Array` views over `exports.memory.buffer` recreated AFTER every WASM call
 *   - Haskell output pointer released exactly once via `free_haskell_string`
 */

import {
  parseDelimitedTable,
  toDecompositionRequest,
  toHodgeRankRequest,
} from "./csv-parser.js";

/** @typedef {import("./hodge-wasm.d.ts").ApiResponse<import("./hodge-wasm.d.ts").DecompositionResult>} DecompositionApiResponse */
/** @typedef {import("./hodge-wasm.d.ts").ApiResponse<import("./hodge-wasm.d.ts").HodgeRankResult>} HodgeRankApiResponse */
/** @typedef {import("./hodge-wasm.d.ts").CsvOptions} CsvOptions */
/** @typedef {import("./hodge-wasm.d.ts").DecompositionRequest} DecompositionRequest */
/** @typedef {import("./hodge-wasm.d.ts").HodgeRankRequest} HodgeRankRequest */
/** @typedef {import("./hodge-wasm.d.ts").WasiPreview1Like} WasiPreview1Like */

/**
 * @typedef {{
 *   memory: WebAssembly.Memory;
 *   malloc: (size: number) => number;
 *   free: (ptr: number) => void;
 *   hs_init: (argc: number, argv: number) => void;
 *   run_decomposition: (ptr: number) => number;
 *   run_hodgerank: (ptr: number) => number;
 *   free_haskell_string: (ptr: number) => void;
 * }} HodgeWasmExports
 */

const encoder = new TextEncoder();
const decoder = new TextDecoder("utf-8", { fatal: true });

const REQUIRED_EXPORTS = [
  "memory",
  "malloc",
  "free",
  "hs_init",
  "run_decomposition",
  "run_hodgerank",
  "free_haskell_string",
];

/**
 * @param {WebAssembly.Memory} memory
 * @param {number} ptr
 * @returns {string}
 */
function readCString(memory, ptr) {
  const bytes = new Uint8Array(memory.buffer);
  let end = ptr;
  while (end < bytes.length && bytes[end] !== 0) {
    end++;
  }
  return decoder.decode(bytes.subarray(ptr, end));
}

export class HodgeEngine {
  constructor() {
    /** @type {WebAssembly.Instance | null} */
    this._instance = null;
    /** @type {HodgeWasmExports | null} */
    this._exports = null;
    this._initialized = false;
  }

  get isReady() {
    return this._initialized;
  }

  /**
   * Initializes the WASI reactor from a URL, Response, ArrayBuffer, Uint8Array,
   * or pre-compiled WebAssembly.Module.
   *
   * @param {string | URL | Response | ArrayBuffer | Uint8Array | WebAssembly.Module} wasmSource
   * @param {WasiPreview1Like} wasi
   * @returns {Promise<this>}
   */
  async init(wasmSource, wasi) {
    if (this._initialized) return this;
    if (!wasi || !wasi.wasiImport || typeof wasi.initialize !== "function") {
      throw new Error(
        "A WASI preview1 shim instance with `wasiImport` and `initialize(instance)` is required."
      );
    }

    /** @type {WebAssembly.Module} */
    let module;
    if (wasmSource instanceof WebAssembly.Module) {
      module = wasmSource;
    } else if (typeof wasmSource === "string" || wasmSource instanceof URL) {
      const response = await fetch(wasmSource);
      if (!response.ok) {
        throw new Error(`Failed to fetch Engine.wasm (${response.status} ${response.statusText})`);
      }
      module = await WebAssembly.compile(await response.arrayBuffer());
    } else if (typeof Response !== "undefined" && wasmSource instanceof Response) {
      if (!wasmSource.ok) {
        throw new Error(`Failed to fetch Engine.wasm (${wasmSource.status} ${wasmSource.statusText})`);
      }
      module = await WebAssembly.compile(await wasmSource.arrayBuffer());
    } else {
      module = await WebAssembly.compile(/** @type {BufferSource} */ (wasmSource));
    }

    const instance = await WebAssembly.instantiate(module, {
      wasi_snapshot_preview1: wasi.wasiImport,
    });

    wasi.initialize(instance);

    const rawExports = instance.exports;
    for (const sym of REQUIRED_EXPORTS) {
      if (!(sym in rawExports)) {
        throw new Error(`Engine.wasm is missing required export: '${sym}'`);
      }
    }

    const exports = /** @type {HodgeWasmExports} */ (/** @type {unknown} */ (rawExports));
    exports.hs_init(0, 0);
    this._instance = instance;
    this._exports = exports;
    this._initialized = true;
    return this;
  }

  /**
   * Invokes a raw JSON WASM endpoint (`run_decomposition` or `run_hodgerank`).
   * Calls are synchronous and serialized on the JS main thread.
   *
   * @param {"run_decomposition" | "run_hodgerank"} fnName
   * @param {string | object} payload
   * @returns {any}
   */
  _callEndpoint(fnName, payload) {
    if (!this._initialized || !this._exports) {
      throw new Error("HodgeEngine is not initialized. Call `await engine.init(...)` first.");
    }
    const exports = this._exports;
    const jsonInput = typeof payload === "string" ? payload : JSON.stringify(payload);
    const encoded = encoder.encode(jsonInput);
    const inPtr = exports.malloc(encoded.length + 1);
    if (inPtr === 0) {
      throw new Error("WASM malloc returned null pointer.");
    }

    let outPtr = 0;
    try {
      const inView = new Uint8Array(exports.memory.buffer, inPtr, encoded.length + 1);
      inView.set(encoded);
      inView[encoded.length] = 0;

      outPtr = exports[fnName](inPtr);
      if (outPtr === 0) {
        throw new Error(`WASM export '${fnName}' returned null pointer.`);
      }

      // Recreate view over exports.memory.buffer after WASM call (linear memory may grow).
      const rawJson = readCString(exports.memory, outPtr);
      return JSON.parse(rawJson);
    } finally {
      if (outPtr !== 0) {
        exports.free_haskell_string(outPtr);
      }
      exports.free(inPtr);
    }
  }

  /**
   * Runs three-term combinatorial Hodge decomposition (`run_decomposition`).
   *
   * @param {DecompositionRequest | string} request
   * @returns {DecompositionApiResponse}
   */
  decompose(request) {
    return this._callEndpoint("run_decomposition", request);
  }

  /**
   * Runs HodgeRank pairwise statistical ranking (`run_hodgerank`).
   *
   * @param {HodgeRankRequest | string} request
   * @returns {HodgeRankApiResponse}
   */
  hodgeRank(request) {
    return this._callEndpoint("run_hodgerank", request);
  }

  /**
   * Parses labeled CSV/TSV edge flows (`from,to,flow[,weight]`), executes
   * `run_decomposition`, and attaches `result.labels` mapping numeric IDs back
   * to their original string labels.
   *
   * @param {string} csvText
   * @param {CsvOptions} [options={}]
   * @returns {DecompositionApiResponse}
   */
  decomposeCsv(csvText, options = {}) {
    const parsed = parseDelimitedTable(csvText, options.delimiter ?? null);
    if (!parsed.ok) {
      return { ok: false, error: parsed.error };
    }
    const req = toDecompositionRequest(parsed, options);
    const res = this.decompose(req);
    if (res.ok && res.result) {
      res.result.labels = parsed.idToLabel;
    }
    return res;
  }

  /**
   * Parses labeled CSV/TSV pairwise comparisons (`from,to,score[,weight]`),
   * executes `run_hodgerank`, and attaches `result.labels` + `result.decomposition.labels`.
   *
   * @param {string} csvText
   * @param {CsvOptions} [options={}]
   * @returns {HodgeRankApiResponse}
   */
  hodgeRankCsv(csvText, options = {}) {
    const parsed = parseDelimitedTable(csvText, options.delimiter ?? null);
    if (!parsed.ok) {
      return { ok: false, error: parsed.error };
    }
    const req = toHodgeRankRequest(parsed, options);
    const res = this.hodgeRank(req);
    if (res.ok && res.result) {
      res.result.labels = parsed.idToLabel;
      if (res.result.decomposition) {
        res.result.decomposition.labels = parsed.idToLabel;
      }
    }
    return res;
  }
}

export { parseDelimitedTable, toDecompositionRequest, toHodgeRankRequest };
