module Hodge.Math.StokesSpec (tests) where

import Test.QuickCheck
import qualified Data.Map.Strict as Map
import Hodge.Domain.Types
import Support.Generators (genConnectedGraph)
import Hodge.Math.Stokes (calculateRotationalFlow)
import Hodge.Math.Gauss (calculateDivergences)
import Hodge.Math.Potential (solvePotentials)


prop_isSolenoidal :: ComputationalGraph -> Property
prop_isSolenoidal graph@(ComputationalGraph adjMap) =
    let
        allEdges = concat (Map.elems adjMap)
        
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
        epsilon = 1e-9
    in
        counterexample ("Rotational field is not solenoidal. Divs: " ++ show rotDivs) $
        all (\d -> abs d < epsilon) (Map.elems rotDivs)

tests :: IO ()
tests = do
    putStrLn "\n[Hodge.Math.Stokes] Verifying Laws..."
    
    --Div(F_rot) == 0
    putStrLn "Solenoidal Property"
    quickCheck $ forAll genConnectedGraph prop_isSolenoidal