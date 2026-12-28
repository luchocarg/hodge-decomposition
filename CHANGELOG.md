# Changelog

All notable changes to this project are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.2.1.0] — 2026-12-28

### Added
- **Labeled CSV/TSV support (`Hodge.IO.CsvParser`, `Hodge.IO.Api`, `hodge-cli`):** parses delimited `from,to,score[,weight]` tables with arbitrary string labels, deterministic sorted `label <-> 1..n` mapping, optional `"labels"` map on JSON responses (100% backward-compatible with `0.2.0.0`), and `--csv` / `--tsv` flags on `hodge-cli decompose` and `hodge-cli rank`.
- **Real-world labeled CSV fixtures (`examples/`):** `wc2022_group_e.csv` and `wc2022_group_e_wdl.csv` (FIFA World Cup 2022 Group E — Goal Diff vs. Win/Draw/Loss contrast).
- **Standalone JS/TS WASM Client SDK (`sdk/`):** framework-agnostic `hodge-wasm.js`, TypeScript declarations `hodge-wasm.d.ts`, and matching `csv-parser.js` ready for consumption by external web/Vercel frontends.
- **Shared CSV/TSV parity fixture suite (`test/fixtures/csv-parity.json`):** 26 valid, WDL, edge, and error fixtures executed identically by both `Hodge.IO.CsvParserSpec` (Haskell) and `scripts/csv-parity-test.mjs` (Node / `make csv-parity-test` / CI), enforcing matching finite numeric grammar, Unicode header tokens, and Unicode code-point label sorting.
- **CI synchronization check for `package.yaml` ↔ `Engine.cabal` (`scripts/check-cabal-sync.py`):** zero-dependency checker wired into `ci.yml`, `engine-wasm.yml`, and `make check-sync` verifying metadata, flags, components, dependencies, and discovered modules.
- **Independent direct solver oracle, algebraic symmetries, and pathological generators (`Support.DirectOracle`, `Support.Generators`, `LinearSolverSpec`, `DecompositionSpec`, `HodgeRankSpec`):** dense cyclic-Jacobi pseudoinverse oracle contrasting PCG on $|V| \le 15$ graphs (connected, disconnected, multi-$K_4$) within `1e-9`; QuickCheck checks for node permutation invariance, flow/score scaling linearity, positive weight-scaling invariance, and edge orientation reversal; and pathological generators covering multi-$K_4$ ($\ker(L_2) \ne \{0\}$), extreme weight ratios ($w_{\max}/w_{\min} \ge 10^6$), isolated 2-node components, pure trees, triangle-free cycles ($\text{girth} \ge 4$), and zero-flow graphs.

### Changed
- **Reduced IO boilerplate (`Hodge.IO.JsonDto`, `Hodge.IO.Mappers`):** migrated the 15 JSON record DTOs to `DeriveGeneric` (`GHC.Generics`) with shared `dtoOptions` and direct `toEncoding` (preserving 100% `0.2.0.0` wire compatibility and WASM safety without Template Haskell), and deduplicated graph/tuple builders in `Hodge.IO.Mappers`.
- **Synchronized `Engine.cabal`:** aligned `benchmark hodge-bench` `build-depends` and `other-modules` with `package.yaml`.

## [0.2.0.0] — 2026-12-27

### Added
- **Semantic validation (`Hodge.Domain.Validation`):** typed machine-readable error codes (`JSON_DECODE_ERROR`, `EMPTY_GRAPH`, `DUPLICATE_NODE_ID`, `DUPLICATE_EDGE_ID`, `UNKNOWN_ENDPOINT`, `NON_FINITE_FLOW`, `INVALID_WEIGHT`, `SELF_COMPARISON`, `INVALID_SOLVER_CONFIG`).
- **Pure Haskell PCG solver (`Hodge.Math.LinearSolver`):** matrix-free `UArray`-backed Preconditioned Conjugate Gradient for sparse SPSD operators ($L_0$ with projected zero-mean preconditioner and $L_2$ with diagonal preconditioner), convergence diagnostics, and breakdown guards.
- **2-Simplicial complex & 3-term Hodge decomposition (`Hodge.Math.Simplicial`, `Hodge.Math.Stokes`, `Hodge.Math.Decomposition`):** clique triangle detection, $d_1$/$d_1^*$/$L_2$ operators, orthogonal `gradient + curl + harmonic` split, weighted Pythagorean energy breakdown, and orthogonality error diagnostic.
- **HodgeRank (`Hodge.Rank.HodgeRank`):** weighted skew-symmetric pairwise comparison aggregation, global least-squares scores with zero-mean per-component gauges, $R^2$ consistency, local/global inconsistency ratios, and top Condorcet inconsistent triangles.
- **Simplified `0.2.0.0` JSON API, WASM ABI & CLI (`Hodge.IO.JsonDto`, `Hodge.IO.Mappers`, `Hodge.IO.TextParser`, `Hodge.IO.Api`, `app/wasm/Main.hs`, `app/cli/Main.hs`):** unified `{ok, result | error}` UTF-8 envelope, `run_hodgerank` WASM export, negative-flow & `@ weight` text grammar, and `hodge-cli` (`decompose` / `rank`).
- **Technical specification (`docs/typst/`):** modular English Typst specification with PDF build via Docker and CI.
- **Infrastructure:** `Dockerfile`, `.dockerignore`, `Makefile`, GitHub Actions CI, `LICENSE`, `CONTRIBUTING.md`, `examples/` fixtures, and strict `exitFailure` test runner in `test/Spec.hs`.

### Changed
- Restructured Haskell package layout under the `Hodge.*` namespace (`Hodge.Domain`, `Hodge.Math`, `Hodge.Rank`, `Hodge.Graph`, `Hodge.IO`) with separate `app/wasm` and `app/cli` entry points.
- Moved WASM reactor linker options behind a manual Cabal flag (`-fwasm`) in both `package.yaml` and `Engine.cabal`.
- Replaced fixed 2000-iteration unweighted Jacobi relaxation with per-component weighted PCG.
- Fixed `SpanningTree.processComponent` root self-loop classification bug.

## [0.1.0.0]

### Added
- Initial experimental two-term graph flow decomposition (`gradient + residual`) via fixed-iteration Jacobi relaxation.
- JSON DTOs, FFI/WASI reactor build workflow, text parser, spanning-tree utilities, and QuickCheck test suite.
