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
