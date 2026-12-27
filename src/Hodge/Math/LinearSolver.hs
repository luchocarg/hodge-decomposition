{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE FlexibleContexts #-}
{-# LANGUAGE StrictData #-}

module Hodge.Math.LinearSolver
    ( SparseSymOperator(..)
    , PCGResult(..)
    , solvePCG
    , projectZeroMean
    , vecZero
    , vecDot
    , vecNorm2
    , vecNormInf
    , vecSub
    , vecAxpy
    ) where

import Data.Array.ST (newArray, runSTUArray, writeArray)
import Data.Array.Unboxed (UArray, (!), bounds, listArray)
import Hodge.Domain.Types (SolverConfig(..), SolverDiagnostics(..), zeroSolverDiagnostics)
import Hodge.Domain.Validation (isFiniteDouble)

-- | Matrix-free symmetric positive semi-definite (SPSD) linear operator
-- over dense 0-based unboxed vectors of length 'opSize'.
data SparseSymOperator = SparseSymOperator
    { opSize    :: !Int
    , opDiag    :: !(UArray Int Double)
    , opApply   :: UArray Int Double -> UArray Int Double
    , opProject :: Maybe (UArray Int Double -> UArray Int Double)
    }

-- | Solution vector and convergence diagnostics produced by 'solvePCG'.
data PCGResult = PCGResult
    { pcgSolution    :: !(UArray Int Double)
    , pcgDiagnostics :: !SolverDiagnostics
    } deriving (Show, Eq)

-- | Orthogonal projection onto the zero-mean subspace 1^\perp.
projectZeroMean :: UArray Int Double -> UArray Int Double
projectZeroMean v =
    let !n = arrayLen v
    in if n <= 0
       then v
       else
           let !meanVal = vecSum v / fromIntegral n
           in runSTUArray $ do
               arr <- newArray (0, n - 1) 0.0
               let go !i
                       | i >= n    = return ()
                       | otherwise = do
                           writeArray arr i (v ! i - meanVal)
                           go (i + 1)
               go 0
               return arr

-- | Preconditioned Conjugate Gradient (PCG) for sparse SPSD operators
-- using diagonal (optionally projected) preconditioning M^{-1} = P D^{-1} P.
solvePCG :: SolverConfig
         -> SparseSymOperator
         -> UArray Int Double
         -> PCGResult
solvePCG cfg op b
    | n <= 0 =
        PCGResult (listArray (0, -1) []) zeroSolverDiagnostics
    | otherwise =
        let !tol = solverTolerance cfg
            !maxIter = maybe (max 500 (2 * n)) id (solverMaxIterations cfg)
            !bProj = applyProj b
            !bNorm2 = vecNorm2 bProj
            !bNormInf = vecNormInf bProj
            !stopL2 = tol * max 1.0 bNorm2
            !x0 = vecZero n
        in if bNorm2 <= stopL2 || bNormInf <= tol
           then finalize x0 0 stopL2 tol
           else
               let !r0 = bProj
                   !z0 = applyPrecond r0
                   !p0 = z0
                   !gamma0 = vecDot r0 z0
                   !r0NormSq = vecDot r0 r0
               in if not (isFiniteDouble gamma0) || gamma0 <= 1e-30 * r0NormSq
                  then finalize x0 0 stopL2 tol
                  else loop maxIter stopL2 tol 0 x0 r0 p0 gamma0
  where
    !n = opSize op
    !diag = opDiag op

    applyProj :: UArray Int Double -> UArray Int Double
    applyProj v = case opProject op of
        Just proj -> proj v
        Nothing   -> v

    applyPrecond :: UArray Int Double -> UArray Int Double
    applyPrecond r =
        let !scaled = runSTUArray $ do
                arr <- newArray (0, n - 1) 0.0
                let go !i
                        | i >= n    = return ()
                        | otherwise = do
                            let !d = diag ! i
                                !val = if abs d > 1e-30 then (r ! i) / d else 0.0
                            writeArray arr i val
                            go (i + 1)
                go 0
                return arr
        in applyProj scaled

    loop :: Int
         -> Double
         -> Double
         -> Int
         -> UArray Int Double
         -> UArray Int Double
         -> UArray Int Double
         -> Double
         -> PCGResult
    loop !maxIter !stopL2 !tol !k !x !r !p !gamma
        | k >= maxIter = finalize x k stopL2 tol
        | otherwise =
            let !q = opApply op p
                !delta = vecDot p q
                !pNormSq = vecDot p p
            in if not (isFiniteDouble delta) || delta <= 1e-30 * pNormSq
               then finalize x k stopL2 tol
               else
                   let !alpha = gamma / delta
                       !x' = vecAxpy alpha p x
                       !r' = vecAxpy (-alpha) q r
                       !rNorm2 = vecNorm2 r'
                       !rNormInf = vecNormInf r'
                       !k' = k + 1
                   in if rNorm2 <= stopL2 || rNormInf <= tol
                      then finalize x' k' stopL2 tol
                      else
                          let !z' = applyPrecond r'
                              !gamma' = vecDot r' z'
                          in if not (isFiniteDouble gamma') || gamma' <= 0.0
                             then finalize x' k' stopL2 tol
                             else
                                 let !beta = gamma' / gamma
                                     !p' = vecAxpy beta p z'
                                 in loop maxIter stopL2 tol k' x' r' p' gamma'

    -- Recompute the true residual r_final = b - A x_final for unbiased diagnostics.
    finalize :: UArray Int Double -> Int -> Double -> Double -> PCGResult
    finalize !xRaw !iters !stopL2 !tol =
        let !xFinal = applyProj xRaw
            !ax = opApply op xFinal
            !rFinal = vecSub b ax
            !resL2 = vecNorm2 rFinal
            !resInf = vecNormInf rFinal
            !isConv = isFiniteDouble resL2
                   && isFiniteDouble resInf
                   && (resL2 <= stopL2 || resInf <= tol)
            !diags = SolverDiagnostics
                { solverIterations  = iters
                , solverConverged   = isConv
                , solverResidualInf = resInf
                , solverResidualL2  = resL2
                }
        in PCGResult xFinal diags

-- | Creates a zero-initialized vector of length @n@.
vecZero :: Int -> UArray Int Double
vecZero n
    | n <= 0    = listArray (0, -1) []
    | otherwise = runSTUArray $ newArray (0, n - 1) 0.0

-- | Euclidean inner product of two equal-length 0-based vectors.
vecDot :: UArray Int Double -> UArray Int Double -> Double
vecDot a b = go 0 0.0
  where
    !n = arrayLen a
    go !i !acc
        | i >= n    = acc
        | otherwise = go (i + 1) (acc + (a ! i) * (b ! i))

-- | Euclidean L2 norm.
vecNorm2 :: UArray Int Double -> Double
vecNorm2 v = sqrt (vecDot v v)

-- | Infinity (maximum absolute) norm.
vecNormInf :: UArray Int Double -> Double
vecNormInf v = go 0 0.0
  where
    !n = arrayLen v
    go !i !acc
        | i >= n    = acc
        | otherwise = go (i + 1) (max acc (abs (v ! i)))

-- | Component-wise difference @a - b@.
vecSub :: UArray Int Double -> UArray Int Double -> UArray Int Double
vecSub a b =
    let !n = arrayLen a
    in if n <= 0
       then listArray (0, -1) []
       else runSTUArray $ do
           arr <- newArray (0, n - 1) 0.0
           let go !i
                   | i >= n    = return ()
                   | otherwise = do
                       writeArray arr i ((a ! i) - (b ! i))
                       go (i + 1)
           go 0
           return arr

-- | Computes @alpha * x + y@.
vecAxpy :: Double -> UArray Int Double -> UArray Int Double -> UArray Int Double
vecAxpy !alpha x y =
    let !n = arrayLen y
    in if n <= 0
       then listArray (0, -1) []
       else runSTUArray $ do
           arr <- newArray (0, n - 1) 0.0
           let go !i
                   | i >= n    = return ()
                   | otherwise = do
                       writeArray arr i (alpha * (x ! i) + (y ! i))
                       go (i + 1)
           go 0
           return arr

vecSum :: UArray Int Double -> Double
vecSum v = go 0 0.0
  where
    !n = arrayLen v
    go !i !acc
        | i >= n    = acc
        | otherwise = go (i + 1) (acc + (v ! i))

arrayLen :: UArray Int Double -> Int
arrayLen arr =
    let (lo, hi) = bounds arr
    in if hi < lo then 0 else hi - lo + 1
