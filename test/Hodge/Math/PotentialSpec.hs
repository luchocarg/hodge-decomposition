module Hodge.Math.PotentialSpec (tests) where

import Data.List (foldl')
import Test.QuickCheck
import qualified Data.Map.Strict as Map
import Hodge.Domain.Types
import Support.Generators (genConnectedGraph, genDisconnectedGraph, genLargeGraph, genWeightedGraph)
import Hodge.Math.Decomposition (decompose)
import Hodge.Math.Gauss (calculateDivergences)
import Hodge.Math.Potential (PotentialSolution(..), findConnectedComponents, solvePotentialsWithConfig)

-- | Independently evaluates (L_0 phi)_u = sum_{e=(u->v)} w_e (phi_u - phi_v)
--                                       + sum_{e=(v->u)} w_e (phi_u - phi_v).
independentL0 :: ComputationalGraph
              -> Map.Map NodeIdentifier PotentialValue
              -> Map.Map NodeIdentifier FlowAmount
independentL0 (ComputationalGraph adjMap) potMap =
    let initMap = Map.map (const 0.0) adjMap
        allEdges = concat (Map.elems adjMap)
        step acc e =
            let u = sourceNode e
                v = destinationNode e
                w = edgeWeight e
                phiU = Map.findWithDefault 0.0 u potMap
                phiV = Map.findWithDefault 0.0 v potMap
                diff = w * (phiU - phiV)
            in if u == v
               then acc
               else Map.insertWith (+) v (-diff) (Map.insertWith (+) u diff acc)
    in foldl' step initMap allEdges

prop_gradientConsistency :: ComputationalGraph -> Property
prop_gradientConsistency graph@(ComputationalGraph adjMap) =
    let simResult = decompose graph
        nodeResMap = Map.fromList [ (resultNodeIdentifier n, potentialValue n) | n <- nodeResults simResult ]
        edgeResMap = Map.fromList [ (resultEdgeIdentifier e, e) | e <- edgeResults simResult ]
        epsilon = 1e-9
        checkEdge edge =
            let u = sourceNode edge
                v = destinationNode edge
                eid = edgeIdentifier edge
                phi_u = Map.findWithDefault 0.0 u nodeResMap
                phi_v = Map.findWithDefault 0.0 v nodeResMap
            in case Map.lookup eid edgeResMap of
                Nothing -> False
                Just r ->
                    let gradFlow = gradientComponent r
                        potDiff = phi_u - phi_v
                    in abs (potDiff - gradFlow) < epsilon
        allEdges = concat (Map.elems adjMap)
    in counterexample "Potential difference matches Gradient Flow" $
        all checkEdge allEdges

prop_poissonResidual :: ComputationalGraph -> Property
prop_poissonResidual graph@(ComputationalGraph adjMap) =
    let divMap = calculateDivergences graph
        potSol = solvePotentialsWithConfig defaultSolverConfig graph divMap
        potMap = potentialMap potSol
        l0Phi = independentL0 graph potMap
        nodes = Map.keys adjMap
        maxDiv = foldl' max 0.0 [ abs (Map.findWithDefault 0.0 u divMap) | u <- nodes ]
        maxRes = foldl' max 0.0
            [ abs (Map.findWithDefault 0.0 u l0Phi - Map.findWithDefault 0.0 u divMap)
            | u <- nodes
            ]
        tol = 1e-8 * max 1.0 maxDiv
        diags = potentialSolverDiagnostics potSol
    in counterexample ("Poisson residual too large: maxRes=" ++ show maxRes ++ ", tol=" ++ show tol ++ ", diags=" ++ show diags) $
        solverConverged diags && maxRes < tol

prop_zeroMeanGaugePerComponent :: ComputationalGraph -> Property
prop_zeroMeanGaugePerComponent graph =
    let divMap = calculateDivergences graph
        potSol = solvePotentialsWithConfig defaultSolverConfig graph divMap
        potMap = potentialMap potSol
        comps = findConnectedComponents graph
        compSums = [ sum [ Map.findWithDefault 0.0 u potMap | u <- comp ] | comp <- comps ]
        epsilon = 1e-8
    in counterexample ("Zero-mean gauge violated. Component sums: " ++ show compSums) $
        all (\s -> abs s < epsilon) compSums

checkSingleEdgeAnalytic :: IO Bool
checkSingleEdgeAnalytic = do
    let e = InternalEdge (EdgeIdentifier 1) (NodeIdentifier 1) (NodeIdentifier 2) 10.5 1.0
        g = ComputationalGraph $ Map.fromList
                [ (NodeIdentifier 1, [e])
                , (NodeIdentifier 2, [])
                ]
        res = decompose g
        pots = Map.fromList [ (resultNodeIdentifier n, potentialValue n) | n <- nodeResults res ]
        p1 = Map.findWithDefault 999.0 (NodeIdentifier 1) pots
        p2 = Map.findWithDefault 999.0 (NodeIdentifier 2) pots
        ok = abs (p1 - 5.25) < 1e-12
          && abs (p2 - (-5.25)) < 1e-12
          && isSystemConservative res
          && findConnectedComponents g == [[NodeIdentifier 1, NodeIdentifier 2]]
    putStrLn $ (if ok then "  [OK] " else "  [FAIL] ") ++ "Single edge 1->2:10.5 gives exact zero-mean potentials (+5.25, -5.25)"
    return ok

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.Math.Potential] Verifying Laws..."

    putStrLn "  Gradient Consistency"
    r1 <- isSuccess <$> quickCheckResult (forAll genConnectedGraph prop_gradientConsistency)

    putStrLn "  Independent Weighted Poisson Residual ||L_0 phi - d_0^* f||_inf"
    r2 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_poissonResidual)

    putStrLn "  Large Graph PCG Convergence (n in [50, 150])"
    r3 <- isSuccess <$> quickCheckWithResult stdArgs { maxSuccess = 25 } (forAll genLargeGraph prop_poissonResidual)

    putStrLn "  Disconnected Graphs Poisson Residual & Zero-Mean Gauge"
    r4 <- isSuccess <$> quickCheckResult (forAll genDisconnectedGraph prop_poissonResidual)
    r5 <- isSuccess <$> quickCheckResult (forAll genDisconnectedGraph prop_zeroMeanGaugePerComponent)

    r6 <- checkSingleEdgeAnalytic

    return $ and [r1, r2, r3, r4, r5, r6]
