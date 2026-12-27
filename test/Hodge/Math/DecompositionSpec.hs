module Hodge.Math.DecompositionSpec (tests) where

import Data.Array.Unboxed (listArray)
import qualified Data.Map.Strict as Map
import Test.QuickCheck
import Hodge.Domain.Types
import Support.Generators (genDisconnectedGraph, genWeightedGraph)
import Hodge.Math.Decomposition (decompose)
import Hodge.Math.Gauss (calculateDivergences)
import Hodge.Math.LinearSolver (vecNormInf)
import Hodge.Math.Simplicial (SimplicialComplex(..), applyD1, buildSimplicialComplex)

-- | Three-term reconstruction: f == f_grad + f_curl + f_harm.
prop_threeTermReconstruction :: ComputationalGraph -> Property
prop_threeTermReconstruction graph@(ComputationalGraph adjMap) =
    let simResult = decompose graph
        resultsMap = Map.fromList [ (resultEdgeIdentifier r, r) | r <- edgeResults simResult ]
        checkEdge edge =
            let eid = edgeIdentifier edge
                original = currentFlow edge
            in case Map.lookup eid resultsMap of
                Nothing -> False
                Just res ->
                    let reconstructed = gradientComponent res + curlComponent res + harmonicComponent res
                    in abs (reconstructed - original) < 1e-9
        allEdges = concat (Map.elems adjMap)
    in counterexample "Three-term Hodge decomposition failed reconstruction" $
        all checkEdge allEdges

-- | Pairwise W-orthogonality and Pythagorean Energy Law across all three terms.
prop_threeTermOrthogonalityAndEnergy :: ComputationalGraph -> Property
prop_threeTermOrthogonalityAndEnergy graph =
    let simResult = decompose graph
        ers = edgeResults simResult
        eb = energyBreakdown simResult
        eTot = totalEnergy eb
        eSum = gradientEnergy eb + curlEnergy eb + harmonicEnergy eb
        ipGC = sum [ resultEdgeWeight r * gradientComponent r * curlComponent r | r <- ers ]
        ipGH = sum [ resultEdgeWeight r * gradientComponent r * harmonicComponent r | r <- ers ]
        ipCH = sum [ resultEdgeWeight r * curlComponent r * harmonicComponent r | r <- ers ]
        tol = 1e-7 * max 1.0 eTot
        ratioSum = gradientRatio eb + curlRatio eb + harmonicRatio eb
        ratiosOk = if eTot > 0.0 then abs (ratioSum - 1.0) < 1e-8 else ratioSum == 0.0
    in counterexample ("3-term orthogonality/energy failed: <g,c>=" ++ show ipGC
                       ++ ", <g,h>=" ++ show ipGH
                       ++ ", <c,h>=" ++ show ipCH
                       ++ ", total=" ++ show eTot
                       ++ ", sum=" ++ show eSum
                       ++ ", orthErr=" ++ show (orthogonalityError simResult)) $
        abs ipGC < tol
        && abs ipGH < tol
        && abs ipCH < tol
        && abs (eTot - eSum) < tol
        && orthogonalityError simResult < 1e-7
        && ratiosOk

-- | Harmonic component must be simultaneously divergence-free and curl-free.
prop_harmonicDoublyFree :: ComputationalGraph -> Property
prop_harmonicDoublyFree graph@(ComputationalGraph adjMap) =
    let simResult = decompose graph
        sc = buildSimplicialComplex graph
        resultsMap = Map.fromList [ (resultEdgeIdentifier r, r) | r <- edgeResults simResult ]
        harmEdges =
            [ e { currentFlow = maybe 0.0 harmonicComponent (Map.lookup (edgeIdentifier e) resultsMap) }
            | e <- scEdges sc
            ]
        harmAdj = Map.fromListWith (++) $
                  [ (n, []) | n <- Map.keys adjMap ] ++
                  [ (sourceNode e, [e]) | e <- harmEdges ]
        harmDivs = calculateDivergences (ComputationalGraph harmAdj)
        harmVec = listArray (0, scEdgeCount sc - 1) (map currentFlow harmEdges)
        harmCurl = applyD1 sc harmVec
        maxDiv = foldr (\d acc -> max acc (abs d)) 0.0 (Map.elems harmDivs)
        maxCurl = vecNormInf harmCurl
        maxScale = foldr (\e acc -> max acc (abs (edgeWeight e * currentFlow e) + abs (currentFlow e))) 1.0 (scEdges sc)
        tol = 1e-7 * maxScale
    in counterexample ("Harmonic flow not doubly free: maxDiv=" ++ show maxDiv ++ ", maxCurl=" ++ show maxCurl) $
        maxDiv < tol && maxCurl < tol

mkGraph :: [Int] -> [(Int, Int, Int, Double, Double)] -> ComputationalGraph
mkGraph ns es =
    let base = Map.fromList [ (NodeIdentifier n, []) | n <- ns ]
        edges = [ InternalEdge (EdgeIdentifier eid) (NodeIdentifier u) (NodeIdentifier v) f w
                | (eid, u, v, f, w) <- es ]
    in ComputationalGraph $ foldr (\e acc -> Map.insertWith (++) (sourceNode e) [e] acc) base edges

runUnit :: String -> Bool -> IO Bool
runUnit label ok = do
    putStrLn $ "  [" ++ (if ok then "OK" else "FAIL") ++ "] " ++ label
    return ok

test_deterministicBenchmarks :: IO Bool
test_deterministicBenchmarks = do
    -- 1. Single directed edge 1 -> 2 : 10.5
    let gSingle = mkGraph [1, 2] [(1, 1, 2, 10.5, 1.0)]
        rSingle = decompose gSingle
        ebS = energyBreakdown rSingle
    u1 <- runUnit "Single edge: 100% gradient, zero-mean (+5.25,-5.25), conservative" $
        isSystemConservative rSingle
        && abs (gradientRatio ebS - 1.0) < 1e-9
        && abs (curlRatio ebS) < 1e-9
        && abs (harmonicRatio ebS) < 1e-9

    -- 2. Condorcet 3-cycle: 100% curl
    let gTri = mkGraph [1, 2, 3]
            [ (1, 1, 2, 4.0, 1.0)
            , (2, 2, 3, 4.0, 1.0)
            , (3, 3, 1, 4.0, 1.0)
            ]
        rTri = decompose gTri
        ebT = energyBreakdown rTri
    u2 <- runUnit "Condorcet 3-cycle: 100% curl, psi=4.0, flowCurl=12.0" $
        not (isSystemConservative rTri)
        && abs (gradientRatio ebT) < 1e-9
        && abs (curlRatio ebT - 1.0) < 1e-9
        && abs (harmonicRatio ebT) < 1e-9
        && case triangleResults rTri of
            [tr] -> abs (triangleCurlPotential tr - 4.0) < 1e-9
                 && abs (triangleFlowCurl tr - 12.0) < 1e-9
            _ -> False

    -- 3. Chordless 4-cycle: 100% harmonic
    let gC4 = mkGraph [1, 2, 3, 4]
            [ (1, 1, 2, 4.0, 1.0)
            , (2, 2, 3, 4.0, 1.0)
            , (3, 3, 4, 4.0, 1.0)
            , (4, 4, 1, 4.0, 1.0)
            ]
        rC4 = decompose gC4
        eb4 = energyBreakdown rC4
    u3 <- runUnit "Chordless 4-cycle: 0 triangles, 100% harmonic" $
        not (isSystemConservative rC4)
        && triangleCount rC4 == 0
        && abs (gradientRatio eb4) < 1e-9
        && abs (curlRatio eb4) < 1e-9
        && abs (harmonicRatio eb4 - 1.0) < 1e-9

    -- 4. Tetrahedron K4: 4 triangles, 0% harmonic (every 1-cycle bounds triangles)
    let gK4 = mkGraph [1, 2, 3, 4]
            [ (1, 1, 2, 5.0, 1.5)
            , (2, 1, 3, -2.0, 0.8)
            , (3, 1, 4, 3.0, 2.0)
            , (4, 2, 3, 4.0, 1.2)
            , (5, 2, 4, -1.0, 0.9)
            , (6, 3, 4, 2.5, 1.1)
            ]
        rK4 = decompose gK4
        ebK = energyBreakdown rK4
    u4 <- runUnit "Tetrahedron K4 (weighted): 4 triangles, 0% harmonic, exact orthogonality" $
        triangleCount rK4 == 4
        && solverConverged (potentialDiagnostics rK4)
        && solverConverged (curlDiagnostics rK4)
        && abs (harmonicRatio ebK) < 1e-8
        && abs (gradientRatio ebK + curlRatio ebK - 1.0) < 1e-8
        && orthogonalityError rK4 < 1e-8

    -- 5. Multigraph with parallel edges: parallel difference stays in harmonic, orthogonal
    let gMulti = mkGraph [1, 2]
            [ (1, 1, 2, 6.0, 1.0)
            , (2, 1, 2, 2.0, 1.0)
            ]
        rMulti = decompose gMulti
        ebM = energyBreakdown rMulti
    u5 <- runUnit "Parallel edges 2-cycle: exact 3-term energy split (grad=32, harm=8)" $
        triangleCount rMulti == 0
        && abs (totalEnergy ebM - 40.0) < 1e-9
        && abs (gradientEnergy ebM - 32.0) < 1e-9
        && abs (curlEnergy ebM) < 1e-9
        && abs (harmonicEnergy ebM - 8.0) < 1e-9
        && orthogonalityError rMulti < 1e-9

    return (and [u1, u2, u3, u4, u5])

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.Math.Decomposition] Verifying 3-Term Laws..."

    u1 <- test_deterministicBenchmarks

    putStrLn "  Three-Term Reconstruction (Weighted Connected)"
    r1 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_threeTermReconstruction)

    putStrLn "  Three-Term W-Orthogonality & Pythagorean Energy (Connected)"
    r2 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_threeTermOrthogonalityAndEnergy)

    putStrLn "  Three-Term W-Orthogonality & Pythagorean Energy (Disconnected)"
    r3 <- isSuccess <$> quickCheckResult (forAll genDisconnectedGraph prop_threeTermOrthogonalityAndEnergy)

    putStrLn "  Harmonic Component Doubly Free (d_0^* h = 0 and d_1 h = 0)"
    r4 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_harmonicDoublyFree)

    return $ and [u1, r1, r2, r3, r4]
