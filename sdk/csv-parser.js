/**
 * Zero-dependency CSV/TSV parser mirroring Haskell's `Hodge.IO.CsvParser`.
 *
 * Guarantees identical deterministic 1-based node/item IDs (sorted ascending
 * by Unicode code-point order) so browser visualizations and `hodge-cli`
 * produce matching IDs and results on any delimited table.
 */

/** @typedef {import("./hodge-wasm.d.ts").DecompositionRequest} DecompositionRequest */
/** @typedef {import("./hodge-wasm.d.ts").HodgeRankRequest} HodgeRankRequest */
/** @typedef {import("./hodge-wasm.d.ts").LabeledEdgeRow} LabeledEdgeRow */
/** @typedef {import("./hodge-wasm.d.ts").ParsedDelimitedResult} ParsedDelimitedResult */
/** @typedef {import("./hodge-wasm.d.ts").SolverOptions} SolverOptions */

const VALUE_HEADERS = new Set([
  "score",
  "flow",
  "margin",
  "diff",
  "difference",
  "value",
  "points",
  "goal_diff",
  "goaldiff",
  "goals",
  "rating",
  "y",
]);

/**
 * @param {string} line
 * @returns {"," | "\t"}
 */
function detectDelimiter(line) {
  let inQuotes = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (ch === '"') {
      inQuotes = !inQuotes;
    } else if (!inQuotes && ch === "\t") {
      return "\t";
    }
  }
  return ",";
}

/**
 * @param {string} line
 * @param {"," | "\t"} delim
 * @param {number} lineNo
 * @returns {{ ok: true, fields: string[] } | { ok: false, error: string }}
 */
function splitCsvLine(line, delim, lineNo) {
  /** @type {string[]} */
  const fields = [];
  let i = 0;
  const len = line.length;

  while (i < len) {
    while (i < len && line[i] !== delim && /\s/.test(line[i])) i++;
    if (i < len && line[i] === '"') {
      i++; // opening quote
      let val = "";
      let closed = false;
      while (i < len) {
        if (line[i] === '"') {
          if (i + 1 < len && line[i + 1] === '"') {
            val += '"';
            i += 2;
          } else {
            i++;
            closed = true;
            break;
          }
        } else {
          val += line[i];
          i++;
        }
      }
      if (!closed) {
        return { ok: false, error: `Line ${lineNo}: unterminated quoted field.` };
      }
      while (i < len && line[i] !== delim && /\s/.test(line[i])) i++;
      if (i < len && line[i] !== delim) {
        return { ok: false, error: `Line ${lineNo}: unexpected character after quoted field.` };
      }
      fields.push(val);
      if (i < len && line[i] === delim) {
        i++;
        if (i === len) fields.push("");
      }
    } else {
      const start = i;
      while (i < len && line[i] !== delim) i++;
      fields.push(line.slice(start, i).trim());
      if (i < len && line[i] === delim) {
        i++;
        if (i === len) fields.push("");
      }
    }
  }

  return { ok: true, fields };
}

const STRICT_FINITE_NUMBER_RE = /^[+-]?(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?$/;

/**
 * @param {string} raw
 * @returns {number | null}
 */
function parseStrictFiniteDouble(raw) {
  const trimmed = raw.trim();
  if (!STRICT_FINITE_NUMBER_RE.test(trimmed)) return null;
  const value = Number(trimmed);
  if (!Number.isFinite(value)) return null;
  return value === 0 ? 0 : value;
}

/**
 * @param {string} a
 * @param {string} b
 * @returns {number}
 */
function compareCodePoints(a, b) {
  let i = 0;
  let j = 0;
  while (i < a.length && j < b.length) {
    const cpA = a.codePointAt(i) ?? 0;
    const cpB = b.codePointAt(j) ?? 0;
    if (cpA !== cpB) return cpA < cpB ? -1 : 1;
    i += cpA > 0xffff ? 2 : 1;
    j += cpB > 0xffff ? 2 : 1;
  }
  return a.length - b.length;
}

/**
 * @param {string} s
 * @returns {boolean}
 */
function isHeaderToken(s) {
  const t = s.trim().toLowerCase();
  return t.length > 0 && /^[\p{L}_\- ]+$/u.test(t);
}

/**
 * @param {string[]} fields
 * @returns {boolean}
 */
function isHeaderRow(fields) {
  if (fields.length === 3) {
    return (
      isHeaderToken(fields[0]) &&
      isHeaderToken(fields[1]) &&
      VALUE_HEADERS.has(fields[2].trim().toLowerCase())
    );
  }
  if (fields.length === 4) {
    return (
      isHeaderToken(fields[0]) &&
      isHeaderToken(fields[1]) &&
      VALUE_HEADERS.has(fields[2].trim().toLowerCase()) &&
      isHeaderToken(fields[3])
    );
  }
  return false;
}

/**
 * Parses a CSV or TSV string into a deterministic labeled dataset.
 *
 * @param {string} rawText
 * @param {"," | "\t" | null} [delimiter=null]
 * @returns {ParsedDelimitedResult}
 */
export function parseDelimitedTable(rawText, delimiter = null) {
  const rawLines = rawText.replace(/\r/g, "").split("\n");
  /** @type {{ lineNo: number, line: string }[]} */
  const meaningful = [];
  for (let idx = 0; idx < rawLines.length; idx++) {
    const stripped = rawLines[idx].trim();
    if (stripped.length > 0 && !stripped.startsWith("#")) {
      meaningful.push({ lineNo: idx + 1, line: stripped });
    }
  }

  if (meaningful.length === 0) {
    return {
      ok: true,
      delimiter: delimiter ?? ",",
      idToLabel: {},
      labelToId: {},
      rows: [],
    };
  }

  const delim = delimiter ?? detectDelimiter(meaningful[0].line);
  /** @type {{ lineNo: number, fields: string[] }[]} */
  const parsed = [];
  for (const entry of meaningful) {
    const res = splitCsvLine(entry.line, delim, entry.lineNo);
    if (!res.ok) {
      return { ok: false, error: { code: "JSON_DECODE_ERROR", message: res.error } };
    }
    parsed.push({ lineNo: entry.lineNo, fields: res.fields });
  }

  const startIdx = parsed.length > 0 && isHeaderRow(parsed[0].fields) ? 1 : 0;
  /** @type {LabeledEdgeRow[]} */
  const rows = [];

  for (let k = startIdx; k < parsed.length; k++) {
    const { lineNo, fields } = parsed[k];
    if (fields.length !== 3 && fields.length !== 4) {
      return {
        ok: false,
        error: {
          code: "JSON_DECODE_ERROR",
          message: `Line ${lineNo}: expected 3 or 4 columns (from,to,value[,weight]), got ${fields.length}.`,
        },
      };
    }

    const from = fields[0].trim();
    const to = fields[1].trim();
    if (!from || !to) {
      return {
        ok: false,
        error: {
          code: "JSON_DECODE_ERROR",
          message: `Line ${lineNo}: source and target labels must be non-empty.`,
        },
      };
    }

    const value = parseStrictFiniteDouble(fields[2]);
    if (value === null) {
      return {
        ok: false,
        error: {
          code: "JSON_DECODE_ERROR",
          message: `Line ${lineNo}: invalid numeric value/score '${fields[2].trim()}'.`,
        },
      };
    }

    let weight = 1.0;
    if (fields.length === 4 && fields[3].trim() !== "") {
      const parsedWeight = parseStrictFiniteDouble(fields[3]);
      if (parsedWeight === null) {
        return {
          ok: false,
          error: {
            code: "JSON_DECODE_ERROR",
            message: `Line ${lineNo}: invalid numeric weight '${fields[3].trim()}'.`,
          },
        };
      }
      weight = parsedWeight;
    }

    rows.push({ from, to, value, weight });
  }

  const uniqueLabels = Array.from(
    new Set(rows.flatMap((r) => [r.from, r.to]))
  ).sort(compareCodePoints);

  /** @type {Record<number, string>} */
  const idToLabel = {};
  /** @type {Record<string, number>} */
  const labelToId = {};
  uniqueLabels.forEach((label, idx) => {
    const id = idx + 1;
    idToLabel[id] = label;
    labelToId[label] = id;
  });

  return { ok: true, delimiter: delim, idToLabel, labelToId, rows };
}

/**
 * Converts a parsed labeled dataset into a 0.2.0.0 `HodgeRankRequest`.
 *
 * @param {Extract<ParsedDelimitedResult, { ok: true }>} dataset
 * @param {SolverOptions} [solverOptions={}]
 * @returns {HodgeRankRequest}
 */
export function toHodgeRankRequest(dataset, solverOptions = {}) {
  const items = Object.keys(dataset.idToLabel).map(Number);
  const comparisons = dataset.rows.map((r) => ({
    from: dataset.labelToId[r.from],
    to: dataset.labelToId[r.to],
    score: r.value,
    weight: r.weight,
  }));
  return {
    items,
    comparisons,
    ...(solverOptions.tolerance !== undefined ? { tolerance: solverOptions.tolerance } : {}),
    ...(solverOptions.maxIterations !== undefined ? { maxIterations: solverOptions.maxIterations } : {}),
  };
}

/**
 * Converts a parsed labeled dataset into a 0.2.0.0 `DecompositionRequest`.
 *
 * @param {Extract<ParsedDelimitedResult, { ok: true }>} dataset
 * @param {SolverOptions} [solverOptions={}]
 * @returns {DecompositionRequest}
 */
export function toDecompositionRequest(dataset, solverOptions = {}) {
  const nodes = Object.keys(dataset.idToLabel).map(Number);
  const edges = dataset.rows.map((r, idx) => ({
    id: idx + 1,
    from: dataset.labelToId[r.from],
    to: dataset.labelToId[r.to],
    flow: r.value,
    weight: r.weight,
  }));
  return {
    nodes,
    edges,
    ...(solverOptions.tolerance !== undefined ? { tolerance: solverOptions.tolerance } : {}),
    ...(solverOptions.maxIterations !== undefined ? { maxIterations: solverOptions.maxIterations } : {}),
  };
}
