# Hodge-Decomposition Engine

[![CI](https://github.com/luchocarg/hodge-decomposition/actions/workflows/ci.yml/badge.svg)](https://github.com/luchocarg/hodge-decomposition/actions/workflows/ci.yml)
[![Build Wasm Engine](https://github.com/luchocarg/hodge-decomposition/actions/workflows/engine-wasm.yml/badge.svg)](https://github.com/luchocarg/hodge-decomposition/actions/workflows/engine-wasm.yml)
[![Live Demo](https://img.shields.io/badge/demo-hodge--decomposition--web.vercel.app-black?logo=vercel)](https://hodge-decomposition-web.vercel.app)
[![Spec PDF](https://img.shields.io/badge/spec-PDF-blue)](https://luchocarg.github.io/hodge-decomposition/hodge-engine-spec.pdf)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

Haskell and WebAssembly engine for combinatorial Hodge decomposition and HodgeRank on weighted oriented graphs.

**Live Interactive Demo:** [hodge-decomposition-web.vercel.app](https://hodge-decomposition-web.vercel.app) (powered in-browser by `Engine.wasm`) · **Technical Spec:** [hodge-engine-spec.pdf](https://luchocarg.github.io/hodge-decomposition/hodge-engine-spec.pdf)

> **Status:** `0.2.2.0`. Full three-term combinatorial Hodge decomposition (`gradient + curl + harmonic`), pure Haskell Preconditioned Conjugate Gradient (PCG) solvers for $L_0$ and $L_2$, HodgeRank statistical ranking, simplified `0.2.0.0` JSON API/WASM ABI, labeled CSV/TSV support + JS/TS WASM SDK, native `hodge-cli`, and English Typst technical specification are implemented and verified in `main`.

## Highlights: Benchmarks & Real-World Case Study

### Cross-Language HodgeRank Benchmark (Pure Haskell PCG vs. Rust & CRAN R)

3-term Hodge decomposition timings on identical unit-weight comparison graphs (AMD Ryzen 5 PRO 5650U; full table and methodology in [Section 4 of the spec PDF](https://luchocarg.github.io/hodge-decomposition/hodge-engine-spec.pdf)):

| Dataset | $n$ | $m$ | $\lvert T \rvert$ | Haskell PCG (3-term) | Rust `hodge-consensus` (3-term) | CRAN R `hodgerank` (3-term) | Haskell vs. CRAN $L_0$ |
|---|---:|---:|---:|---:|---:|---:|---:|
| `sparse_n100` | 100 | 349 | 56 | **1.65 ms** | 2.71 ms | 48.60 ms | **0.67** / 5.20 ms |
| `sparse_n300` | 300 | 899 | 31 | **4.70 ms** | 18.00 ms | 142.50 ms | **2.29** / 9.40 ms |
| `grid_n500` | 500 | 956 | 2 | **10.33 ms** | 62.65 ms | 212.50 ms | **7.48** / 9.40 ms |
| `dense_n30` | 30 | 200 | 377 | **3.02 ms** | 55.73 ms | 35.80 ms | **0.22** / 4.20 ms |
| `sparse_n2000` | 2000 | 5999 | 38 | **48.69 ms** | — | — | **23.51** / 116.20 ms |

### Real-World HodgeRank: FIFA World Cup 2022 — Group E

Reproducible directly via `hodge-cli rank --csv examples/wc2022_group_e.csv` and `examples/wc2022_group_e_wdl.csv` (see [Section 3 of the spec PDF](https://luchocarg.github.io/hodge-decomposition/hodge-engine-spec.pdf)):

| Encoding | #1 Ranked | $R^2$ (Global Consistency) | $\eta_{\text{local}}$ (Condorcet Curl) | $\eta_{\text{global}}$ (Harmonic) | Dominant Condorcet Cycle |
|---|---|---:|---:|---:|---|
| Goal Differential (`wc2022_group_e.csv`) | **Spain** (`+1.50`) | `45.54%` | `54.46%` | `0.00%` | `(Costa Rica, Japan, Spain)` (`flowCurl = 9.0`) |
| Win / Draw / Loss (`wc2022_group_e_wdl.csv`) | **Japan** (`+0.25`) | `10.00%` | `90.00%` | `0.00%` | `(Costa Rica, Japan, Spain)` (`flowCurl = 3.0`) |

## Quick Start (Docker)

Build the reproducible Haskell 9.4 image and run the test suite without installing GHC locally:

```sh
make docker-build
make test
make cli-test
make check-sync
make csv-parity-test
make sdk-typecheck
make bench
```

Run natively if GHC 9.4 and Cabal 3.10 are installed:

```sh
cabal update
cabal build all --enable-tests
cabal test Engine-test --test-show-details=direct
```

Build the WebAssembly WASI reactor (requires the GHC WASM toolchain):

```sh
wasm32-wasi-cabal configure --allow-newer -fwasm
wasm32-wasi-cabal build exe:Engine
```

## Project Structure

```text
src/
  Hodge.hs                 Public library facade
  Hodge/Domain/            Graph, edge, and result domain types (+ validation)
  Hodge/Math/              Discrete calculus operators, linear solver, decomposition
  Hodge/Rank/              HodgeRank statistical ranking (Hodge.Rank.HodgeRank)
  Hodge/Graph/             Spanning-tree and tree-path utilities
  Hodge/IO/                JSON DTOs, mappers, text & CSV/TSV parsers, FFI, and API
app/
  wasm/Main.hs             WASM FFI entry point (exe:Engine)
  cli/Main.hs              Native CLI entry point (exe:hodge-cli)
sdk/                       Framework-agnostic JS/TS WASM client SDK for external web apps
scripts/                   CI/local verification scripts (cabal sync, CSV parity, WASM smoke test)
test/                      QuickCheck, deterministic specs, and shared CSV parity fixtures (test/fixtures/)
examples/                  Sample JSON, CSV, and text graph inputs
docs/typst/                Technical specification in Typst (single source of truth)
```

## Example Inputs (`examples/`)

Target `0.2.0.0` fixtures ready for testing the decomposition and HodgeRank pipelines:

- [examples/conservative.json](examples/conservative.json) — Pure gradient flow
- [examples/condorcet_triangle.json](examples/condorcet_triangle.json) — 3-cycle local inconsistency (100% curl)
- [examples/harmonic_4cycle.json](examples/harmonic_4cycle.json) — Chordless 4-cycle (100% harmonic)
- [examples/hodgerank_tournament.json](examples/hodgerank_tournament.json) — Pairwise comparisons for HodgeRank
- [examples/wc2022_group_e.json](examples/wc2022_group_e.json) / [wc2022_group_e.csv](examples/wc2022_group_e.csv) — Real-world HodgeRank: FIFA World Cup 2022 Group E (goal diff: 54.5% Condorcet curl)
- [examples/wc2022_group_e_wdl.csv](examples/wc2022_group_e_wdl.csv) — FIFA World Cup 2022 Group E encoded as Win/Draw/Loss (`Japan` #1 contrast)
- [examples/sample.graph](examples/sample.graph) — Text syntax (`u -> v : flow`)

## JS/TS Client SDK (`sdk/`)

For external web apps (e.g., a separate Vercel frontend) or Node.js hosts consuming `Engine.wasm`, see [sdk/README.md](sdk/README.md) (`sdk/hodge-wasm.js`, `sdk/hodge-wasm.d.ts`, `sdk/csv-parser.js`).

## Documentation & Metadata

- [Contributing & Worktree Guide](CONTRIBUTING.md)
- [Changelog](CHANGELOG.md)
- [License (MIT)](LICENSE)
- [Technical Specification (Typst source)](docs/typst/main.typ) — view compiled PDF via [GitHub Pages](https://luchocarg.github.io/hodge-decomposition/hodge-engine-spec.pdf), download from the [`latest` GitHub Release](https://github.com/luchocarg/hodge-decomposition/releases/download/latest/hodge-engine-spec.pdf), or build locally with `make docs`.
