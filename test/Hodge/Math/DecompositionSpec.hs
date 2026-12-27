module Hodge.Math.DecompositionSpec (tests) where

import Test.QuickCheck
import qualified Data.Map.Strict as Map
import Hodge.Domain.Types
import Support.Generators (genDisconnectedGraph, genWeightedGraph)
import Hodge.Math.Decomposition (decompose)

prop_reversibility :: ComputationalGraph -> Property
prop_reversibility graph@(ComputationalGraph adjMap) =
    let simResult = decompose graph
        resultsMap = Map.fromList [ (resultEdgeIdentifier r, r) | r <- edgeResults simResult ]
        checkEdge edge =
            let eid = edgeIdentifier edge
                original = currentFlow edge
                epsilon = 1e-9
            in case Map.lookup eid resultsMap of
                Nothing -> False
                Just res ->
                    let reconstructed = gradientComponent res + rotationalComponent res
                    in abs (reconstructed - original) < epsilon
        allEdges = concat (Map.elems adjMap)
    in counterexample "Helmholtz decomposition is irreversible" $
        all checkEdge allEdges

prop_weightedOrthogonalityAndEnergy :: ComputationalGraph -> Property
prop_weightedOrthogonalityAndEnergy graph@(ComputationalGraph adjMap) =
    let simResult = decompose graph
        resultsMap = Map.fromList [ (resultEdgeIdentifier r, r) | r <- edgeResults simResult ]
        allEdges = concat (Map.elems adjMap)
        pairs =
            [ (edgeWeight e, currentFlow e, gradientComponent r, rotationalComponent r)
            | e <- allEdges
            , Just r <- [Map.lookup (edgeIdentifier e) resultsMap]
            ]
        totalEnergy = sum [ w * f * f | (w, f, _, _) <- pairs ]
        gradEnergy  = sum [ w * g * g | (w, _, g, _) <- pairs ]
        rotEnergy   = sum [ w * r * r | (w, _, _, r) <- pairs ]
        innerGR     = sum [ w * g * r | (w, _, g, r) <- pairs ]
        tol = 1e-7 * max 1.0 totalEnergy
    in counterexample ("W-orthogonality or Pythagorean law failed: <g,r>_w=" ++ show innerGR
                       ++ ", total=" ++ show totalEnergy
                       ++ ", grad+rot=" ++ show (gradEnergy + rotEnergy)) $
        abs innerGR < tol && abs (totalEnergy - (gradEnergy + rotEnergy)) < tol

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.Math.Decomposition] Verifying Laws..."

    putStrLn "  Superposition (Weighted Connected)"
    r1 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_reversibility)

    putStrLn "  Weighted Orthogonality & Pythagorean Energy (Connected)"
    r2 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_weightedOrthogonalityAndEnergy)

    putStrLn "  Weighted Orthogonality & Pythagorean Energy (Disconnected)"
    r3 <- isSuccess <$> quickCheckResult (forAll genDisconnectedGraph prop_weightedOrthogonalityAndEnergy)

    return $ and [r1, r2, r3]
