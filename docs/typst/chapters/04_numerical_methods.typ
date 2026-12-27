#import "../template.typ": definition, theorem, remark

= Numerical Methods: Replacing Jacobi with PCG <sec:numerical>

Both the 0-Laplacian potential solve $L_0 phi = d_0^* f$ and the 2-Laplacian curl solve $L_2 psi = d_1 f$ are sparse, symmetric positive semi-definite (SPSD) linear systems. This chapter explains why `0.1.0.0`'s fixed-iteration Jacobi relaxation is replaced by *Preconditioned Conjugate Gradient (PCG)* @shewchuk1994 in pure Haskell.

== Limitations of Fixed-Iteration Jacobi (`0.1.0.0`)

In `0.1.0.0`, `solvePotentials` ran exactly 2000 unpreconditioned Jacobi updates:
$ phi_u^((k+1)) = 1 / op("deg")(u) ( rho_u + sum_(v tilde u) phi_v^((k)) ). $
For a path or cycle graph on $n$ vertices, the spectral radius of the Jacobi iteration matrix satisfies $rho_"Jac" = cos(pi / n) approx 1 - pi^2 / (2 n^2)$, so the condition number grows as $kappa = O(n^2)$ and Jacobi requires $O(n^2 log(1/epsilon))$ iterations. Already for $n approx 50$, 2000 iterations fail to reach $10^(-9)$ residual. Furthermore:
- no stopping criterion or residual norm was computed;
- fixing only the globally smallest vertex ID crashed on empty graphs (`Map.findMin`) and failed to fix gauges on additional connected components;
- `foldl` accumulated lazy thunks and unweighted degree counts prevented weighted HodgeRank.

== Preconditioned Conjugate Gradient (PCG)

Conjugate Gradient reduces the iteration complexity from $O(kappa log(1/epsilon))$ to $O(sqrt(kappa) log(1/epsilon))$ — an order-of-magnitude speedup on sparse graphs — while remaining *100% pure Haskell* (using `Data.Array.Unboxed.UArray Int Double` from GHC's boot `array` package), with zero C/BLAS/LAPACK dependencies and full compatibility with GHC's WebAssembly backend.

=== Operator Abstraction

Both $L_0$ and $L_2$ share a single matrix-free sparse operator interface in `Hodge.Math.LinearSolver`:
```haskell
data SparseSymOperator = SparseSymOperator
  { opSize    :: !Int
  , opDiag    :: !(UArray Int Double)
  , opApply   :: UArray Int Double -> UArray Int Double
  , opProject :: Maybe (UArray Int Double -> UArray Int Double)
  }
```

=== Exact SPD Projected Preconditioner for $L_0$

On any connected component $C$ of size $k >= 2$, the weighted Laplacian $L_C = B_C W_C B_C^top$ has strictly positive diagonal entries $D_(i i) = sum_(e "at" i) w_e > 0$ and a 1-dimensional nullspace spanned by $bold(1)_C$. Let $P = I - (1/k) bold(1)_C bold(1)_C^top$ be the orthogonal projector onto the zero-mean subspace $bold(1)_C^perp$.

#theorem("SPD Preconditioner on the Quotient Space")[
  The projected Jacobi preconditioner $M^(-1) = P D^(-1) P$ is symmetric and strictly positive definite on $bold(1)_C^perp$.
]

*Verification.* For any $u, v in bold(1)_C^perp$, $P u = u$ and $P v = v$, so
$ chevron.l u, P D^(-1) P v chevron.r = chevron.l P u, D^(-1) P v chevron.r = chevron.l u, D^(-1) v chevron.r = chevron.l P D^(-1) P u, v chevron.r, $
and for any nonzero $u in bold(1)_C^perp$, $chevron.l u, P D^(-1) P u chevron.r = sum_i u_i^2 / D_(i i) > 0$. Because $r_k in bold(1)_C^perp$ at every iteration (after subtracting the tiny numerical mean of $rho_C$ once at initialization), computing $z_k = P (D^(-1) r_k)$ simply divides each entry by $D_(i i)$ and subtracts its mean. Every iterate automatically satisfies the canonical zero-mean gauge @eq:gauge.

=== Matrix-Free 2-Laplacian and Singular Systems ($K_4$)

For $L_2 = d_1 W^(-1) d_1^top$, we never materialize a dense $t times t$ matrix. Instead, `opApply` evaluates $psi |-> d_1 (W^(-1) (d_1^top psi))$ in $O(t)$ time using the 3 incident edges of each triangle. Its diagonal is strictly positive:
$ (L_2)_(tau, tau) = 1 / w_(e_(a b)) + 1 / w_(e_(b c)) + 1 / w_(e_(c a)) > 0. $

When the simplicial complex encloses a 3D void (such as the 4 triangles of a tetrahedron $K_4$), $ker(d_1^top) != {0}$ and $L_2$ is singular. However, the right-hand side $b = d_1 f$ always lies in $op("im")(d_1) = op("im")(L_2) = ker(L_2)^perp$. Starting from $psi_0 = 0$, diagonal PCG stays well-defined as long as $r_k != 0$, and the resulting coexact flow $f_"curl" = W^(-1) d_1^top psi$ is invariant to any component of $psi$ in $ker(d_1^top)$.

=== Algorithm, Stopping Criteria, and Breakdown Guards

Starting from $x_0 = 0$, $r_0 = b$, $z_0 = M^(-1) r_0$, $p_0 = z_0$, $gamma_0 = chevron.l r_0, z_0 chevron.r$:
1. Compute $q_k = A p_k$ and $delta_k = chevron.l p_k, q_k chevron.r$.
2. *Breakdown guard:* if $delta_k <= 10^(-30) norm(p_k)_2^2$, terminate cleanly (search direction has reached the numerical nullspace).
3. Update $alpha_k = gamma_k / delta_k$, $x_(k+1) = x_k + alpha_k p_k$, $r_(k+1) = r_k - alpha_k q_k$.
4. *Stopping criterion:* stop with `converged = True` if
   $ norm(r_(k+1))_2 <= "tol" dot max(1, norm(b)_2) quad "or" quad norm(r_(k+1))_infinity <= "tol". $ <eq:pcg-stop>
5. Compute $z_(k+1) = M^(-1) r_(k+1)$, $gamma_(k+1) = chevron.l r_(k+1), z_(k+1) chevron.r$, $beta_k = gamma_(k+1) / gamma_k$, and $p_(k+1) = z_(k+1) + beta_k p_k$.
6. After termination, recompute the true residual $r_"final" = b - A x$ to report unbiased `residualInf` and `residualL2` in `SolverDiagnostics`.

#remark("Default Parameters")[
  Default solver settings are `solverTolerance = 1e-10` and `solverMaxIterations = max(500, 2 * n)`. Callers may override both values per request through the JSON API or CLI.
]

== Empirical Benchmark: PCG vs. Jacobi Relaxation

To quantify the convergence gain over `0.1.0.0`, the lightweight pure-Haskell benchmark `hodge-bench` (`bench/Main.hs`, reproducible via `make bench` in GHC 9.4.8 `-O2`) compares production PCG (`solvePotentialsWithConfig`) against an apples-to-apples unboxed-array Jacobi solver (`Jacobi(tol)` stopping at relative $L_infinity <= 10^(-10)$ with a 50,000-iteration cap, and `Jacobi-2000` fixed at 2,000 iterations as in `0.1.0.0`) across three graph families of sizes $n in {20, 100, 500}$:

#table(
  columns: (24%, 7%, 7%, 10%, 10%, 12%, 10%, 10%, 10%),
  [Graph Family], [$n$], [$m$], [PCG it], [PCG ms], [Jac(tol) it], [Jac ms], [Speedup], [Jac2k res],
  [Sparse Weighted ($d approx 6$)], [20], [59], [17], [0.15], [60], [0.04], [0.3x], [$1.1 times 10^(-13)$],
  [Sparse Weighted ($d approx 6$)], [100], [299], [28], [0.63], [80], [0.27], [0.4x], [$2.3 times 10^(-13)$],
  [Sparse Weighted ($d approx 6$)], [500], [1499], [31], [3.91], [100], [1.65], [0.4x], [$2.8 times 10^(-13)$],
  [2D Grid Mesh (weighted)], [20], [32], [19], [0.07], [780], [0.35], [5.1x], [$7.5 times 10^(-13)$],
  [2D Grid Mesh (weighted)], [100], [181], [57], [0.73], [8,500], [22.84], [31.3x], [$2.6 times 10^(-1)$],
  [2D Grid Mesh (weighted)], [500], [956], [132], [7.68], [>50,000], [595.83], [77.6x+], [$4.5 times 10^0$],
  [Ring + Triangle ($w = 1$)], [20], [21], [19], [0.07], [1,580], [0.57], [8.7x], [$2.6 times 10^(-11)$],
  [Ring + Triangle ($w = 1$)], [100], [101], [99], [0.99], [41,380], [69.69], [70.1x], [$3.8 times 10^0$],
  [Ring + Triangle ($w = 1$)], [500], [501], [499], [21.93], [>50,000], [406.52], [18.5x+], [$9.1 times 10^0$],
)

*Key takeaways:*
- On well-connected expander-like sparse graphs ($d approx 6$), the spectral gap is $O(1)$ so both methods converge quickly; production PCG still beats `0.1.0.0`'s fixed 2,000-iteration Jacobi by $8times$--$10times$ in wall-clock time (e.g., `3.91 ms` vs. `31.26 ms` at $n = 500$), despite including BFS component discovery and `Map` packing inside `solvePotentialsWithConfig`.
- On structured spatial meshes (`2D Grid`) and high-diameter networks (`Ring + Triangle`), `Jacobi-2000` fails completely already at $n = 100$ (residuals $0.26$ and $3.8$), and adaptive Jacobi hits the 50,000-iteration ceiling at $n = 500$ without converging, while PCG reaches $10^(-8)$--$10^(-12)$ residual in `7.68 ms` (132 iterations) and `21.93 ms` (499 iterations).
