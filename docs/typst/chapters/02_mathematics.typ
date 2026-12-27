#import "../template.typ": definition, theorem, remark

= Mathematical Model <sec:math>

This chapter formulates discrete exterior calculus and combinatorial Hodge theory on weighted oriented 2-simplicial complexes @lim2020 @jiang2011. Every operator sign convention matches the Haskell implementation so that edge orientation, divergence, potential differences, and ranking direction remain globally consistent.

== Oriented Weighted 2-Simplicial Complex

Let $G = (V, E, w)$ be a finite oriented graph with vertex set $V$ ($n = |V|$), oriented edge set $E$ ($m = |E|$), and strictly positive edge weights $w_e > 0$ for every $e in E$. Each stored edge $e = (u -> v)$ carries a signed scalar flow $f_e in RR$: a positive flow travels from $u$ to $v$, while a negative flow represents effective transport from $v$ to $u$.

To separate local cyclic circulation from global topological cycles, we promote the underlying simple undirected graph to its *clique 2-simplicial complex* $K = (V, E, T)$, where $T$ ($t = |T|$) is the set of all unordered 3-cliques (triangles) ${a, b, c} subset V$ with canonical orientation $a < b < c$ formed by unordered pairs of edge multiplicity 1.

#definition("Cochain Spaces and Weighted Inner Products")[
  Define the finite-dimensional real cochain spaces:
  - $C^0(K) tilde.equiv RR^n$: scalar functions (potentials / scores) on vertices $V$, equipped with the Euclidean inner product $chevron.l phi, eta chevron.r_0 = phi^top eta$.
  - $C^1(K) tilde.equiv RR^m$: edge flows on oriented edges $E$, equipped with the weighted inner product
    $ chevron.l x, y chevron.r_w = sum_(e in E) w_e x_e y_e = x^top W y, quad W = op("diag")(w_1, dots, w_m) > 0. $ <eq:inner-w>
  - $C^2(K) tilde.equiv RR^t$: scalar 2-cochains (vorticity / curl potentials) on oriented triangles $T$, equipped with $chevron.l psi, xi chevron.r_2 = psi^top xi$.
]

== Coboundary Operators and Exactness

Let $B in RR^(n times m)$ be the vertex-edge incidence matrix defined by
$ B_(u, e) = cases(
  +1 & "if" u = "source"(e) "and" u != "target"(e),
  -1 & "if" u = "target"(e) "and" u != "source"(e),
  0  & "otherwise."
) $ <eq:incidence>

Note that any self-loop ($u = v$) yields a zero column in $B$, contributing zero to both divergence and the graph Laplacian.

#definition("Discrete Gradient and Curl Coboundaries")[
  1. The *0-coboundary (gradient)* $d_0 : C^0 -> C^1$ is $d_0 = B^top$. For an oriented edge $e = (u -> v)$,
     $ (d_0 phi)_e = phi_u - phi_v. $ <eq:grad>
     Under this sign convention, positive gradient flow moves from higher potential $phi_u$ to lower potential $phi_v$ (and in HodgeRank, item $u$ outranks item $v$).
  2. The *1-coboundary (curl)* $d_1 : C^1 -> C^2$ sums signed flows around the boundary $a -> b -> c -> a$ of every canonical triangle $tau = (a, b, c) in T$:
     $ (d_1 f)_tau = s_(a b) f_(e_(a b)) + s_(b c) f_(e_(b c)) + s_(c a) f_(e_(c a)), $ <eq:curl>
     where $s_(p q) = +1$ if the stored edge is oriented $p -> q$, and $s_(p q) = -1$ if stored as $q -> p$.
]

Because telescoping differences vanish around every closed triangle,
$ (d_1 d_0 phi)_tau = (phi_a - phi_b) + (phi_b - phi_c) + (phi_c - phi_a) = 0, $
the cochain complex satisfies the fundamental exactness identity:
$ d_1 d_0 = 0, quad "equivalently" quad op("im")(d_0) subset ker(d_1). $ <eq:exactness>

== Adjoint Operators and Weighted Hodge Laplacians

Using the weighted inner product in @eq:inner-w, the formal adjoints $d_0^* : C^1 -> C^0$ and $d_1^* : C^2 -> C^1$ are uniquely determined by $chevron.l d_0 phi, f chevron.r_w = chevron.l phi, d_0^* f chevron.r_0$ and $chevron.l d_1 f, psi chevron.r_2 = chevron.l f, d_1^* psi chevron.r_w$:

$ d_0^* = d_0^top W = B W quad ("weighted divergence" op("div")_w), $ <eq:div-w>
$ d_1^* = W^(-1) d_1^top quad ("weighted coexact / adjoint curl"). $ <eq:curl-adj>

For any finite graph, every edge contributes $+w_e f_e$ to its source and $-w_e f_e$ to its target, guaranteeing *per-component conservation of mass*:
$ sum_(u in C) (d_0^* f)_u = 0 quad "for every connected component" C subset V. $ <eq:mass>

From $d_0, d_1$ and their adjoints we form three symmetric positive semi-definite (SPSD) Laplacians:
$ L_0 = d_0^* d_0 = B W B^top in RR^(n times n) quad ("weighted 0-Laplacian"), $ <eq:L0>
$ L_2 = d_1 d_1^* = d_1 W^(-1) d_1^top in RR^(t times t) quad ("weighted 2-Laplacian"), $ <eq:L2>
$ Delta_1 = d_0 d_0^* + d_1^* d_1 = B^top B W + W^(-1) d_1^top d_1 quad ("weighted 1-Hodge Laplacian"). $ <eq:L1>

== Fundamental Three-Term Orthogonal Decomposition

#theorem("Combinatorial Hodge Decomposition")[
  With respect to the weighted inner product $chevron.l dot, dot chevron.r_w$, the edge-flow space $C^1(K)$ decomposes into three mutually orthogonal subspaces:
  $ C^1(K) = op("im")(d_0) plus.o_w op("im")(d_1^*) plus.o_w ker(Delta_1). $ <eq:hodge-subspaces>
  Consequently, every flow $f in C^1(K)$ admits a unique orthogonal decomposition
  $ f = f_"grad" + f_"curl" + f_"harm", $ <eq:hodge-decomp>
  where:
  1. $f_"grad" = d_0 phi in op("im")(d_0)$ is the *gradient (exact / irrotational)* component, obtained by solving the weighted graph Poisson equation
     $ L_0 phi = d_0^* f. $ <eq:poisson>
  2. $f_"curl" = d_1^* psi = W^(-1) d_1^top psi in op("im")(d_1^*)$ is the *curl (coexact / local cyclic)* component, obtained by solving the 2-Laplacian equation
     $ L_2 psi = d_1 f. $ <eq:curl-eq>
  3. $f_"harm" = f - f_"grad" - f_"curl" in ker(Delta_1) = ker(d_0^*) inter ker(d_1)$ is the *harmonic* component, simultaneously divergence-free ($d_0^* f_"harm" = 0$) and curl-free on all triangles ($d_1 f_"harm" = 0$).
]

*Proof sketch of orthogonality and energy conservation.*
First, for any $phi in C^0$ and $psi in C^2$,
$ chevron.l d_0 phi, d_1^* psi chevron.r_w = (d_0 phi)^top W (W^(-1) d_1^top psi) = phi^top (d_1 d_0)^top psi = 0 $
by exactness @eq:exactness. Second, because $phi$ solves @eq:poisson, $d_0^* (f - f_"grad") = d_0^* f - L_0 phi = 0$, and because $d_0^* d_1^* = (d_1 d_0)^* = 0$, we have $d_0^* f_"harm" = 0$, so $chevron.l f_"grad", f_"harm" chevron.r_w = chevron.l phi, d_0^* f_"harm" chevron.r_0 = 0$. Third, because $psi$ solves @eq:curl-eq and $d_1 f_"grad" = 0$, we have $d_1 f_"harm" = d_1 f - L_2 psi = 0$, so $chevron.l f_"curl", f_"harm" chevron.r_w = chevron.l psi, d_1 f_"harm" chevron.r_2 = 0$. By pairwise orthogonality, the weighted squared norm satisfies the *Pythagorean Energy Law*:
$ norm(f)_w^2 = norm(f_"grad")_w^2 + norm(f_"curl")_w^2 + norm(f_"harm")_w^2. $ <eq:pythagoras>

== Gauge Fixing, Disconnected Graphs, and Multigraphs

The nullspace of $L_0$ is spanned by the indicator vectors $bold(1)_C$ of the connected components $C_1, dots, C_k$ of $G$. Adding a constant $c_j$ to $phi$ on component $C_j$ leaves $d_0 phi$ invariant. In `0.2.0.0`, the engine fixes a canonical *zero-mean gauge* independently on every connected component:
$ sum_(u in C_j) phi_u = 0, quad j = 1, dots, k. $ <eq:gauge>
This removes identifier-ordering bias (present in `0.1.0.0`'s smallest-ID gauge) and makes disconnected graphs first-class citizens.

#remark("Multigraphs and Self-Loops")[
  In general flow decomposition, parallel and antiparallel edges are fully supported in $L_0 = B W B^top$. To guarantee deterministic, order-independent triangle construction, only unordered vertex pairs with edge multiplicity 1 participate in triangles $T$; any residual difference between parallel edges (a 2-cycle) remains cleanly in $f_"harm"$, preserving exactness $d_1 d_0 = 0$, pairwise orthogonality, and @eq:pythagoras. In HodgeRank (@sec:hodgerank), multiple pairwise observations are aggregated into a single simple weighted edge before decomposition.
]

== Analytic Benchmark Examples

#table(
  columns: (20%, 41%, 13%, 13%, 13%),
  [Example], [Graph & Flow ($w_e = 1$)], [$norm(f_"grad")_w^2 / norm(f)_w^2$], [$norm(f_"curl")_w^2 / norm(f)_w^2$], [$norm(f_"harm")_w^2 / norm(f)_w^2$],
  [Single edge], [$1 -> 2 : 10.5$, zero-mean $phi = (+5.25, -5.25)$], [$1.0$], [$0.0$], [$0.0$],
  [3-cycle (Condorcet)], [$1 -> 2 : 4$, $2 -> 3 : 4$, $3 -> 1 : 4$ (1 triangle)], [$0.0$], [$1.0$], [$0.0$],
  [Chordless 4-cycle], [$1 -> 2 -> 3 -> 4 -> 1$ with flow $4$ (0 triangles)], [$0.0$], [$0.0$], [$1.0$],
  [Tetrahedron $K_4$], [Complete graph on 4 nodes (4 triangles; singular $L_2$)], [Exact], [Exact], [$0.0$],
)
