# Hodge-Decomposition Engine

Haskell and WebAssembly engine for combinatorial Hodge decomposition and HodgeRank on weighted oriented graphs.

> **Status:** `0.2.0.0`. Full three-term combinatorial Hodge decomposition (`gradient + curl + harmonic`), pure Haskell Preconditioned Conjugate Gradient (PCG) solvers for $L_0$ and $L_2$, HodgeRank statistical ranking, simplified `0.2.0.0` JSON API/WASM ABI, native `hodge-cli`, and English Typst technical specification are implemented and verified in `main`.

## Quick Start (Docker)

Build the reproducible Haskell 9.4 image and run the test suite without installing GHC locally:

```sh
make docker-build
make test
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
  Hodge/IO/                JSON DTOs, mappers, text parser, and API boundary
app/
  wasm/Main.hs             WASM FFI entry point (exe:Engine)
  cli/Main.hs              Native CLI entry point (exe:hodge-cli)
test/                      QuickCheck and deterministic specs mirroring src/
examples/                  Sample JSON and text graph inputs
docs/typst/                Technical specification in Typst (single source of truth)
```

## Example Inputs (`examples/`)

Target `0.2.0.0` fixtures ready for testing the decomposition and HodgeRank pipelines:

- [examples/conservative.json](examples/conservative.json) — Pure gradient flow
- [examples/condorcet_triangle.json](examples/condorcet_triangle.json) — 3-cycle local inconsistency (100% curl)
- [examples/harmonic_4cycle.json](examples/harmonic_4cycle.json) — Chordless 4-cycle (100% harmonic)
- [examples/hodgerank_tournament.json](examples/hodgerank_tournament.json) — Pairwise comparisons for HodgeRank
- [examples/wc2022_group_e.json](examples/wc2022_group_e.json) — Real-world HodgeRank: FIFA World Cup 2022 Group E (54.5% Condorcet curl)
- [examples/six_nations_2024.json](examples/six_nations_2024.json) — Real-world HodgeRank: 2024 Six Nations Championship ($K_6$, 20 triangles)
- [examples/sample.graph](examples/sample.graph) — Text syntax (`u -> v : flow`)

## Documentation & Metadata

- [Contributing & Worktree Guide](CONTRIBUTING.md)
- [Changelog](CHANGELOG.md)
- [License (MIT)](LICENSE)
- [Technical Specification (Typst source)](docs/typst/main.typ) — build PDF locally with `make docs` or download from GitHub Actions CI.
