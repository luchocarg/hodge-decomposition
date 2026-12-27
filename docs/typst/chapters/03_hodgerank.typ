#import "../template.typ": definition, remark

= HodgeRank: Statistical Ranking on Graphs <sec:hodgerank>

HodgeRank @jiang2011 applies combinatorial Hodge theory to aggregate incomplete, imbalanced, and potentially inconsistent pairwise comparisons into a global ranking, while quantitatively diagnosing *why* preferences fail to be globally transitive.

== Pairwise Comparison Aggregation

Suppose a dataset provides $N$ raw pairwise comparisons $(u_r, v_r, s_r, w_r)$ for $r = 1, dots, N$, where $s_r in RR$ is the observed preference margin of item $u_r$ over item $v_r$ (positive means $u_r$ is preferred over $v_r$) and $w_r > 0$ is the observation confidence or multiplicity. Self-comparisons ($u_r = v_r$) are rejected at validation time.

For every unordered item pair ${i, j}$ with canonical orientation $i < j$, all observations between $i$ and $j$ are aggregated into a single simple weighted edge $e = (i -> j)$ with total weight and weighted skew-symmetric mean flow:
$ W_(i j) = sum_(r : {u_r, v_r} = {i, j}) w_r, quad Y_(i j) = 1 / W_(i j) sum_(r : {u_r, v_r} = {i, j}) sigma_r w_r s_r, $ <eq:hr-agg>
where $sigma_r = +1$ if $(u_r, v_r) = (i, j)$ and $sigma_r = -1$ if $(u_r, v_r) = (j, i)$.

Because aggregation produces a simple graph with strictly positive weights $W_(i j) > 0$, the clique 2-simplicial complex $K = (V, E, T)$ is always well-defined.

== Global Ranking via Weighted Least Squares

The optimal global score vector $s in RR^n$ minimizes the weighted squared residual against the observed pairwise margins:
$ min_(s in RR^n) norm(d_0 s - Y)_w^2 = min_(s in RR^n) sum_(e = (i -> j) in E) W_(i j) ((s_i - s_j) - Y_(i j))^2. $ <eq:hr-wls>

Setting the gradient with respect to $s$ to zero recovers the weighted Poisson equation @eq:poisson:
$ L_0 s = d_0^* Y. $
Under the engine's sign convention $(d_0 s)_(i -> j) = s_i - s_j$, a positive preference $Y_(i j) > 0$ drives $s_i > s_j$. Sorting items in descending order of $s_i$ (with deterministic tie-breaking by ascending item identifier) produces the global ranking. Because PCG enforces the zero-mean gauge @eq:gauge per connected component, average score is $0.0$ on every component.

== Consistency and Inconsistency Diagnostics

By the Pythagorean Energy Law @eq:pythagoras, whenever $norm(Y)_w^2 > 0$ the total comparison energy splits into three dimensionless ratios summing to 1:

#definition("HodgeRank Quality Metrics")[
  - *Global Consistency ($R^2$):*
    $ R^2 = norm(Y_"grad")_w^2 / norm(Y)_w^2 in [0, 1]. $
    Measures the fraction of observed pairwise preference variance explained by a single transitive global ranking. $R^2 = 1$ if and only if the data is perfectly transitive ($Y_(i j) = s_i - s_j$).
  - *Local Inconsistency (Triangular / Condorcet):*
    $ eta_"local" = norm(Y_"curl")_w^2 / norm(Y)_w^2 in [0, 1]. $
    Captures cyclic paradoxes supported on 3-cliques ($A > B > C > A$). Triangles sorted by $|(d_1 Y)_tau|$ or $|psi_tau|$ pinpoint the exact localized conflicts in the dataset (`topInconsistentTriangles`).
  - *Global Inconsistency (Harmonic / Topological):*
    $ eta_"global" = norm(Y_"harm")_w^2 / norm(Y)_w^2 in [0, 1]. $
    Captures inconsistencies along cycles of length $>= 4$ that cannot be decomposed into local triangles, often signaling sparse comparison coverage or distinct sub-communities.
  - *Total Inconsistency:* $eta_"total" = eta_"local" + eta_"global" = 1 - R^2$.
]

#remark("Disconnected Comparison Graphs")[
  If the comparison graph has $k > 1$ connected components, no empirical path relates items across different components. HodgeRank computes valid zero-mean scores inside each component and explicitly flags `isConnected = false` together with `connectedComponents = k` and per-item `component` IDs so downstream consumers avoid meaningless cross-component comparisons.
]

== Worked Example: Tournament with Local Condorcet Cycle

Consider `examples/hodgerank_tournament.json` with 4 items and 5 weighted comparisons:
- Triangle $(1, 2, 3)$: $1 -> 2$ (score $3, w=2$), $2 -> 3$ (score $2, w=1$), $3 -> 1$ (score $1, w=1$). Around the cycle $1 -> 2 -> 3 -> 1$, the raw curl is $(d_1 Y)_((1,2,3)) = 3 + 2 + 1 = 6 != 0$, creating a local Condorcet inconsistency.
- Transitive comparisons against item 4: $1 -> 4$ (score $5, w=2$) and $2 -> 4$ (score $2, w=1$), forming triangle $(1, 2, 4)$ whose raw curl is $3 + 2 - 5 = 0$.

HodgeRank extracts the global ranking ordering item 1 highest and item 4 lowest, isolates the local conflict in triangle $(1, 2, 3)$, reports `globalInconsistency = 0` (every 4-cycle is spanned by the two triangles), and quantifies the exact split between global consistency $R^2$ and local cyclic inconsistency $eta_"local"$.

== Real-World Empirical Case Studies

To evaluate HodgeRank on genuine non-transitive sports tournaments, two complete round-robin datasets are bundled under `examples/` and verified in the test suite (`Hodge.IO.FfiSpec`):

=== Case Study 1: FIFA World Cup 2022 — Group E (`examples/wc2022_group_e.json`)

Group E featured four teams — Japan (`1`), Spain (`2`), Germany (`3`), and Costa Rica (`4`) — playing all 6 pairwise matches ($K_4$, 4 triangles) with goal differential as pairwise score ($w = 1$):
- Japan beat Germany (2–1) and Spain (2–1), yet lost to Costa Rica (0–1); Spain beat Costa Rica (7–0) and drew Germany (1–1); Germany beat Costa Rica (4–2).

Running `hodge-cli rank examples/wc2022_group_e.json` yields:
- *Global consistency ($R^2$):* `45.54%` ($25.5 / 56.0$).
- *Local Condorcet inconsistency ($eta_"local"$):* `54.46%` ($30.5 / 56.0$); *global harmonic inconsistency ($eta_"global"$):* `0.0%` ($K_4$ has trivial first homology).
- *Goal-margin least-squares ranking:* Spain (`+1.50`) $>$ Japan (`+0.25`) $=$ Germany (`+0.25`) $>$ Costa Rica (`-2.00`), contrasting with official FIFA points (where Japan won the group).
- *Dominant Condorcet triangle:* `(Japan, Spain, Costa Rica)` with `flowCurl = +9.0` and `curlPotential = +2.25` (Japan $+1$ over Spain, Spain $+7$ over Costa Rica, Costa Rica $+1$ over Japan). Having $eta_"local" > 50%$ immediately flags that no single scalar ranking explains even half of the observed goal-margin variance.

=== Case Study 2: 2024 Six Nations Championship (`examples/six_nations_2024.json`)

All 15 matches among Ireland (`1`), France (`2`), England (`3`), Scotland (`4`), Italy (`5`), and Wales (`6`) form $K_6$ (20 triangles) with point differential as score ($w = 1$). Running `hodge-cli rank examples/six_nations_2024.json` yields:
- *Global consistency ($R^2$):* `64.09%` ($1585.67 / 2474.0$); *local inconsistency ($eta_"local"$):* `35.91%`; *global inconsistency ($eta_"global"$):* `0.0%`.
- *Point-margin ranking:* Ireland (`+14.00`, actual Champions) $>$ Scotland (`0.00`) $>$ England (`-0.83`) $>$ France (`-1.83`) $>$ Italy (`-5.67`) $=$ Wales (`-5.67`).
- *Top inconsistent triangles:* `(Ireland, England, Italy)` and `(Ireland, Scotland, Italy)` (`flowCurl = -34.0`), driven by Ireland's 36–0 win over Italy vs. England's narrow 23–22 upset over Ireland; and the pure Condorcet 3-cycle `(Ireland, France, England)` (`flowCurl = +24.0`, `curlPotential = +4.0`: Ireland 38–17 France, France 33–31 England, England 23–22 Ireland).

#table(
  columns: (30%, 10%, 10%, 12%, 12%, 26%),
  [Dataset], [Items], [Edges], [$R^2$], [$eta_"local"$], [Top Condorcet Triangle],
  [`hodgerank_tournament.json`], [4], [5], [80.31%], [19.69%], [`(1, 2, 3)` (`flowCurl = 6`)],
  [`wc2022_group_e.json`], [4], [6], [45.54%], [54.46%], [`(Japan, Spain, Costa Rica)` (`9`)],
  [`six_nations_2024.json`], [6], [15], [64.09%], [35.91%], [`(Ireland, England, Italy)` (`-34`)],
)
