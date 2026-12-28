module Hodge.Math.DecompositionSpec (tests) where

import Data.Array.Unboxed (listArray)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Test.QuickCheck
import Hodge.Domain.Types
import Support.DirectOracle (DirectDecomposition(..), directDecompose)
import Support.Generators
    ( genDisconnectedGraph
    , genDisconnectedTwoNodeGraph
    , genExtremeWeightRatioGraph
    , genMultiK4Graph
    , genPureTreeGraph
    , genSmallDisconnectedGraph
    , genSmallWeightedGraph
    , genTriangleFreeCycleGraph
    , genWeightedGraph
    , genZeroFlowGraph
    )
import Hodge.Math.Decomposition (decompose, decomposeWithConfig)
import Hodge.Math.Gauss (calculateDivergences)
import Hodge.Math.LinearSolver (vecNormInf)
import Hodge.Math.Simplicial (SimplicialComplex(..), applyD1, buildSimplicialComplex)

-- ============================================================================
-- Core 3-Term Decomposition Laws
-- ============================================================================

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

-- ============================================================================
-- Independent Direct Dense Oracle Cross-Check (|V| <= 15)
-- ============================================================================

-- | Contrasts iterative PCG decomposition against the independent dense Jacobi
-- eigendecomposition/pseudoinverse oracle within tolerance 1e-9.
prop_matchesDirectOracle :: ComputationalGraph -> Property
prop_matchesDirectOracle graph =
    let cfg = SolverConfig 1e-12 Nothing
        pcgRes = decomposeWithConfig cfg graph
        oracle = directDecompose graph
        maxFlow = maximum (1.0 : [ abs (resultOriginalFlow r) | r <- edgeResults pcgRes ])
        vecTol = 1e-9 * maxFlow
        eTol = 1e-9 * max 1.0 (directEnergyTot oracle)

        potDiff = maximum (0.0 :
            [ abs (potentialValue nr - Map.findWithDefault 0.0 (resultNodeIdentifier nr) (directPotentials oracle))
            | nr <- nodeResults pcgRes
            ])
        gradDiff = maximum (0.0 :
            [ abs (gradientComponent er - Map.findWithDefault 0.0 (resultEdgeIdentifier er) (directGradient oracle))
            | er <- edgeResults pcgRes
            ])
        curlDiff = maximum (0.0 :
            [ abs (curlComponent er - Map.findWithDefault 0.0 (resultEdgeIdentifier er) (directCurl oracle))
            | er <- edgeResults pcgRes
            ])
        harmDiff = maximum (0.0 :
            [ abs (harmonicComponent er - Map.findWithDefault 0.0 (resultEdgeIdentifier er) (directHarmonic oracle))
            | er <- edgeResults pcgRes
            ])

        eb = energyBreakdown pcgRes
        energiesOk =
            abs (totalEnergy eb - directEnergyTot oracle) < eTol
            && abs (gradientEnergy eb - directEnergyGrad oracle) < eTol
            && abs (curlEnergy eb - directEnergyCurl oracle) < eTol
            && abs (harmonicEnergy eb - directEnergyHarm oracle) < eTol
    in counterexample ("Direct oracle mismatch: potDiff=" ++ show potDiff
                       ++ ", gradDiff=" ++ show gradDiff
                       ++ ", curlDiff=" ++ show curlDiff
                       ++ ", harmDiff=" ++ show harmDiff
                       ++ ", vecTol=" ++ show vecTol
                       ++ ", potConv=" ++ show (solverConverged (potentialDiagnostics pcgRes))
                       ++ ", curlConv=" ++ show (solverConverged (curlDiagnostics pcgRes))) $
        solverConverged (potentialDiagnostics pcgRes)
        && solverConverged (curlDiagnostics pcgRes)
        && potDiff < vecTol
        && gradDiff < vecTol
        && curlDiff < vecTol
        && harmDiff < vecTol
        && energiesOk

-- ============================================================================
-- Algebraic Symmetry & Scale Invariance Properties
-- ============================================================================

-- | Permuting node IDs produces identical potentials (up to relabeling),
-- identical weighted energies, and identical R^2 / eta_local / eta_global.
prop_nodePermutationInvariance :: ComputationalGraph -> Property
prop_nodePermutationInvariance graph@(ComputationalGraph adjMap) =
    let origNodes = Map.keys adjMap
        n = length origNodes
        -- Permute node IDs into arbitrary non-contiguous shuffled IDs
        targetIds = map NodeIdentifier [101 .. 100 + n]
    in forAll (shuffle targetIds) $ \permTargets ->
        let permMap = Map.fromList (zip origNodes permTargets)
            remapNode u = permMap Map.! u
            allEdges = concat (Map.elems adjMap)
            permEdges = map (\e -> e { sourceNode = remapNode (sourceNode e)
                                     , destinationNode = remapNode (destinationNode e) }) allEdges
            permAdj = Map.unionWith (++)
                (Map.fromListWith (++) [ (sourceNode e, [e]) | e <- permEdges ])
                (Map.fromList [ (remapNode u, []) | u <- origNodes ])
            rOrig = decompose graph
            rPerm = decompose (ComputationalGraph permAdj)

            potOrig = Map.fromList [ (resultNodeIdentifier nr, potentialValue nr) | nr <- nodeResults rOrig ]
            potPerm = Map.fromList [ (resultNodeIdentifier nr, potentialValue nr) | nr <- nodeResults rPerm ]
            maxFlow = maximum (1.0 : map (abs . currentFlow) allEdges)
            potTol = 1e-8 * maxFlow
            potOk = all (\u -> abs ((potOrig Map.! u) - (potPerm Map.! remapNode u)) < potTol) origNodes

            eb1 = energyBreakdown rOrig
            eb2 = energyBreakdown rPerm
            eTol = 1e-8 * max 1.0 (totalEnergy eb1)
            energiesOk =
                abs (totalEnergy eb1 - totalEnergy eb2) < eTol
                && abs (gradientEnergy eb1 - gradientEnergy eb2) < eTol
                && abs (curlEnergy eb1 - curlEnergy eb2) < eTol
                && abs (harmonicEnergy eb1 - harmonicEnergy eb2) < eTol
                && abs (gradientRatio eb1 - gradientRatio eb2) < 1e-8
                && abs (curlRatio eb1 - curlRatio eb2) < 1e-8
                && abs (harmonicRatio eb1 - harmonicRatio eb2) < 1e-8
        in counterexample "Node ID permutation altered potentials, energies, or consistency ratios" $
            potOk && energiesOk

-- | Scaling all flows by c /= 0 scales phi, f_grad, f_curl, f_harm linearly by c,
-- scales energies by c^2, and leaves R^2, eta_local, eta_global invariant.
prop_flowScalingLinearity :: ComputationalGraph -> Property
prop_flowScalingLinearity graph@(ComputationalGraph adjMap) =
    forAll (oneof [choose (-50.0, -0.1), choose (0.1, 50.0)]) $ \c ->
        let scaledGraph = ComputationalGraph $
                Map.map (map (\e -> e { currentFlow = c * currentFlow e })) adjMap
            rBase = decompose graph
            rScal = decompose scaledGraph
            baseEdges = Map.fromList [ (resultEdgeIdentifier r, r) | r <- edgeResults rBase ]
            maxScale = maximum (1.0 : [ abs (c * resultOriginalFlow r) | r <- edgeResults rBase ])
            tol = 1e-7 * maxScale

            edgesOk = all (\sr ->
                case Map.lookup (resultEdgeIdentifier sr) baseEdges of
                    Nothing -> False
                    Just br ->
                        abs (gradientComponent sr - c * gradientComponent br) < tol
                        && abs (curlComponent sr - c * curlComponent br) < tol
                        && abs (harmonicComponent sr - c * harmonicComponent br) < tol
                ) (edgeResults rScal)

            basePots = Map.fromList [ (resultNodeIdentifier nr, potentialValue nr) | nr <- nodeResults rBase ]
            potsOk = all (\nr ->
                abs (potentialValue nr - c * (basePots Map.! resultNodeIdentifier nr)) < tol
                ) (nodeResults rScal)

            eb1 = energyBreakdown rBase
            eb2 = energyBreakdown rScal
            eTol = 1e-7 * max 1.0 (totalEnergy eb2)
            ratiosOk =
                abs (totalEnergy eb2 - c * c * totalEnergy eb1) < eTol
                && abs (gradientRatio eb2 - gradientRatio eb1) < 1e-8
                && abs (curlRatio eb2 - curlRatio eb1) < 1e-8
                && abs (harmonicRatio eb2 - harmonicRatio eb1) < 1e-8
        in counterexample ("Flow scaling linearity failed for c=" ++ show c) $
            edgesOk && potsOk && ratiosOk

-- | Scaling all edge weights by c > 0 leaves phi, f_grad, f_curl, f_harm, and
-- R^2 / eta_local / eta_global completely invariant.
prop_weightScalingInvariance :: ComputationalGraph -> Property
prop_weightScalingInvariance graph@(ComputationalGraph adjMap) =
    forAll (choose (0.01, 100.0)) $ \c ->
        let scaledGraph = ComputationalGraph $
                Map.map (map (\e -> e { edgeWeight = c * edgeWeight e })) adjMap
            rBase = decompose graph
            rScal = decompose scaledGraph
            baseEdges = Map.fromList [ (resultEdgeIdentifier r, r) | r <- edgeResults rBase ]
            maxFlow = maximum (1.0 : [ abs (resultOriginalFlow r) | r <- edgeResults rBase ])
            tol = 1e-7 * maxFlow

            edgesOk = all (\sr ->
                case Map.lookup (resultEdgeIdentifier sr) baseEdges of
                    Nothing -> False
                    Just br ->
                        abs (gradientComponent sr - gradientComponent br) < tol
                        && abs (curlComponent sr - curlComponent br) < tol
                        && abs (harmonicComponent sr - harmonicComponent br) < tol
                ) (edgeResults rScal)

            basePots = Map.fromList [ (resultNodeIdentifier nr, potentialValue nr) | nr <- nodeResults rBase ]
            potsOk = all (\nr ->
                abs (potentialValue nr - (basePots Map.! resultNodeIdentifier nr)) < tol
                ) (nodeResults rScal)

            eb1 = energyBreakdown rBase
            eb2 = energyBreakdown rScal
            ratiosOk =
                abs (gradientRatio eb2 - gradientRatio eb1) < 1e-8
                && abs (curlRatio eb2 - curlRatio eb1) < 1e-8
                && abs (harmonicRatio eb2 - harmonicRatio eb1) < 1e-8
        in counterexample ("Weight scaling invariance failed for c=" ++ show c) $
            edgesOk && potsOk && ratiosOk

-- | Reversing orientation of edges (u, v) -> (v, u) with f -> -f leaves phi,
-- all energies, and ratios invariant, while negating (g, c, h) on reversed edges.
prop_edgeOrientationReversalInvariance :: ComputationalGraph -> Property
prop_edgeOrientationReversalInvariance graph@(ComputationalGraph adjMap) =
    let allEdges = concat (Map.elems adjMap)
    in if null allEdges
       then property True
       else forAll (sublistOf (map edgeIdentifier allEdges) `suchThat` (not . null)) $ \flippedIds ->
           let flippedSet = Set.fromList flippedIds
               flipEdge e
                   | Set.member (edgeIdentifier e) flippedSet =
                       e { sourceNode      = destinationNode e
                         , destinationNode = sourceNode e
                         , currentFlow     = negate (currentFlow e)
                         }
                   | otherwise = e
               newEdges = map flipEdge allEdges
               flippedAdj = Map.unionWith (++)
                   (Map.fromListWith (++) [ (sourceNode e, [e]) | e <- newEdges ])
                   (Map.fromList [ (u, []) | u <- Map.keys adjMap ])
               rBase = decompose graph
               rFlip = decompose (ComputationalGraph flippedAdj)

               maxFlow = maximum (1.0 : map (abs . currentFlow) allEdges)
               tol = 1e-8 * maxFlow

               basePots = Map.fromList [ (resultNodeIdentifier nr, potentialValue nr) | nr <- nodeResults rBase ]
               potsOk = all (\nr ->
                   abs (potentialValue nr - (basePots Map.! resultNodeIdentifier nr)) < tol
                   ) (nodeResults rFlip)

               baseEdges = Map.fromList [ (resultEdgeIdentifier r, r) | r <- edgeResults rBase ]
               edgesOk = all (\fr ->
                   let eid = resultEdgeIdentifier fr
                       sgn = if Set.member eid flippedSet then (-1.0) else 1.0
                   in case Map.lookup eid baseEdges of
                       Nothing -> False
                       Just br ->
                           abs (gradientComponent fr - sgn * gradientComponent br) < tol
                           && abs (curlComponent fr - sgn * curlComponent br) < tol
                           && abs (harmonicComponent fr - sgn * harmonicComponent br) < tol
                   ) (edgeResults rFlip)

               eb1 = energyBreakdown rBase
               eb2 = energyBreakdown rFlip
               eTol = 1e-8 * max 1.0 (totalEnergy eb1)
               energiesOk =
                   abs (totalEnergy eb1 - totalEnergy eb2) < eTol
                   && abs (gradientEnergy eb1 - gradientEnergy eb2) < eTol
                   && abs (curlEnergy eb1 - curlEnergy eb2) < eTol
                   && abs (harmonicEnergy eb1 - harmonicEnergy eb2) < eTol
                   && abs (gradientRatio eb1 - gradientRatio eb2) < 1e-8
                   && abs (curlRatio eb1 - curlRatio eb2) < 1e-8
                   && abs (harmonicRatio eb1 - harmonicRatio eb2) < 1e-8
           in counterexample "Edge orientation reversal altered decomposition results" $
               potsOk && edgesOk && energiesOk

-- ============================================================================
-- Pathological Topology & Degeneracy Properties
-- ============================================================================

-- | Pure trees must be 100% conservative with f_curl = f_harm = 0.
prop_pureTreeConservative :: ComputationalGraph -> Property
prop_pureTreeConservative graph =
    let res = decompose graph
        eb = energyBreakdown res
        maxCurl = maximum (0.0 : map (abs . curlComponent) (edgeResults res))
        maxHarm = maximum (0.0 : map (abs . harmonicComponent) (edgeResults res))
        ratioOk = if totalEnergy eb > 0.0
                  then abs (gradientRatio eb - 1.0) < 1e-8
                  else gradientRatio eb == 0.0
    in counterexample ("Pure tree not conservative: maxCurl=" ++ show maxCurl ++ ", maxHarm=" ++ show maxHarm) $
        triangleCount res == 0
        && isSystemConservative res
        && maxCurl < 1e-9
        && maxHarm < 1e-8
        && ratioOk

-- | Triangle-free cycles (girth >= 4) must have 0 triangles and f_curl == 0.
prop_triangleFreeZeroCurl :: ComputationalGraph -> Property
prop_triangleFreeZeroCurl graph =
    let res = decompose graph
        eb = energyBreakdown res
        maxCurl = maximum (0.0 : map (abs . curlComponent) (edgeResults res))
    in counterexample ("Triangle-free cycle had nonzero curl: maxCurl=" ++ show maxCurl) $
        triangleCount res == 0
        && maxCurl == 0.0
        && curlEnergy eb == 0.0
        && orthogonalityError res < 1e-7

-- | Isolated 2-node components satisfy exact zero-mean potentials (+f/2, -f/2) and zero curl/harmonic.
prop_disconnectedTwoNodeExact :: ComputationalGraph -> Property
prop_disconnectedTwoNodeExact graph@(ComputationalGraph adjMap) =
    let res = decompose graph
        byComp = Map.fromListWith (++) [ (nodeComponent nr, [nr]) | nr <- nodeResults res ]
        twoNodeComps = Map.filter (\ns -> length ns == 2) byComp
        edgeMap = Map.fromList [ (resultEdgeIdentifier er, er) | er <- edgeResults res ]
        allEdges = concat (Map.elems adjMap)
        checkPairComp ns =
            let nSet = Set.fromList (map resultNodeIdentifier ns)
                compEdges = [ e | e <- allEdges
                                , Set.member (sourceNode e) nSet
                                , Set.member (destinationNode e) nSet ]
            in case compEdges of
                [e] ->
                    let er = edgeMap Map.! edgeIdentifier e
                        f = currentFlow e
                        potOf u = head [ potentialValue nr | nr <- ns, resultNodeIdentifier nr == u ]
                    in abs (potOf (sourceNode e) - f / 2.0) < 1e-9
                       && abs (potOf (destinationNode e) + f / 2.0) < 1e-9
                       && abs (gradientComponent er - f) < 1e-9
                       && abs (curlComponent er) < 1e-9
                       && abs (harmonicComponent er) < 1e-9
                _ -> True
    in counterexample "Disconnected 2-node component failed exact analytic decomposition" $
        Map.size twoNodeComps >= 2
        && all checkPairComp (Map.elems twoNodeComps)
        && orthogonalityError res < 1e-7

-- | Degenerate zero-flow graphs (||f||_w^2 == 0) produce zero potentials, zero components,
-- zero energies/ratios, conservative=True, and 0 PCG iterations.
prop_zeroFlowDegenerate :: ComputationalGraph -> Property
prop_zeroFlowDegenerate graph =
    let res = decompose graph
        eb = energyBreakdown res
    in counterexample ("Zero-flow graph failed degeneracy checks: " ++ show eb) $
        totalEnergy eb == 0.0
        && gradientEnergy eb == 0.0
        && curlEnergy eb == 0.0
        && harmonicEnergy eb == 0.0
        && gradientRatio eb == 0.0
        && curlRatio eb == 0.0
        && harmonicRatio eb == 0.0
        && isSystemConservative res
        && all (\nr -> potentialValue nr == 0.0) (nodeResults res)
        && all (\er -> gradientComponent er == 0.0 && curlComponent er == 0.0 && harmonicComponent er == 0.0) (edgeResults res)
        && solverIterations (potentialDiagnostics res) == 0
        && solverIterations (curlDiagnostics res) == 0

-- | Extreme weight ratios (w_max / w_min >= 1e6) preserve reconstruction, W-orthogonality,
-- Pythagorean energy conservation, and PCG convergence.
prop_extremeWeightRatioStable :: ComputationalGraph -> Property
prop_extremeWeightRatioStable graph =
    let cfg = SolverConfig 1e-10 (Just 2000)
        res = decomposeWithConfig cfg graph
        ers = edgeResults res
        eb = energyBreakdown res
        eTot = totalEnergy eb
        eSum = gradientEnergy eb + curlEnergy eb + harmonicEnergy eb
        maxReconErr = maximum (0.0 :
            [ abs (gradientComponent r + curlComponent r + harmonicComponent r - resultOriginalFlow r)
            | r <- ers
            ])
        eTol = 1e-6 * max 1.0 eTot
    in counterexample ("Extreme weight ratio instability: reconErr=" ++ show maxReconErr
                       ++ ", orthErr=" ++ show (orthogonalityError res)
                       ++ ", potDiag=" ++ show (potentialDiagnostics res)
                       ++ ", curlDiag=" ++ show (curlDiagnostics res)) $
        solverConverged (potentialDiagnostics res)
        && solverConverged (curlDiagnostics res)
        && maxReconErr < 1e-9
        && abs (eTot - eSum) < eTol
        && orthogonalityError res < 1e-6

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
    putStrLn "\n[Hodge.Math.Decomposition] Verifying 3-Term Laws, Direct Oracle, Symmetries & Pathologies..."

    u1 <- test_deterministicBenchmarks

    putStrLn "  Three-Term Reconstruction (Weighted Connected)"
    r1 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_threeTermReconstruction)

    putStrLn "  Three-Term W-Orthogonality & Pythagorean Energy (Connected)"
    r2 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_threeTermOrthogonalityAndEnergy)

    putStrLn "  Three-Term W-Orthogonality & Pythagorean Energy (Disconnected)"
    r3 <- isSuccess <$> quickCheckResult (forAll genDisconnectedGraph prop_threeTermOrthogonalityAndEnergy)

    putStrLn "  Harmonic Component Doubly Free (d_0^* h = 0 and d_1 h = 0)"
    r4 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_harmonicDoublyFree)

    putStrLn "  Direct Dense Oracle vs PCG (Small Weighted Connected, |V| <= 15, tol 1e-9)"
    r5 <- isSuccess <$> quickCheckWithResult stdArgs { maxSuccess = 50 } (forAll genSmallWeightedGraph prop_matchesDirectOracle)

    putStrLn "  Direct Dense Oracle vs PCG (Small Disconnected, |V| <= 15, tol 1e-9)"
    r6 <- isSuccess <$> quickCheckWithResult stdArgs { maxSuccess = 50 } (forAll genSmallDisconnectedGraph prop_matchesDirectOracle)

    putStrLn "  Direct Dense Oracle vs PCG (K4 & Multi-4-Cliques, ker(L2) /= {0}, tol 1e-9)"
    r7 <- isSuccess <$> quickCheckWithResult stdArgs { maxSuccess = 50 } (forAll genMultiK4Graph prop_matchesDirectOracle)

    putStrLn "  Symmetry: Node ID Permutation Invariance"
    r8 <- isSuccess <$> quickCheckResult (forAll genSmallWeightedGraph prop_nodePermutationInvariance)

    putStrLn "  Symmetry: Flow Scaling Linearity (c /= 0)"
    r9 <- isSuccess <$> quickCheckResult (forAll genSmallWeightedGraph prop_flowScalingLinearity)

    putStrLn "  Symmetry: Weight Scaling Invariance (c > 0)"
    r10 <- isSuccess <$> quickCheckResult (forAll genSmallWeightedGraph prop_weightScalingInvariance)

    putStrLn "  Symmetry: Edge Orientation Reversal Invariance ((u,v,f) -> (v,u,-f))"
    r11 <- isSuccess <$> quickCheckResult (forAll genSmallWeightedGraph prop_edgeOrientationReversalInvariance)

    putStrLn "  Pathology: Pure Trees (f_curl = f_harm = 0)"
    r12 <- isSuccess <$> quickCheckResult (forAll genPureTreeGraph prop_pureTreeConservative)

    putStrLn "  Pathology: Triangle-Free Cycles (girth >= 4, f_curl = 0)"
    r13 <- isSuccess <$> quickCheckResult (forAll genTriangleFreeCycleGraph prop_triangleFreeZeroCurl)

    putStrLn "  Pathology: Disconnected Graphs with Isolated 2-Node Components"
    r14 <- isSuccess <$> quickCheckResult (forAll genDisconnectedTwoNodeGraph prop_disconnectedTwoNodeExact)

    putStrLn "  Pathology: Degenerate Zero-Flow Graphs (||f||_w^2 = 0)"
    r15 <- isSuccess <$> quickCheckResult (forAll genZeroFlowGraph prop_zeroFlowDegenerate)

    putStrLn "  Pathology: Extreme Weight Ratios (w_max / w_min >= 1e6)"
    r16 <- isSuccess <$> quickCheckResult (forAll genExtremeWeightRatioGraph prop_extremeWeightRatioStable)

    return $ and [u1, r1, r2, r3, r4, r5, r6, r7, r8, r9, r10, r11, r12, r13, r14, r15, r16]
