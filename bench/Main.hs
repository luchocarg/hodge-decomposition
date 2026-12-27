{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE FlexibleContexts #-}

-- | Lightweight PCG vs. Jacobi benchmark for L_0 potential resolution.
-- Uses only boot/existing packages (base, array, containers, random, Engine).
module Main where

import Control.Exception (evaluate)
import Data.Array.ST (newArray, readArray, runSTUArray, writeArray)
import Data.Array.Unboxed (UArray, (!), listArray)
import Data.List (foldl')
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import GHC.Clock (getMonotonicTimeNSec)
import System.Random (StdGen, mkStdGen, randomR)
import Text.Printf (printf)

import qualified Hodge.Domain.Types as Dom
import qualified Hodge.Math.Gauss as Gauss
import Hodge.Math.LinearSolver (projectZeroMean, vecNormInf, vecSub)
import qualified Hodge.Math.Potential as Potential

data BenchCase = BenchCase
    { bcName  :: !String
    , bcNodes :: !Int
    , bcGraph :: !Dom.ComputationalGraph
    , bcReps  :: !Int
    }

data JacobiOutcome = JacobiOutcome
    { jacIters     :: !Int
    , jacConverged :: !Bool
    , jacResInf    :: !Double
    }

main :: IO ()
main = do
    putStrLn "============================================================================================================================"
    putStrLn "  Hodge Engine 0.2.0.0 — Lightweight Benchmark: PCG (0.2.0.0) vs. Jacobi Relaxation (0.1.0.0)"
    putStrLn "  Tolerance: 1e-10 (relative L_inf) | Jacobi-adaptive cap: 50,000 iters | Jacobi-2000: fixed 2,000 iters"
    putStrLn "============================================================================================================================"
    putStrLn ""
    putStrLn $ printf "%-26s %5s %6s | %7s %9s %9s | %10s %9s %9s | %9s %9s"
        "Graph Family" "n" "m"
        "PCG it" "PCG ms" "PCG res"
        "Jac(tol)it" "Jac ms" "Speedup"
        "Jac2k res" "Jac2k ms"
    putStrLn (replicate 122 '-')

    let cases =
            [ BenchCase "Sparse Weighted (d~6)"    20  (genSparseGraph 42  20   40 (0.5, 5.0)) 50
            , BenchCase "Sparse Weighted (d~6)"   100  (genSparseGraph 42 100  200 (0.5, 5.0)) 20
            , BenchCase "Sparse Weighted (d~6)"   500  (genSparseGraph 42 500 1000 (0.5, 5.0)) 10
            , BenchCase "2D Grid Mesh (weighted)"  20  (genGridGraph 7   4  5 (0.5, 3.0))      50
            , BenchCase "2D Grid Mesh (weighted)" 100  (genGridGraph 7  10 10 (0.5, 3.0))      20
            , BenchCase "2D Grid Mesh (weighted)" 500  (genGridGraph 7  20 25 (0.5, 3.0))       5
            , BenchCase "Ring + Triangle (w=1)"    20  (genRingGraph 99  20)                   50
            , BenchCase "Ring + Triangle (w=1)"   100  (genRingGraph 99 100)                   10
            , BenchCase "Ring + Triangle (w=1)"   500  (genRingGraph 99 500)                    3
            ]

    mapM_ runBenchCase cases
    putStrLn ""

{-# NOINLINE benchPcgOnce #-}
benchPcgOnce :: Dom.SolverConfig
             -> Dom.ComputationalGraph
             -> Map.Map Dom.NodeIdentifier Dom.FlowAmount
             -> Int
             -> IO Dom.SolverDiagnostics
benchPcgOnce cfg graph divMap !_salt = do
    let sol = Potential.solvePotentialsWithConfig cfg graph divMap
        !checksum = Map.foldl' (\acc v -> acc + v) 0.0 (Potential.potentialMap sol)
    _ <- evaluate checksum
    evaluate (Potential.potentialSolverDiagnostics sol)

{-# NOINLINE benchJacobiFixedOnce #-}
benchJacobiFixedOnce :: Int -> Int
                     -> UArray Int Int -> UArray Int Int -> UArray Int Double
                     -> UArray Int Double -> UArray Int Double -> Int -> Int
                     -> IO JacobiOutcome
benchJacobiFixedOnce n m edgeU edgeV edgeW diagArr rhsArr iters !_salt = do
    let !out = solveJacobiFixed n m edgeU edgeV edgeW diagArr rhsArr iters
    _ <- evaluate (jacResInf out)
    return out

{-# NOINLINE benchJacobiTolOnce #-}
benchJacobiTolOnce :: Int -> Int
                   -> UArray Int Int -> UArray Int Int -> UArray Int Double
                   -> UArray Int Double -> UArray Int Double -> Double -> Int -> Int
                   -> IO JacobiOutcome
benchJacobiTolOnce n m edgeU edgeV edgeW diagArr rhsArr tol maxIters !_salt = do
    let !out = solveJacobiTol n m edgeU edgeV edgeW diagArr rhsArr tol maxIters
    _ <- evaluate (jacResInf out)
    return out

timeAction :: Int -> (Int -> IO a) -> IO (Double, a)
timeAction reps action = do
    _ <- action 0 -- warmup
    t0 <- getMonotonicTimeNSec
    let go !i
            | i >= reps = action i
            | otherwise = action i >> go (i + 1)
    res <- go 1
    t1 <- getMonotonicTimeNSec
    let !avgMs = fromIntegral (t1 - t0) / (1e6 * fromIntegral reps)
    return (avgMs, res)

runBenchCase :: BenchCase -> IO ()
runBenchCase bc = do
    let graph@(Dom.ComputationalGraph adjMap) = bcGraph bc
        !n = bcNodes bc
        !m = length (concat (Map.elems adjMap))
        !divMap = Gauss.calculateDivergences graph
        !cfg = Dom.defaultSolverConfig
        !tol = Dom.solverTolerance cfg
        !reps = bcReps bc

    _ <- evaluate (Map.foldl' (\acc v -> acc + v) 0.0 divMap)

    -- 1. Production PCG (0.2.0.0)
    (pcgMs, pcgDiag) <- timeAction reps (benchPcgOnce cfg graph divMap)

    -- Pre-pack flat arrays for apples-to-apples Jacobi baseline
    let (!edgeU, !edgeV, !edgeW, !diagArr, !rhsArr) = packL0Arrays n adjMap divMap

    -- 2. Fixed-2000 Jacobi (0.1.0.0 baseline, weighted & zero-mean projected)
    let jac2kReps = max 1 (reps `div` 4)
    (jac2kMs, jac2kOut) <- timeAction jac2kReps
        (benchJacobiFixedOnce n m edgeU edgeV edgeW diagArr rhsArr 2000)

    -- 3. Adaptive Jacobi to same tol 1e-10 (capped at 50,000 iters)
    let jacTolReps = max 1 (reps `div` 10)
    (jacTolMs, jacTolOut) <- timeAction jacTolReps
        (benchJacobiTolOnce n m edgeU edgeV edgeW diagArr rhsArr tol 50000)

    let jacItStr = if jacConverged jacTolOut
                   then show (jacIters jacTolOut)
                   else ">" ++ show (jacIters jacTolOut)
        speedupStr = if pcgMs > 0
                     then printf "%.1fx" (jacTolMs / pcgMs) ++ (if jacConverged jacTolOut then "" else "+")
                     else "-"

    putStrLn $ printf "%-26s %5d %6d | %7d %7.3fms %9.1e | %10s %7.3fms %9s | %9.1e %7.3fms"
        (bcName bc) n m
        (Dom.solverIterations pcgDiag) pcgMs (Dom.solverResidualInf pcgDiag)
        jacItStr jacTolMs speedupStr
        (jacResInf jac2kOut) jac2kMs

-- ============================================================================
-- Weighted Jacobi Solver (UArray, fair comparison against UArray PCG)
-- ============================================================================

packL0Arrays :: Int
             -> Map.Map Dom.NodeIdentifier [Dom.InternalEdge]
             -> Map.Map Dom.NodeIdentifier Dom.FlowAmount
             -> (UArray Int Int, UArray Int Int, UArray Int Double, UArray Int Double, UArray Int Double)
packL0Arrays n adjMap divMap =
    let nodes = Map.keys adjMap
        idxMap = Map.fromList (zip nodes [0 .. n - 1])
        edges =
            [ (iu, iv, Dom.edgeWeight e)
            | u <- nodes
            , e <- Map.findWithDefault [] u adjMap
            , let v = Dom.destinationNode e
            , u /= v
            , Just iu <- [Map.lookup u idxMap]
            , Just iv <- [Map.lookup v idxMap]
            ]
        !m = length edges
        edgeU = listArray (0, m - 1) [ iu | (iu, _, _) <- edges ]
        edgeV = listArray (0, m - 1) [ iv | (_, iv, _) <- edges ]
        edgeW = listArray (0, m - 1) [ w  | (_, _, w)  <- edges ]
        diagArr = runSTUArray $ do
            arr <- newArray (0, n - 1) 0.0
            let go !ei
                    | ei >= m   = return ()
                    | otherwise = do
                        let !iu = edgeU ! ei
                            !iv = edgeV ! ei
                            !w  = edgeW ! ei
                        du <- readArray arr iu
                        writeArray arr iu (du + w)
                        dv <- readArray arr iv
                        writeArray arr iv (dv + w)
                        go (ei + 1)
            go 0
            return arr
        rhsArr = listArray (0, n - 1) [ Map.findWithDefault 0.0 u divMap | u <- nodes ]
    in (edgeU, edgeV, edgeW, diagArr, rhsArr)

applyL0 :: Int -> Int -> UArray Int Int -> UArray Int Int -> UArray Int Double
        -> UArray Int Double -> UArray Int Double
applyL0 !n !m edgeU edgeV edgeW x = runSTUArray $ do
    y <- newArray (0, n - 1) 0.0
    let go !ei
            | ei >= m   = return ()
            | otherwise = do
                let !iu = edgeU ! ei
                    !iv = edgeV ! ei
                    !w  = edgeW ! ei
                    !diff = w * ((x ! iu) - (x ! iv))
                yu <- readArray y iu
                writeArray y iu (yu + diff)
                yv <- readArray y iv
                writeArray y iv (yv - diff)
                go (ei + 1)
    go 0
    return y

jacobiStep :: Int -> Int -> UArray Int Int -> UArray Int Int -> UArray Int Double
           -> UArray Int Double -> UArray Int Double -> UArray Int Double -> UArray Int Double
jacobiStep !n !m edgeU edgeV edgeW diagArr rhsArr phi = runSTUArray $ do
    acc <- newArray (0, n - 1) 0.0
    let initRhs !i
            | i >= n    = return ()
            | otherwise = writeArray acc i (rhsArr ! i) >> initRhs (i + 1)
    initRhs 0
    let accumNbrs !ei
            | ei >= m   = return ()
            | otherwise = do
                let !iu = edgeU ! ei
                    !iv = edgeV ! ei
                    !w  = edgeW ! ei
                au <- readArray acc iu
                writeArray acc iu (au + w * (phi ! iv))
                av <- readArray acc iv
                writeArray acc iv (av + w * (phi ! iu))
                accumNbrs (ei + 1)
    accumNbrs 0
    let divDiag !i
            | i >= n    = return ()
            | otherwise = do
                val <- readArray acc i
                let !d = diagArr ! i
                writeArray acc i (if d > 1e-30 then val / d else 0.0)
                divDiag (i + 1)
    divDiag 0
    return acc

solveJacobiFixed :: Int -> Int -> UArray Int Int -> UArray Int Int -> UArray Int Double
                 -> UArray Int Double -> UArray Int Double -> Int -> JacobiOutcome
solveJacobiFixed !n !m edgeU edgeV edgeW diagArr rhsArr !iters =
    let !phi0 = listArray (0, n - 1) (replicate n 0.0)
        !phiFinal = projectZeroMean (go 0 phi0)
        !res = vecNormInf (vecSub rhsArr (applyL0 n m edgeU edgeV edgeW phiFinal))
    in JacobiOutcome iters (res <= 1e-10 * max 1.0 (vecNormInf rhsArr)) res
  where
    go !k !phi
        | k >= iters = phi
        | otherwise  =
            let !phi' = jacobiStep n m edgeU edgeV edgeW diagArr rhsArr phi
            in go (k + 1) phi'

solveJacobiTol :: Int -> Int -> UArray Int Int -> UArray Int Int -> UArray Int Double
               -> UArray Int Double -> UArray Int Double -> Double -> Int -> JacobiOutcome
solveJacobiTol !n !m edgeU edgeV edgeW diagArr rhsArr !tol !maxIters =
    let !rhsInf = vecNormInf rhsArr
        !target = tol * max 1.0 rhsInf
        !phi0 = listArray (0, n - 1) (replicate n 0.0)
    in go 0 phi0 target
  where
    go !k !phi !target
        | k >= maxIters =
            let !phiP = projectZeroMean phi
                !res = vecNormInf (vecSub rhsArr (applyL0 n m edgeU edgeV edgeW phiP))
            in JacobiOutcome k (res <= target) res
        | otherwise =
            let !phi' = jacobiStep n m edgeU edgeV edgeW diagArr rhsArr phi
                !k' = k + 1
            in if k' `mod` 20 == 0
               then
                   let !phiP = projectZeroMean phi'
                       !res = vecNormInf (vecSub rhsArr (applyL0 n m edgeU edgeV edgeW phiP))
                   in if res <= target
                      then JacobiOutcome k' True res
                      else go k' phiP target
               else go k' phi' target

-- ============================================================================
-- Deterministic Graph Generators
-- ============================================================================

genSparseGraph :: Int -> Int -> Int -> (Double, Double) -> Dom.ComputationalGraph
genSparseGraph seed n extraEdges wRange =
    let g0 = mkStdGen seed
        (treePairs, g1) = buildTree 2 [] g0
        treeSet = Set.fromList [ (min u v, max u v) | (u, v) <- treePairs ]
        (chordPairs, g2) = addChords extraEdges treeSet [] g1
        (edges, _) = assignWeightsAndFlows 1 (treePairs ++ chordPairs) wRange g2
        base = Map.fromList [ (Dom.NodeIdentifier i, []) | i <- [1..n] ]
        adj = foldl' (\acc e -> Map.insertWith (++) (Dom.sourceNode e) [e] acc) base edges
    in Dom.ComputationalGraph adj
  where
    buildTree !i acc g
        | i > n     = (acc, g)
        | otherwise =
            let (p, g') = randomR (1, i - 1) g
            in buildTree (i + 1) ((p, i) : acc) g'

    addChords 0 _ acc g = (acc, g)
    addChords !remEdges seen acc g =
        let (u, g1) = randomR (1, n) g
            (v, g2) = randomR (1, n) g1
            key = (min u v, max u v)
        in if u == v || Set.member key seen
           then addChords remEdges seen acc g2
           else addChords (remEdges - 1) (Set.insert key seen) ((u, v) : acc) g2

-- | Weighted 2D grid (rows x cols) plus one diagonal chord (breaks bipartiteness).
genGridGraph :: Int -> Int -> Int -> (Double, Double) -> Dom.ComputationalGraph
genGridGraph seed rows cols wRange =
    let n = rows * cols
        nodeOf r c = r * cols + c + 1
        horiz = [ (nodeOf r c, nodeOf r (c + 1)) | r <- [0 .. rows - 1], c <- [0 .. cols - 2] ]
        vert  = [ (nodeOf r c, nodeOf (r + 1) c) | r <- [0 .. rows - 2], c <- [0 .. cols - 1] ]
        diag  = [ (nodeOf 0 0, nodeOf 1 1) ] -- breaks 2-colorability so undamped Jacobi converges
        (edges, _) = assignWeightsAndFlows 1 (horiz ++ vert ++ diag) wRange (mkStdGen seed)
        base = Map.fromList [ (Dom.NodeIdentifier i, []) | i <- [1..n] ]
        adj = foldl' (\acc e -> Map.insertWith (++) (Dom.sourceNode e) [e] acc) base edges
    in Dom.ComputationalGraph adj

-- | High-diameter cycle 1->2->...->n->1 plus one triangle chord (1,3).
genRingGraph :: Int -> Int -> Dom.ComputationalGraph
genRingGraph seed n =
    let ringPairs = [ (i, if i == n then 1 else i + 1) | i <- [1..n] ]
        triChord  = [ (1, 3) ] -- breaks bipartiteness while preserving O(n^2) condition number
        (edges, _) = assignWeightsAndFlows 1 (ringPairs ++ triChord) (1.0, 1.0) (mkStdGen seed)
        base = Map.fromList [ (Dom.NodeIdentifier i, []) | i <- [1..n] ]
        adj = foldl' (\acc e -> Map.insertWith (++) (Dom.sourceNode e) [e] acc) base edges
    in Dom.ComputationalGraph adj

assignWeightsAndFlows :: Int -> [(Int, Int)] -> (Double, Double) -> StdGen -> ([Dom.InternalEdge], StdGen)
assignWeightsAndFlows _ [] _ g = ([], g)
assignWeightsAndFlows !eid ((u, v):rest) wRange g =
    let (f, g1) = randomR (-50.0, 50.0) g
        (w, g2) = if fst wRange == snd wRange then (fst wRange, g1) else randomR wRange g1
        edge = Dom.InternalEdge
            (Dom.EdgeIdentifier eid)
            (Dom.NodeIdentifier u)
            (Dom.NodeIdentifier v)
            f
            w
        (more, g3) = assignWeightsAndFlows (eid + 1) rest wRange g2
    in (edge : more, g3)
