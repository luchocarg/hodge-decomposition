module Hodge.Math.StokesSpec (tests) where

import Data.Array.Unboxed (listArray)
import qualified Data.Map.Strict as Map
import Test.QuickCheck
import Hodge.Domain.Types
import Support.Generators (genDisconnectedGraph, genWeightedGraph)
import Hodge.Math.Gauss (calculateDivergences)
import Hodge.Math.LinearSolver (SparseSymOperator(..), vecNormInf, vecSub)
import Hodge.Math.Potential (solvePotentials)
import Hodge.Math.Simplicial
    ( SimplicialComplex(..)
    , applyD1
    , buildL2Operator
    , buildSimplicialComplex
    )
import Hodge.Math.Stokes (CurlSolution(..), calculateRotationalFlow, solveCurl)

prop_isSolenoidal :: ComputationalGraph -> Property
prop_isSolenoidal graph@(ComputationalGraph adjMap) =
    let allEdges = concat (Map.elems adjMap)
        divMap = calculateDivergences graph
        potMap = solvePotentials graph divMap
        rotMap = calculateRotationalFlow allEdges potMap

        mkRotEdge e = e { currentFlow = Map.findWithDefault 0.0 (edgeIdentifier e) rotMap }
        rotEdges = map mkRotEdge allEdges

        allNodes = Map.keys adjMap
        rotAdj = Map.fromListWith (++) $
                 [ (n, []) | n <- allNodes ] ++
                 [ (sourceNode e, [e]) | e <- rotEdges ]

        rotGraph = ComputationalGraph rotAdj
        rotDivs = calculateDivergences rotGraph
        maxOrigDiv = foldr (\d acc -> max acc (abs d)) 0.0 (Map.elems divMap)
        epsilon = 1e-7 * max 1.0 maxOrigDiv
    in counterexample ("Residual field is not weighted-divergence-free. Divs: " ++ show rotDivs) $
        all (\d -> abs d < epsilon) (Map.elems rotDivs)

-- | Independent L_2 residual check: ||L_2 psi - d_1 f||_inf < eps * max(1, ||d_1 f||_inf)
prop_curlL2Residual :: ComputationalGraph -> Property
prop_curlL2Residual graph =
    let sc = buildSimplicialComplex graph
        sol = solveCurl sc
        t = scTriCount sc
        opL2 = buildL2Operator sc
        rhs = applyD1 sc (scEdgeFlows sc)
        psi = listArray (0, t - 1) (map triangleCurlPotential (curlTriangleResults sol))
        l2Psi = opApply opL2 psi
        resInf = vecNormInf (vecSub l2Psi rhs)
        rhsInf = vecNormInf rhs
        tol = 1e-8 * max 1.0 rhsInf
    in counterexample ("L_2 curl residual too large: " ++ show resInf
                       ++ ", rhsInf=" ++ show rhsInf
                       ++ ", diags=" ++ show (curlSolverDiagnostics sol)) $
        solverConverged (curlSolverDiagnostics sol) && resInf < tol

-- | Coexact flow f_curl = d_1^* psi must be weighted-divergence-free: d_0^* f_curl = 0.
prop_curlIsDivergenceFree :: ComputationalGraph -> Property
prop_curlIsDivergenceFree graph@(ComputationalGraph adjMap) =
    let sc = buildSimplicialComplex graph
        sol = solveCurl sc
        cMap = curlFlowMap sol
        curlEdges = [ e { currentFlow = Map.findWithDefault 0.0 (edgeIdentifier e) cMap }
                    | e <- scEdges sc ]
        curlAdj = Map.fromListWith (++) $
                  [ (n, []) | n <- Map.keys adjMap ] ++
                  [ (sourceNode e, [e]) | e <- curlEdges ]
        curlDivs = calculateDivergences (ComputationalGraph curlAdj)
        maxFlow = foldr (\e acc -> max acc (abs (edgeWeight e * currentFlow e))) 0.0 (scEdges sc)
        tol = 1e-8 * max 1.0 maxFlow
    in counterexample ("Curl flow is not divergence-free: " ++ show curlDivs) $
        all (\d -> abs d < tol) (Map.elems curlDivs)

test_k4SingularL2 :: IO Bool
test_k4SingularL2 = do
    let k4Edges =
            [ InternalEdge 1 1 2 5.0 1.2
            , InternalEdge 2 1 3 (-2.0) 0.8
            , InternalEdge 3 1 4 3.5 2.0
            , InternalEdge 4 2 3 4.0 1.5
            , InternalEdge 5 2 4 (-1.5) 0.7
            , InternalEdge 6 3 4 2.5 1.1
            ]
        base = Map.fromList [ (NodeIdentifier i, []) | i <- [1..4] ]
        k4 = ComputationalGraph $ foldr (\e acc -> Map.insertWith (++) (sourceNode e) [e] acc) base k4Edges
        sc = buildSimplicialComplex k4
        sol = solveCurl sc
        diags = curlSolverDiagnostics sol
        ok = scTriCount sc == 4 && solverConverged diags && solverResidualInf diags < 1e-8
    putStrLn $ "  [" ++ (if ok then "OK" else "FAIL") ++ "] Weighted K4 singular L_2 converges accurately"
    return ok

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.Math.Stokes] Verifying Laws..."

    putStrLn "  Solenoidal Property (Weighted Connected)"
    r1 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_isSolenoidal)

    putStrLn "  Solenoidal Property (Weighted Disconnected)"
    r2 <- isSuccess <$> quickCheckResult (forAll genDisconnectedGraph prop_isSolenoidal)

    putStrLn "  Independent Curl Residual ||L_2 psi - d_1 f||_inf (Connected)"
    r3 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_curlL2Residual)

    putStrLn "  Independent Curl Residual ||L_2 psi - d_1 f||_inf (Disconnected)"
    r4 <- isSuccess <$> quickCheckResult (forAll genDisconnectedGraph prop_curlL2Residual)

    putStrLn "  Coexact Flow Divergence-Free d_0^* f_curl = 0"
    r5 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_curlIsDivergenceFree)

    r6 <- test_k4SingularL2

    return $ and [r1, r2, r3, r4, r5, r6]
