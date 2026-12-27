module Hodge.Graph.TreePathSpec (tests) where

import Test.QuickCheck
import qualified Data.Map.Strict as Map
import Hodge.Domain.Types
import Support.Generators (genConnectedGraph)
import Hodge.Graph.SpanningTree (decomposeGraph)
import Hodge.Graph.TreePath (findPathInTree)

prop_pathExistence :: ComputationalGraph -> Property
prop_pathExistence g =
    forAll (genNodePair g) $ \(start, end) ->
        let (treeEdges, _) = decomposeGraph g
            result = findPathInTree treeEdges start end
        in counterexample ("Path lookup failed for " ++ show start ++ " -> " ++ show end) $
                case result of
                    Nothing -> False
                    Just _  -> True

prop_pathContinuity :: ComputationalGraph -> Property
prop_pathContinuity g =
    forAll (genNodePair g) $ \(start, end) ->
        let (treeEdges, _) = decomposeGraph g
        in case findPathInTree treeEdges start end of
            Nothing -> counterexample "No path found" False
            Just path ->
                counterexample ("Broken path chain: " ++ show path) $
                    isValidChain start end path

isValidChain :: NodeIdentifier -> NodeIdentifier -> [InternalEdge] -> Bool
isValidChain current target [] = current == target
isValidChain current target (edge:rest) =
    let u = sourceNode edge
        v = destinationNode edge
    in if current == u then isValidChain v target rest
       else if current == v then isValidChain u target rest
       else False

genNodePair :: ComputationalGraph -> Gen (NodeIdentifier, NodeIdentifier)
genNodePair (ComputationalGraph m) = do
    let nodes = Map.keys m
    u <- elements nodes
    v <- elements nodes
    return (u, v)

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.Graph.TreePath] Verifying Navigation..."

    putStrLn "  Universal Reachability"
    r1 <- isSuccess <$> quickCheckResult (forAll genConnectedGraph prop_pathExistence)

    putStrLn "  Path Continuity"
    r2 <- isSuccess <$> quickCheckResult (forAll genConnectedGraph prop_pathContinuity)

    return $ and [r1, r2]
