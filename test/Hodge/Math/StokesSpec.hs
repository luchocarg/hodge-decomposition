module Hodge.Math.StokesSpec (tests) where

import Test.QuickCheck
import qualified Data.Map.Strict as Map
import Hodge.Domain.Types
import Support.Generators (genDisconnectedGraph, genWeightedGraph)
import Hodge.Math.Stokes (calculateRotationalFlow)
import Hodge.Math.Gauss (calculateDivergences)
import Hodge.Math.Potential (solvePotentials)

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

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.Math.Stokes] Verifying Laws..."

    putStrLn "  Solenoidal Property (Weighted Connected)"
    r1 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_isSolenoidal)

    putStrLn "  Solenoidal Property (Weighted Disconnected)"
    r2 <- isSuccess <$> quickCheckResult (forAll genDisconnectedGraph prop_isSolenoidal)

    return $ and [r1, r2]
