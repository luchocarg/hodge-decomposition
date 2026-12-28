{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE FlexibleContexts #-}
{-# LANGUAGE StrictData #-}

-- | Independent dense direct linear-algebra oracle for small graphs (|V| <= 15).
--
-- Deliberately avoids 'Hodge.Math.LinearSolver', 'Hodge.Math.Gauss',
-- 'Hodge.Math.Potential', 'Hodge.Math.Simplicial', 'Hodge.Math.Stokes', and
-- 'Hodge.Math.Decomposition'. Computes exact dense symmetric eigendecompositions
-- via cyclic Jacobi Givens rotations and solves SPD/SPSD systems via the
-- Moore-Penrose pseudoinverse A^+ = sum_{lambda_i > tol} (1/lambda_i) v_i v_i^T.
module Support.DirectOracle
    ( DirectDecomposition(..)
    , symmetricEigen
    , solveDirectPseudoInverse
    , directDecompose
    ) where

import Control.Monad (forM_, when)
import Control.Monad.ST (ST, runST)
import Data.Array.ST (STUArray, newArray, readArray, writeArray)
import Data.List (sortOn)
import qualified Data.Map.Strict as Map
import Hodge.Domain.Types

-- | Reference decomposition produced by the independent dense direct oracle.
data DirectDecomposition = DirectDecomposition
    { directPotentials :: !(Map.Map NodeIdentifier Double)
    , directGradient   :: !(Map.Map EdgeIdentifier Double)
    , directCurl       :: !(Map.Map EdgeIdentifier Double)
    , directHarmonic   :: !(Map.Map EdgeIdentifier Double)
    , directEnergyTot  :: !Double
    , directEnergyGrad :: !Double
    , directEnergyCurl :: !Double
    , directEnergyHarm :: !Double
    } deriving (Show, Eq)

-- | Cyclic Jacobi eigendecomposition for a dense symmetric n x n matrix A.
-- Returns @(eigenvalues, eigenvectorColumns)@ such that @A = V diag(lambda) V^T@.
symmetricEigen :: [[Double]] -> ([Double], [[Double]])
symmetricEigen rows
    | n == 0    = ([], [])
    | n == 1    = ([head (head rows)], [[1.0]])
    | otherwise = runST $ do
        a <- newArray ((0, 0), (n - 1, n - 1)) 0.0 :: ST s (STUArray s (Int, Int) Double)
        v <- newArray ((0, 0), (n - 1, n - 1)) 0.0 :: ST s (STUArray s (Int, Int) Double)
        forM_ (zip [0 .. n - 1] rows) $ \(i, row) -> do
            writeArray v (i, i) 1.0
            forM_ (zip [0 .. n - 1] row) $ \(j, val) ->
                writeArray a (i, j) val

        let matScale = max 1.0 (maximum [ abs val | row <- rows, val <- row ])
            eps = 1e-14 * matScale

            sweep !iter
                | iter >= 120 = return ()
                | otherwise = do
                    maxOff <- goPairs 0 1 0.0
                    when (maxOff > eps) (sweep (iter + 1))

            goPairs !p !q !acc
                | p >= n - 1 = return acc
                | q >= n     = goPairs (p + 1) (p + 2) acc
                | otherwise  = do
                    apq <- readArray a (p, q)
                    let !absApq = abs apq
                        !acc' = max acc absApq
                    when (absApq > eps * 1e-2) $ do
                        app <- readArray a (p, p)
                        aqq <- readArray a (q, q)
                        let !tau = (aqq - app) / (2.0 * apq)
                            !t = if tau >= 0.0
                                 then 1.0 / (tau + sqrt (1.0 + tau * tau))
                                 else -1.0 / (-tau + sqrt (1.0 + tau * tau))
                            !c = 1.0 / sqrt (1.0 + t * t)
                            !s = t * c
                        writeArray a (p, p) (app - t * apq)
                        writeArray a (q, q) (aqq + t * apq)
                        writeArray a (p, q) 0.0
                        writeArray a (q, p) 0.0
                        forM_ [0 .. n - 1] $ \r ->
                            when (r /= p && r /= q) $ do
                                arp <- readArray a (r, p)
                                arq <- readArray a (r, q)
                                let !arp' = c * arp - s * arq
                                    !arq' = s * arp + c * arq
                                writeArray a (r, p) arp'
                                writeArray a (p, r) arp'
                                writeArray a (r, q) arq'
                                writeArray a (q, r) arq'
                        forM_ [0 .. n - 1] $ \r -> do
                            vrp <- readArray v (r, p)
                            vrq <- readArray v (r, q)
                            writeArray v (r, p) (c * vrp - s * vrq)
                            writeArray v (r, q) (s * vrp + c * vrq)
                    goPairs p (q + 1) acc'

        sweep (0 :: Int)
        evals <- mapM (\i -> readArray a (i, i)) [0 .. n - 1]
        evecs <- mapM (\col -> mapM (\row -> readArray v (row, col)) [0 .. n - 1]) [0 .. n - 1]
        return (evals, evecs)
  where
    !n = length rows

-- | Minimum-norm Moore-Penrose pseudoinverse solve @x = A^+ b@ for a dense
-- symmetric positive semi-definite matrix @A@. Automatically enforces the
-- orthogonal complement of @ker(A)@ (e.g., zero-mean gauge per component for L_0).
solveDirectPseudoInverse :: [[Double]] -> [Double] -> [Double]
solveDirectPseudoInverse mat rhs
    | null rhs  = []
    | otherwise =
        let (evals, evecs) = symmetricEigen mat
            maxEval = maximum (0.0 : evals)
            tol = 1e-12 * maxEval
            n = length rhs
            scaledCols =
                [ let coeff = sum (zipWith (*) col rhs) / lam
                  in map (* coeff) col
                | (lam, col) <- zip evals evecs
                , lam > tol
                ]
        in if maxEval <= 0.0 || null scaledCols
           then replicate n 0.0
           else foldr (zipWith (+)) (replicate n 0.0) scaledCols

-- | Independent dense direct three-term Hodge decomposition for small graphs.
directDecompose :: ComputationalGraph -> DirectDecomposition
directDecompose (ComputationalGraph adjMap) =
    let nodes = Map.keys adjMap
        !n = length nodes
        nodeIdx = Map.fromList (zip nodes [0 .. n - 1])

        edges = sortOn edgeIdentifier (concat (Map.elems adjMap))
        !m = length edges
        edgeIdx = Map.fromList (zip (map edgeIdentifier edges) [0 .. m - 1])

        -- 1. Build dense D_0 (m x n), W, f, L_0 = D_0^T W D_0, b_0 = D_0^T W f
        d0Rows :: [[Double]]
        d0Rows =
            [ let iu = nodeIdx Map.! sourceNode e
                  iv = nodeIdx Map.! destinationNode e
              in [ if iu == iv then 0.0
                   else if j == iu then 1.0
                   else if j == iv then -1.0
                   else 0.0
                 | j <- [0 .. n - 1]
                 ]
            | e <- edges
            ]

        ws = map edgeWeight edges
        fs = map currentFlow edges
        wfs = zipWith (*) ws fs

        b0 =
            [ sum [ (row !! i) * wf | (row, wf) <- zip d0Rows wfs ]
            | i <- [0 .. n - 1]
            ]

        l0 =
            [ [ sum [ w * (row !! i) * (row !! j) | (row, w) <- zip d0Rows ws ]
              | j <- [0 .. n - 1]
              ]
            | i <- [0 .. n - 1]
            ]

        phiVec = solveDirectPseudoInverse l0 b0
        potMap = Map.fromList (zip nodes phiVec)

        gradVec =
            [ sum (zipWith (*) row phiVec)
            | row <- d0Rows
            ]

        -- 2. Enumerate simple 3-cliques independently and build dense D_1 (t x m)
        simplePairs :: Map.Map (NodeIdentifier, NodeIdentifier) (Int, Double)
        simplePairs =
            let grouped = foldr insertPair Map.empty edges
                insertPair e acc =
                    let u = sourceNode e
                        v = destinationNode e
                    in if u == v then acc
                       else Map.insertWith (++) (min u v, max u v) [e] acc
                onlySimple [e] =
                    let ei = edgeIdx Map.! edgeIdentifier e
                        sgn = if sourceNode e < destinationNode e then 1.0 else -1.0
                    in Just (ei, sgn)
                onlySimple _ = Nothing
            in Map.mapMaybe onlySimple grouped

        triangles =
            [ (eAB, sAB, eBC, sBC, eAC, negate sAC)
            | a <- nodes
            , b <- nodes, b > a
            , Just (eAB, sAB) <- [Map.lookup (a, b) simplePairs]
            , c <- nodes, c > b
            , Just (eBC, sBC) <- [Map.lookup (b, c) simplePairs]
            , Just (eAC, sAC) <- [Map.lookup (a, c) simplePairs]
            ]

        d1Rows :: [[Double]]
        d1Rows =
            [ [ if ei == eAB then sAB
                else if ei == eBC then sBC
                else if ei == eAC then sCA
                else 0.0
              | ei <- [0 .. m - 1]
              ]
            | (eAB, sAB, eBC, sBC, eAC, sCA) <- triangles
            ]

        b1 = [ sum (zipWith (*) row fs) | row <- d1Rows ]
        invWs = map (1.0 /) ws

        l2 =
            [ [ sum [ invW * aVal * bVal | (aVal, bVal, invW) <- zip3 rowI rowJ invWs ]
              | rowJ <- d1Rows
              ]
            | rowI <- d1Rows
            ]

        psiVec = solveDirectPseudoInverse l2 b1

        curlVec =
            if null d1Rows
            then replicate m 0.0
            else
                [ (1.0 / w) * sum [ (row !! ei) * psi | (row, psi) <- zip d1Rows psiVec ]
                | (ei, w) <- zip [0 .. m - 1] ws
                ]

        harmVec = zipWith3 (\f g c -> f - g - c) fs gradVec curlVec

        eids = map edgeIdentifier edges
        wNormSq xs = sum (zipWith (\w x -> w * x * x) ws xs)
    in DirectDecomposition
        { directPotentials = potMap
        , directGradient   = Map.fromList (zip eids gradVec)
        , directCurl       = Map.fromList (zip eids curlVec)
        , directHarmonic   = Map.fromList (zip eids harmVec)
        , directEnergyTot  = wNormSq fs
        , directEnergyGrad = wNormSq gradVec
        , directEnergyCurl = wNormSq curlVec
        , directEnergyHarm = wNormSq harmVec
        }
