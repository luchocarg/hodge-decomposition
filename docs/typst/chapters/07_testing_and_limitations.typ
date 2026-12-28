#import "../template.typ": remark, warning

= Testing Strategy and Known Limitations <sec:testing>

This chapter consolidates all generator axioms, mathematical invariants, deterministic benchmarks, and operational boundaries (superseding the legacy `docs/testing.md`, `docs/limitations.md`, and `test/*/README.md` files from `0.1.0.0`).

== Strict Test Execution

The test runner in `test/Spec.hs` must collect the `Result` of every QuickCheck property via `quickCheckResult` / `isSuccess` and every deterministic assertion, terminating with `exitFailure` if *any* check fails. This guarantees that both local `make test` and GitHub Actions CI fail loudly on any regression.

== Stochastic Generator Axioms (`Support.Generators`)

Random connected graphs $G = (V, E, f, w) tilde Psi(theta)$ are parameterized by node bounds, edge density $rho in [0, 1]$, flow range, and positive weight range, constructed as a random spanning skeleton plus cycle noise edges. Every generated connected graph satisfies five formal axioms:

#table(
  columns: (24%, 46%, 30%),
  [Axiom], [Formal Statement], [Property],
  [I. Non-Triviality], [$|V| >= 2$], [`prop_nonTrivial`],
  [II. Referential Integrity], [$forall (u, v) in E ==> u in V and v in V$], [`prop_edgesAreValid`],
  [III. Weak Connectivity], [$kappa(G_"undirected") = 1$ (for connected generator)], [`prop_isConnected`],
  [IV. Topological Simplicity], [$forall (u, v) in E ==> u != v$ and no duplicate directed pairs], [`prop_noSelfLoops`, `prop_noMultiEdges`],
  [V. Identity Uniqueness], [$op("id")(e_i) = op("id")(e_j) <==> i = j$], [`prop_uniqueEdgeIds`],
)

Additional generators cover weighted graphs, larger graphs ($n in [50, 150]$) to stress PCG convergence, multi-component disconnected graphs, and dedicated pathological families: $K_4$ / multi-4-clique graphs ($ker(L_2) != {0}$), extreme weight ratios ($w_max / w_min >= 10^6$), disconnected graphs with isolated 2-node components, pure trees ($f_"curl" = f_"harm" = 0$), triangle-free cycles of length $>= 4$ ($f_"curl" = 0$), and degenerate zero-flow graphs ($norm(f)_w^2 = 0$).

== Independent Direct Solver Oracle & Algebraic Symmetries

- *Direct dense oracle (`Support.DirectOracle`):* For small graphs ($|V| <= 15$), an independent dense symmetric cyclic-Jacobi eigendecomposition / Moore–Penrose pseudoinverse solver computes exact reference potentials $L_0^+ (D_0^top W f)$ and curl potentials $L_2^+ (D_1 f)$ directly from explicit matrices $D_0, D_1, L_0, L_2$, cross-checking `LinearSolver` (dense SPD and singular weighted Laplacians) and `Decomposition` (connected, disconnected, and multi-$K_4$) to relative tolerance $10^(-9)$.
- *Algebraic symmetry & scale invariants (`DecompositionSpec`, `HodgeRankSpec`):* QuickCheck verifies (i) node-ID permutation invariance of potentials, scores, energies, $R^2$, $eta_"local"$, and $eta_"global"$; (ii) flow/score scaling linearity by $c != 0$ with invariant ratios; (iii) positive weight-scaling invariance ($c > 0$) of potentials, 3-term flows, and rankings; and (iv) edge/comparison orientation reversal invariance $(u, v, f) |-> (v, u, -f)$.

== Core Mathematical Invariants (`Hodge.Math.*` & `Hodge.Rank.*`)

In `0.1.0.0`, several tests checked identities that held by construction (`reversibility` and `gradientConsistency`). Version `0.2.0.0` retains those as regression checks and adds independent solver-verifying invariants (all verified to relative tolerance $epsilon = 10^(-8)$):

#table(
  columns: (23%, 55%, 22%),
  [Invariant], [Mathematical Check], [Target Spec],
  [Mass Conservation], [$abs(sum_(u in C) (d_0^* f)_u) < epsilon$ per connected component $C$], [`GaussSpec`],
  [Poisson Residual], [$norm(L_0 phi - d_0^* f)_infinity < epsilon dot max(1, norm(d_0^* f)_infinity)$], [`LinearSolverSpec`, `PotentialSpec`],
  [Zero-Mean Gauge], [$abs(sum_(u in C) phi_u) < epsilon$ for every component $C$], [`PotentialSpec`],
  [Curl Residual], [$norm(L_2 psi - d_1 f)_infinity < epsilon dot max(1, norm(d_1 f)_infinity)$], [`StokesSpec`],
  [Three-Term Reconstruction], [$norm(f - (f_"grad" + f_"curl" + f_"harm"))_infinity < epsilon$], [`DecompositionSpec`],
  [Pairwise $W$-Orthogonality], [$max(|chevron.l g, c chevron.r_w|, |chevron.l g, h chevron.r_w|, |chevron.l c, h chevron.r_w|) < epsilon dot max(1, norm(f)_w^2)$], [`DecompositionSpec`],
  [Pythagorean Energy Law], [$abs(norm(f)_w^2 - (norm(g)_w^2 + norm(c)_w^2 + norm(h)_w^2)) < epsilon dot max(1, norm(f)_w^2)$], [`DecompositionSpec`],
  [Doubly-Free Harmonic], [$norm(d_0^* f_"harm")_infinity < epsilon$ and $norm(d_1 f_"harm")_infinity < epsilon$], [`DecompositionSpec`],
  [HodgeRank Consistency], [$R^2 + eta_"local" + eta_"global" = 1$ (when $norm(Y)_w > 0$)], [`HodgeRankSpec`],
)

== Deterministic Analytic Test Catalog

1. *Single directed edge:* exact zero-mean potentials $(+f/2, -f/2)$, `isConservative = true`, $R^2 = 1$.
2. *Transitive ranking ($A > B > C > D$):* exact score recovery, `globalConsistency = 1.0`, `localInconsistency = 0.0`, `globalInconsistency = 0.0`.
3. *Condorcet 3-cycle ($1 -> 2 -> 3 -> 1$):* `gradientRatio = 0.0`, `curlRatio = 1.0`, `harmonicRatio = 0.0`.
4. *Chordless 4-cycle ($1 -> 2 -> 3 -> 4 -> 1$):* `gradientRatio = 0.0`, `curlRatio = 0.0`, `harmonicRatio = 1.0`.
5. *Tetrahedron $K_4$:* 4 triangles forming a 2-cycle (singular $L_2$), verifying stable PCG convergence and `harmonicRatio = 0.0`.
6. *Two-component disconnected graph:* independent zero-mean gauges per component and `isConnected = false` in HodgeRank.
7. *Weighted comparison aggregation:* multiple opposing comparisons on the same pair collapse accurately to @eq:hr-agg.
8. *Invalid input rejection:* empty graph, duplicate IDs, unknown endpoints, `NaN`, non-positive weights, self-comparisons, and malformed JSON containing quotes/backslashes all return valid JSON with `"ok": false` and the expected error code.

== Standalone Graph Utility Invariants (`Hodge.Graph.*`)

- *Edge conservation:* $|E| = |E_T| + |E_C|$.
- *Disjoint partition:* $E_T inter E_C = emptyset$.
- *Spanning forest size:* $|E_T| = |V| - k$ where $k$ is the number of connected components (for connected graphs, $|E_T| = |V| - 1$), including correct handling of self-loops after fixing `globalVisited` initialization in `processComponent`.
- *Tree path reachability and continuity:* for every pair $(u, v)$ in the same component, `findPathInTree` yields a continuous edge chain from $u$ to $v$.

== Boundary Integrity (`Hodge.IO.*`) & CI Guardrails

- *Full roundtrip isomorphism:* `MappersSpec` verifies equality of node sets *and* every edge's `(id, source, target, flow, weight)`, replacing `0.1.0.0`'s partial comparator.
- *Source key consistency:* every edge stored under adjacency key $u$ satisfies `sourceNode e == u`.
- *Text parser coverage:* valid graphs, extra whitespace, negative/decimal flows, optional `@ weight`, and rejection of invalid input.
- *Shared CSV/TSV parity fixtures (`test/fixtures/csv-parity.json`):* 26 valid, WDL, edge, and error fixtures executed identically by both `Hodge.IO.CsvParserSpec` (Haskell) and `scripts/csv-parity-test.mjs` (Node / `make csv-parity-test` / CI), verifying exact deterministic IDs, rows, and line-numbered error messages across both implementations.
- *Native C-ABI, CLI, & WASI SDK smoke tests:* `Hodge.IO.FfiSpec` tests C-string marshalling and `nullPtr` safety natively; `scripts/cli-test.py` (`make cli-test`, run in `ci.yml` and `engine-wasm.yml`) verifies the compiled `hodge-cli` binary across `--version`, `--text`, `--csv`, `--tsv`, and exit codes `0`/`1`; and `scripts/wasm-smoke-test.mjs` exercises the compiled `Engine.wasm` reactor end-to-end through `HodgeEngine` in `sdk/hodge-wasm.js` (including `decomposeCsv` and `hodgeRankCsv`).
- *Manifest synchronization check:* `scripts/check-cabal-sync.py` (`make check-sync`, run in `ci.yml` and `engine-wasm.yml`) ensures `package.yaml` and `Engine.cabal` remain synchronized across metadata, flags, dependencies, and discovered modules.

== Known Limitations and Future Roadmap

#warning("Current Operational Boundaries")[
  - *SDK not yet published to npm:* The repository bundles a framework-agnostic JS/TS WASI client (`sdk/hodge-wasm.js`, `sdk/hodge-wasm.d.ts`, `sdk/csv-parser.js`) together with shared parity tests (`scripts/csv-parity-test.mjs`) and a Node/WASI reactor smoke test (`scripts/wasm-smoke-test.mjs`), but does not yet publish a versioned npm package.
  - *Simplicial complex limited to 2-cliques (triangles):* Higher-dimensional $k$-simplices ($k >= 3$) and arbitrary user-supplied polygonal faces (e.g., 4-gons) are not currently modeled.
  - *Double-precision arithmetic:* Extreme weight ratios ($max(w) / min(w) > 10^(12)$) can increase condition numbers; future work may add incomplete Cholesky or algebraic multigrid preconditioning.
  - *Lightweight native benchmark only:* `hodge-bench` (`make bench`) measures native GHC 9.4 PCG vs. Jacobi scaling in @sec:numerical; native-vs.-WASM throughput comparisons are left to future work.
]

=== Future Roadmap (`0.3.x+`)
1. Publish `sdk/` as a versioned npm package with automated browser/WASI memory-growth stress tests.
2. Optional user-defined 2-cell faces beyond clique triangles and fundamental cycle attribution for harmonic components.
3. Cross-target Criterion benchmark suite comparing native vs. WASM PCG throughput across graph families.
