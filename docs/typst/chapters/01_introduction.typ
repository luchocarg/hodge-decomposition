#import "../template.typ": remark, warning

= Introduction <sec:intro>

The *Hodge-Decomposition Engine* is a pure Haskell computational engine compiled both natively and to WebAssembly (WASI reactor) for analyzing oriented scalar flows and pairwise comparison datasets on weighted graphs.

This specification serves as the single technical source of truth for the `0.2.0.0` architecture, covering the discrete mathematical formulation, the HodgeRank statistical ranking model, the numerical linear algebra solvers, the layered Haskell module design, the JSON/WASM/CLI boundaries, and the verification strategy.

== Evolution from `0.1.0.0` to `0.2.0.0`

The initial `0.1.0.0` prototype demonstrated an end-to-end Haskell-to-WASM pipeline for an unweighted two-term graph flow decomposition (`gradient + residual`) using 2000 fixed Jacobi relaxation iterations. Version `0.2.0.0` addresses the structural, mathematical, and numerical gaps identified during the `0.1.0.0` audit:

#table(
  columns: (auto, 1fr, 1fr),
  [Capability], [`0.1.0.0` Baseline], [`0.2.0.0` Target Design],
  [Decomposition scope], [Two-term (`gradient + residual`), unweighted], [Three-term (`gradient + curl + harmonic`), weighted 2-simplicial complex],
  [Linear solver], [2000 fixed Jacobi iterations, no convergence diagnostics], [Preconditioned Conjugate Gradient (PCG) in pure Haskell (`UArray`), adaptive tolerance and residuals],
  [Disconnected graphs], [Single global fixed node (`Map.findMin`, crashes on empty graph)], [Per-component BFS + canonical zero-mean gauge per connected component],
  [Statistical ranking], [Not implemented], [Full HodgeRank (`Hodge.Rank.HodgeRank`): pairwise aggregation, global scores, $R^2$, local vs. global inconsistency],
  [API & validation], [Verbose JSON keys, unescaped error string concatenation], [Simplified `0.2.0.0` JSON envelope `{ok, result | error}`, strict semantic validation, UTF-8 Aeson encoding],
  [Module hierarchy], [Flat top-level modules (`ContinuousMath`, `Main` inside `src/`)], [Idiomatic `Hodge.*` library namespace; separate `app/wasm` and `app/cli` entry points],
  [Build & verification], [Manual WASM workflow only; `Spec.hs` always exited 0], [Cabal `-fwasm` flag, Docker image, automatic CI, strict `exitFailure` test runner],
)

#remark("Scope of This Document")[
  Chapters @sec:math through @sec:api define the complete target specification for `0.2.0.0` as developed across the parallel Git worktrees (`feat/pcg-solver`, `feat/hodge-3term-rank`, and `feat/api-v2-cli`). Where current `main` behavior still reflects the restructured `0.1.0.0` baseline prior to manual feature merges, this document explicitly distinguishes baseline behavior from the `0.2.0.0` target contract.
]
