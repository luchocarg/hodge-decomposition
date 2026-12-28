/**
 * Zero-dependency CSV/TSV parser mirroring Haskell's `Hodge.IO.CsvParser`.
 *
 * Guarantees identical deterministic 1-based node/item IDs (sorted ascending
 * by UTF-16/lexicographic label order) so browser visualizations and `hodge-cli`
 * produce matching IDs and results on any delimited table.
 */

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

function splitCsvLine(line, delim, lineNo) {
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
      let start = i;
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

function parseStrictFiniteDouble(raw) {
  const trimmed = raw.trim();
  if (!STRICT_FINITE_NUMBER_RE.test(trimmed)) return null;
  const value = Number(trimmed);
  if (!Number.isFinite(value)) return null;
  return value === 0 ? 0 : value;
}

function compareCodePoints(a, b) {
  let i = 0;
  let j = 0;
  while (i < a.length && j < b.length) {
    const cpA = a.codePointAt(i);
    const cpB = b.codePointAt(j);
    if (cpA !== cpB) return cpA < cpB ? -1 : 1;
    i += cpA > 0xffff ? 2 : 1;
    j += cpB > 0xffff ? 2 : 1;
  }
  return a.length - b.length;
}

function isHeaderToken(s) {
  const t = s.trim().toLowerCase();
  return t.length > 0 && /^[\p{L}_\- ]+$/u.test(t);
}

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
 */
export function parseDelimitedTable(rawText, delimiter = null) {
  const rawLines = rawText.replace(/\r/g, "").split("\n");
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
  const parsed = [];
  for (const entry of meaningful) {
    const res = splitCsvLine(entry.line, delim, entry.lineNo);
    if (!res.ok) {
      return { ok: false, error: { code: "JSON_DECODE_ERROR", message: res.error } };
    }
    parsed.push({ lineNo: entry.lineNo, fields: res.fields });
  }

  const startIdx = parsed.length > 0 && isHeaderRow(parsed[0].fields) ? 1 : 0;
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

  const idToLabel = {};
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
