# Changelog

All notable changes to this project are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased] — 0.2.0.0 Preparation

### Changed
- Restructured Haskell package layout under the `Hodge.*` namespace (`Hodge.Domain`, `Hodge.Math`, `Hodge.Graph`, `Hodge.IO`).
- Separated executable entry points (`app/wasm/Main.hs`, `app/cli/Main.hs`) from library sources (`src/`).
- Moved WASM reactor linker options behind a manual Cabal flag (`-fwasm`) so native and WASM builds share a single `package.yaml` / `Engine.cabal` configuration.
- Added pure Haskell dependencies `array` and `text` in preparation for the PCG solver and UTF-8 JSON API.

### Added
- `Dockerfile`, `.dockerignore`, and `Makefile` for reproducible builds, testing, and Typst PDF generation.
- Automatic GitHub Actions CI workflow (`.github/workflows/ci.yml`) on push and pull request.
- `LICENSE` (MIT), `CONTRIBUTING.md`, `CHANGELOG.md`, and sample input datasets in `examples/`.
- `src/Hodge.hs` public facade and `app/cli/Main.hs` stub for `hodge-cli`.

### Planned (Feature Worktrees)
- `feat/pcg-solver`: Semantic validation, Preconditioned Conjugate Gradient (PCG) solver replacing fixed Jacobi, weighted Laplacians, disconnected component gauge fixing, strict test runner exit codes.
- `feat/hodge-3term-rank`: 2-simplicial complex (triangles), $d_1$/$L_2$ curl solve, 3-term orthogonal Hodge decomposition, and HodgeRank module.
- `feat/api-v2-cli`: Simplified `0.2.0.0` JSON envelope API, `run_hodgerank` WASM export, and full `hodge-cli`.
- `docs/typst-spec`: Complete technical specification migrated to English Typst (`docs/typst/`).

## [0.1.0.0]

### Added
- Initial experimental two-term graph flow decomposition (`gradient + residual`) via fixed-iteration Jacobi relaxation.
- JSON DTOs, FFI/WASI reactor build workflow, text parser, spanning-tree utilities, and QuickCheck test suite.
