module Hodge.Math.LinearSolverSpec (tests) where

import Data.Array.Unboxed (UArray, (!), listArray)
import Test.QuickCheck
import Hodge.Domain.Types
import Hodge.Math.LinearSolver

checkAssert :: String -> Bool -> IO Bool
checkAssert label cond = do
    putStrLn $ (if cond then "  [OK] " else "  [FAIL] ") ++ label
    return cond

-- | Dense symmetric matrix-vector multiply for small test operators.
denseApply :: Int -> [[Double]] -> UArray Int Double -> UArray Int Double
denseApply n rows x =
    listArray (0, n - 1) [ sum [ aij * (x ! j) | (j, aij) <- zip [0..] row ] | row <- rows ]

-- | 1D tridiagonal SPD matrix (2 on diagonal, -1 on off-diagonals).
tridiagSPD :: Int -> SparseSymOperator
tridiagSPD n = SparseSymOperator
    { opSize = n
    , opDiag = listArray (0, n - 1) (replicate n 2.0)
    , opApply = \x -> listArray (0, n - 1)
        [ 2.0 * (x ! i)
          - (if i > 0 then x ! (i - 1) else 0.0)
          - (if i < n - 1 then x ! (i + 1) else 0.0)
        | i <- [0 .. n - 1]
        ]
    , opProject = Nothing
    }

prop_spdTridiagResidual :: Property
prop_spdTridiagResidual =
    forAll (choose (2, 80)) $ \n ->
    forAll (vectorOf n (choose (-50.0, 50.0))) $ \bs ->
        let op = tridiagSPD n
            b = listArray (0, n - 1) bs
            PCGResult x diags = solvePCG defaultSolverConfig op b
            res = vecSub b (opApply op x)
            resInf = vecNormInf res
            bInf = vecNormInf b
            tol = 1e-8 * max 1.0 bInf
        in counterexample ("PCG failed on SPD tridiag n=" ++ show n ++ " diags=" ++ show diags) $
            solverConverged diags && resInf < tol

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.Math.LinearSolver] Verifying PCG..."

    -- 1. Zero RHS returns zero solution in 0 iterations
    let opZero = tridiagSPD 5
        bZero = vecZero 5
        PCGResult xZero dZero = solvePCG defaultSolverConfig opZero bZero
    c1 <- checkAssert "Zero RHS converges in 0 iterations" $
        solverConverged dZero && solverIterations dZero == 0 && vecNormInf xZero == 0.0

    -- 2. Singular K4-like 4x4 L2 matrix: 3 on diag, -1 off-diag (nullspace spanned by [1,1,1,1])
    let k4Rows =
            [ [ 3, -1, -1, -1]
            , [-1,  3, -1, -1]
            , [-1, -1,  3, -1]
            , [-1, -1, -1,  3]
            ]
        k4Op = SparseSymOperator
            { opSize    = 4
            , opDiag    = listArray (0, 3) [3.0, 3.0, 3.0, 3.0]
            , opApply   = denseApply 4 k4Rows
            , opProject = Nothing
            }
        -- Consistent RHS in im(L2) = 1^\perp
        k4Rhs = listArray (0, 3) [6.0, -2.0, -4.0, 0.0]
        PCGResult k4Sol k4Diags = solvePCG defaultSolverConfig k4Op k4Rhs
        k4ResInf = vecNormInf (vecSub k4Rhs (opApply k4Op k4Sol))
    c2 <- checkAssert "Singular SPSD system (K4 L2) with consistent RHS converges" $
        solverConverged k4Diags && k4ResInf < 1e-9

    -- 3. Projected SPSD Laplacian with zero-mean gauge
    let lapRows =
            [ [ 3, -1, -2]
            , [-1,  5, -4]
            , [-2, -4,  6]
            ]
        lapOp = SparseSymOperator
            { opSize    = 3
            , opDiag    = listArray (0, 2) [3.0, 5.0, 6.0]
            , opApply   = denseApply 3 lapRows
            , opProject = Just projectZeroMean
            }
        lapRhs = listArray (0, 2) [3.0, -1.0, -2.0]
        PCGResult lapSol lapDiags = solvePCG defaultSolverConfig lapOp lapRhs
        lapResInf = vecNormInf (vecSub lapRhs (opApply lapOp lapSol))
        lapMean = abs ((lapSol ! 0) + (lapSol ! 1) + (lapSol ! 2))
    c3 <- checkAssert "Projected SPSD system satisfies zero-mean gauge and residual" $
        solverConverged lapDiags && lapResInf < 1e-9 && lapMean < 1e-12

    -- 4. Exact small iteration cap reports non-convergence honestly
    let tightCfg = SolverConfig 1e-12 (Just 1)
        bigOp = tridiagSPD 40
        bigRhs = listArray (0, 39) [ fromIntegral i | i <- [1 .. 40 :: Int] ]
        PCGResult _ bigDiags = solvePCG tightCfg bigOp bigRhs
    c4 <- checkAssert "Insufficient maxIterations reports converged=False" $
        not (solverConverged bigDiags) && solverIterations bigDiags == 1

    putStrLn "  QuickCheck: SPD tridiagonal residual ||Ax - b||_inf"
    q1 <- isSuccess <$> quickCheckResult prop_spdTridiagResidual

    return $ and [c1, c2, c3, c4, q1]
