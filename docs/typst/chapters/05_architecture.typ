#import "../template.typ": arch-box, remark, accent, info-bg, theorem-bg, surface

= Software Architecture <sec:arch>

The codebase follows a layered Haskell package layout rooted under the `Hodge.*` library namespace, cleanly separating pure mathematical logic from transport DTOs, FFI exports, and CLI plumbing.

== Repository Directory Layout

```text
hodge-decomposition/
  src/
    Hodge.hs                     Public library facade
    Hodge/Domain/                Types and semantic validation
    Hodge/Math/                  PCG solver, simplicial complex, operators, decomposition
    Hodge/Rank/                  HodgeRank statistical ranking
    Hodge/Graph/                 Standalone spanning-tree and tree-path utilities
    Hodge/IO/                    JSON DTOs, mappers, text parser, pure JSON API
  app/
    wasm/Main.hs                 Thin WASI reactor FFI wrapper (exe:Engine)
    cli/Main.hs                  Native command-line interface (exe:hodge-cli)
  test/
    Spec.hs                      Strict test runner (exits non-zero on failure)
    Support/                     QuickCheck graph generators
    Hodge/                       Unit and property specs mirroring src/Hodge/
  examples/                      Sample JSON and text fixtures
  docs/typst/                    Modular Typst technical specification (single source of truth)
```

== Production Data Flow

#block(breakable: false, above: 8pt, below: 12pt)[
  #grid(
    columns: (1fr, auto, 1fr, auto, 1fr),
    gutter: 6pt,
    align: horizon,
    arch-box("Entry Points", "app/wasm/Main.hs\napp/cli/Main.hs", fill-color: surface),
    align(center)[$->$],
    arch-box("Hodge.IO", "Api / JsonDto / Mappers\nTextParser", fill-color: info-bg),
    align(center)[$->$],
    arch-box("Hodge.Domain", "Types & Validation\n(Either ValidationError)", fill-color: info-bg),
  )
  #v(6pt)
  #align(center)[$arrow.b$]
  #v(6pt)
  #grid(
    columns: (1fr, auto, 1fr, auto, 1fr),
    gutter: 6pt,
    align: horizon,
    arch-box("Hodge.Math.LinearSolver", "Pure Haskell PCG\n(UArray, L0 & L2)", fill-color: theorem-bg),
    align(center)[$<-$],
    arch-box("Hodge.Math", "Simplicial / Operators\n3-Term Decomposition", fill-color: theorem-bg),
    align(center)[$->$],
    arch-box("Hodge.Rank", "HodgeRank\nScores, R^2, Condorcet", fill-color: theorem-bg),
  )
]

== Module Responsibilities

#table(
  columns: (auto, 1fr, auto),
  [Module], [Responsibility], [Status / Track],
  [`Hodge`], [Public library re-export facade.], [In `main`],
  [`Hodge.Domain.Types`], [Strict domain types (`NodeIdentifier`, `EdgeIdentifier`, `InternalEdge`, `ComputationalGraph`, triangles, diagnostics, results).], [In `main` (extended in `feat/pcg-solver`)],
  [`Hodge.Domain.Validation`], [Semantic graph & comparison validation returning typed `ValidationError` codes.], [`feat/pcg-solver`],
  [`Hodge.Math.LinearSolver`], [Pure Haskell Preconditioned Conjugate Gradient (`UArray`) for sparse SPSD operators.], [`feat/pcg-solver`],
  [`Hodge.Math.Simplicial`], [Connected components (BFS), clique triangle detection ($T$), $d_1$, $d_1^*$, matrix-free $L_2$.], [`feat/hodge-3term-rank`],
  [`Hodge.Math.Gauss` / `Potential` / `Stokes`], [Weighted divergence $d_0^*$, per-component $L_0$ solve via PCG, $L_2$ curl solve via PCG.], [In `main` (upgraded across feature tracks)],
  [`Hodge.Math.Decomposition`], [3-term orthogonal decomposition ($f_"grad", f_"curl", f_"harm"$), weighted energies, orthogonality metrics.], [In `main` (upgraded in `feat/hodge-3term-rank`)],
  [`Hodge.Rank.HodgeRank`], [Pairwise comparison aggregation, global ranking, $R^2$, local/global inconsistency, top triangles.], [`feat/hodge-3term-rank`],
  [`Hodge.Graph.SpanningTree` & `TreePath`], [Standalone BFS spanning-forest partitioning and tree path navigation (outside production flow).], [In `main` (bugfix in `feat/pcg-solver`)],
  [`Hodge.IO.JsonDto` / `Mappers` / `TextParser` / `Api`], [Simplified `0.2.0.0` JSON DTOs, UTF-8 handlers, text grammar `u -> v : flow [@ weight]`.], [In `main` (upgraded in `feat/api-v2-cli`)],
  [`app/wasm/Main.hs` & `app/cli/Main.hs`], [WASM FFI exports (`exe:Engine`) and native CLI (`exe:hodge-cli`).], [In `main` (completed in `feat/api-v2-cli`)],
)

== Build Configuration, Docker, and Git Worktrees

=== Single Source of Truth with `-fwasm`

In `0.1.0.0`, WASM linker flags were placed globally in `package.yaml`, risking native build breakage whenever `Engine.cabal` was regenerated. In `0.2.0.0`, all WASI reactor flags (`-no-hs-main`, `-optl-mexec-model=reactor`, `--export=...`) live behind a manual Cabal flag `wasm` (`default: false`):
- *Native build & tests:* `cabal build all --enable-tests && cabal test Engine-test`
- *WASM build:* `wasm32-wasi-cabal configure --allow-newer -fwasm && wasm32-wasi-cabal build exe:Engine` (which also sets `buildable: false` on `hodge-cli`).

All package dependencies (`base`, `array`, `containers`, `text`, `bytestring`, `aeson`, `parsec`) are pure Haskell or GHC boot libraries, guaranteeing zero C/BLAS portability issues on `wasm32-wasi`.

=== Reproducible Docker & Parallel Worktrees

The root `Dockerfile` (`haskell:9.4`) caches Hackage dependencies so any developer can compile and run tests via `make docker-build` and `make test`. Development is organized across sibling Git worktrees under `../hodge-worktrees/`:
- `docs/typst-spec` — English Typst technical specification (`docs/typst/`).
- `feat/pcg-solver` — Validation, PCG solver, weighted $L_0$, disconnected components, strict test runner.
- `feat/hodge-3term-rank` — 2-simplices, $L_2$ curl solve, 3-term Hodge decomposition, HodgeRank.
- `feat/api-v2-cli` — Simplified JSON `0.2.0.0` API, `run_hodgerank` export, `hodge-cli`.

#remark("Standalone Graph Utilities")[
  `Hodge.Graph.SpanningTree` and `Hodge.Graph.TreePath` (formerly `DiscreteMath`) are intentionally retained as standalone graph-topology utilities rather than part of the continuous Hodge pipeline. They provide BFS spanning-forest partitioning and undirected tree path lookup and remain independently tested.
]
