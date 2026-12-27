module Hodge.Math.GaussSpec (tests) where

import Test.QuickCheck
import qualified Data.Map.Strict as Map
import Hodge.Domain.Types
import Support.Generators (genDisconnectedGraph, genWeightedGraph)
import Hodge.Math.Gauss (calculateDivergences, calculateTotalSystemDivergence)
import Hodge.Math.Potential (findConnectedComponents)

prop_conservationOfMass :: ComputationalGraph -> Property
prop_conservationOfMass graph =
    let totalDiv = calculateTotalSystemDivergence graph
        epsilon = 1e-8
    in counterexample ("System is leaking mass. Net Divergence: " ++ show totalDiv) $
        abs totalDiv < epsilon

prop_perComponentConservationOfMass :: ComputationalGraph -> Property
prop_perComponentConservationOfMass graph =
    let divs = calculateDivergences graph
        comps = findConnectedComponents graph
        compSums = [ sum [ Map.findWithDefault 0.0 u divs | u <- comp ] | comp <- comps ]
        epsilon = 1e-8
    in counterexample ("Component mass leak. Sums: " ++ show compSums) $
        all (\s -> abs s < epsilon) compSums

checkSelfLoopZeroDivergence :: IO Bool
checkSelfLoopZeroDivergence = do
    let eLoop = InternalEdge (EdgeIdentifier 1) (NodeIdentifier 1) (NodeIdentifier 1) 42.0 3.5
        g = ComputationalGraph $ Map.singleton (NodeIdentifier 1) [eLoop]
        divs = calculateDivergences g
        ok = Map.lookup (NodeIdentifier 1) divs == Just 0.0
    putStrLn $ (if ok then "  [OK] " else "  [FAIL] ") ++ "Self-loop contributes exact zero divergence"
    return ok

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.Math.Gauss] Verifying Laws..."

    putStrLn "  Global Weighted Conservation of Mass"
    r1 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_conservationOfMass)

    putStrLn "  Per-Component Weighted Conservation of Mass"
    r2 <- isSuccess <$> quickCheckResult (forAll genDisconnectedGraph prop_perComponentConservationOfMass)

    r3 <- checkSelfLoopZeroDivergence

    return $ and [r1, r2, r3]
