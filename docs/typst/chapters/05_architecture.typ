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
    Hodge/IO/                    JSON DTOs, mappers, text & CSV/TSV parsers, FFI, and pure JSON API
  app/
    wasm/Main.hs                 Thin WASI reactor FFI wrapper (exe:Engine)
    cli/Main.hs                  Native command-line interface (exe:hodge-cli)
  sdk/                           Framework-agnostic JS/TS WASM client SDK and CSV/TSV parser
  scripts/                       Verification scripts (cabal sync, CSV parity, WASM smoke test)
  test/
    Spec.hs                      Strict test runner (exits non-zero on failure)
    Support/                     QuickCheck graph generators
    Hodge/                       Unit and property specs mirroring src/Hodge/
    fixtures/csv-parity.json     Shared CSV/TSV parity fixtures (Haskell & JS SDK)
  examples/                      Sample JSON, CSV/WDL, and text fixtures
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
    arch-box("Hodge.IO", "Api / JsonDto / Mappers\nTextParser / CsvParser / Ffi", fill-color: info-bg),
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
  columns: (28%, 52%, 20%),
  [Module], [Responsibility], [Status],
  [`Hodge`], [Public library re-export facade.], [Implemented],
  [`Hodge.Domain.Types`], [Strict domain types (`NodeIdentifier`, `EdgeIdentifier`, `InternalEdge`, `ComputationalGraph`, triangles, energies, diagnostics, HodgeRank results).], [Implemented],
  [`Hodge.Domain.Validation`], [Semantic graph & comparison validation returning typed `ValidationError` codes.], [Implemented],
  [`Hodge.Math.LinearSolver`], [Pure Haskell Preconditioned Conjugate Gradient (`UArray`) for sparse SPSD operators.], [Implemented],
  [`Hodge.Math.Simplicial`], [Clique triangle detection ($T$), $d_1$, $d_1^*$, matrix-free $L_2$.], [Implemented],
  [`Hodge.Math.Gauss` / `Potential` / `Stokes`], [Weighted divergence $d_0^*$, per-component $L_0$ solve via PCG, $L_2$ curl solve via PCG.], [Implemented],
  [`Hodge.Math.Decomposition`], [3-term orthogonal decomposition ($f_"grad", f_"curl", f_"harm"$), weighted energies, orthogonality metrics.], [Implemented],
  [`Hodge.Rank.HodgeRank`], [Pairwise comparison aggregation, global ranking, $R^2$, local/global inconsistency, top triangles.], [Implemented],
  [`Hodge.Graph.SpanningTree` & `TreePath`], [Standalone BFS spanning-forest partitioning and tree path navigation (outside production flow).], [Implemented],
  [`Hodge.IO.JsonDto` / `Mappers` / `Api`], [Generic-derived `0.2.0.0` JSON DTOs (`GHC.Generics`), domain mappers, and pure UTF-8 API handlers.], [Implemented],
  [`Hodge.IO.TextParser` / `CsvParser` / `Ffi`], [Text syntax `u -> v : flow [@ weight]`, labeled RFC-4180 CSV/TSV parser, and C-string FFI marshalling.], [Implemented],
  [`app/wasm/Main.hs` & `app/cli/Main.hs`], [WASM FFI exports (`exe:Engine`) and native CLI (`exe:hodge-cli`).], [Implemented],
  [`sdk/` (`hodge-wasm.js`, `csv-parser.js`)], [Framework-agnostic browser/Node WASI reactor client, TypeScript declarations, and parity-tested CSV parser.], [Implemented],
)

== Build Configuration, Docker, and Git Worktrees

=== Single Source of Truth with `-fwasm`

In `0.1.0.0`, WASM linker flags were placed globally in `package.yaml`, risking native build breakage whenever `Engine.cabal` was regenerated. In `0.2.0.0`, all WASI reactor flags (`-no-hs-main`, `-optl-mexec-model=reactor`, `--export=...`) live behind a manual Cabal flag `wasm` (`default: false`):
- *Native build & tests:* `cabal build all --enable-tests && cabal test Engine-test`
- *WASM build:* `wasm32-wasi-cabal configure --allow-newer -fwasm && wasm32-wasi-cabal build exe:Engine` (which also sets `buildable: false` on `hodge-cli` and `hodge-bench`).
- *Manifest synchronization:* `scripts/check-cabal-sync.py` (`make check-sync`, enforced in `ci.yml` and `engine-wasm.yml`) verifies exact parity between `package.yaml` and `Engine.cabal` across metadata, flags, components, dependencies, and discovered `.hs` modules.

All package dependencies (`base`, `array`, `containers`, `text`, `bytestring`, `aeson`, `parsec`) are pure Haskell or GHC boot libraries (JSON DTO serialization uses `GHC.Generics` without Template Haskell), guaranteeing zero C/BLAS or cross-compilation portability issues on `wasm32-wasi`.

=== Reproducible Docker & Verification Targets

The root `Dockerfile` (`haskell:9.4`) caches Hackage dependencies so any developer can compile, test, and verify the repository without installing GHC locally via `make docker-build`, `make test`, `make check-sync`, `make csv-parity-test`, `make bench`, and `make docs`.

#remark("Standalone Graph Utilities")[
  `Hodge.Graph.SpanningTree` and `Hodge.Graph.TreePath` (formerly `DiscreteMath`) are intentionally retained as standalone graph-topology utilities rather than part of the continuous Hodge pipeline. They provide BFS spanning-forest partitioning and undirected tree path lookup and remain independently tested.
]
