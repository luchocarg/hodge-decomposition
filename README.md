# Hodge-Decomposition Engine

Haskell and WebAssembly engine for combinatorial Hodge decomposition and HodgeRank on weighted oriented graphs.

> **Status:** `0.2.0.0` (in active development). The repository has been restructured under the `Hodge.*` module hierarchy with Docker, CI, and parallel `git worktree` tracks for the PCG solver, 3-term Hodge decomposition, HodgeRank, simplified `0.2.0.0` JSON/CLI API, and Typst technical specification.

## Quick Start (Docker)

Build the reproducible Haskell 9.4 image and run the test suite without installing GHC locally:

```sh
make docker-build
make test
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
  Hodge/Rank/              HodgeRank statistical ranking (planned in feat/hodge-3term-rank)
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
- [examples/sample.graph](examples/sample.graph) — Text syntax (`u -> v : flow`)

## Documentation & Metadata

- [Contributing & Worktree Guide](CONTRIBUTING.md)
- [Changelog](CHANGELOG.md)
- [License (MIT)](LICENSE)
- [Technical Specification (Typst source)](docs/typst/main.typ) — build PDF locally with `make docs` or download from GitHub Actions CI.
