# Hodge-Decomposition Engine

Haskell and WebAssembly engine for combinatorial Hodge decomposition and HodgeRank on weighted oriented graphs.

> **Status:** `0.2.2.0`. Full three-term combinatorial Hodge decomposition (`gradient + curl + harmonic`), pure Haskell Preconditioned Conjugate Gradient (PCG) solvers for $L_0$ and $L_2$, HodgeRank statistical ranking, simplified `0.2.0.0` JSON API/WASM ABI, labeled CSV/TSV support + JS/TS WASM SDK, native `hodge-cli`, and English Typst technical specification are implemented and verified in `main`.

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
