module Hodge.Graph.SpanningTreeSpec (tests) where

import Test.QuickCheck
import qualified Data.Set as Set
import qualified Data.Map.Strict as Map
import Hodge.Domain.Types
import Support.Generators (genConnectedGraph, genDisconnectedGraph, genGraphWithConfig, defaultGenConfig)
import Hodge.Graph.SpanningTree (decomposeGraph)
import Hodge.Math.Potential (findConnectedComponents)

prop_partitionConservation :: ComputationalGraph -> Property
prop_partitionConservation g@(ComputationalGraph m) =
    let (treeEdges, cycleEdges) = decomposeGraph g
        originalCount = length $ concat (Map.elems m)
        decomposedCount = length treeEdges + length cycleEdges
    in counterexample ("Mass loss: Input " ++ show originalCount ++ " /= Output " ++ show decomposedCount) $
            originalCount == decomposedCount

prop_disjointSets :: ComputationalGraph -> Property
prop_disjointSets g =
    let (treeEdges, cycleEdges) = decomposeGraph g
        treeIds = Set.fromList $ map edgeIdentifier treeEdges
        cycleIds = Set.fromList $ map edgeIdentifier cycleEdges
        intersection = Set.intersection treeIds cycleIds
    in counterexample ("Ambiguous classification. Shared IDs: " ++ show intersection) $
            Set.null intersection

prop_isSpanningTree :: ComputationalGraph -> Property
prop_isSpanningTree g@(ComputationalGraph m) =
    let (treeEdges, _) = decomposeGraph g
        nodeCount = Map.size m
    in counterexample ("Tree size invalid. Expected V-1 (" ++ show (nodeCount - 1) ++ "), got " ++ show (length treeEdges)) $
            if nodeCount > 0
                then length treeEdges == nodeCount - 1
                else null treeEdges

prop_isSpanningForest :: ComputationalGraph -> Property
prop_isSpanningForest g@(ComputationalGraph m) =
    let (treeEdges, _) = decomposeGraph g
        nodeCount = Map.size m
        compCount = length (findConnectedComponents g)
        expected = nodeCount - compCount
    in counterexample ("Forest size invalid. Expected V-k (" ++ show expected ++ "), got " ++ show (length treeEdges)) $
            length treeEdges == expected

checkSelfLoopClassification :: IO Bool
checkSelfLoopClassification = do
    let eLoop = InternalEdge (EdgeIdentifier 1) (NodeIdentifier 1) (NodeIdentifier 1) 5.0 1.0
        eTree = InternalEdge (EdgeIdentifier 2) (NodeIdentifier 1) (NodeIdentifier 2) 3.0 1.0
        g = ComputationalGraph $ Map.fromList
                [ (NodeIdentifier 1, [eLoop, eTree])
                , (NodeIdentifier 2, [])
                ]
        (treeEdges, cycleEdges) = decomposeGraph g
        ok = map edgeIdentifier treeEdges == [EdgeIdentifier 2]
          && map edgeIdentifier cycleEdges == [EdgeIdentifier 1]
    putStrLn $ (if ok then "  [OK] " else "  [FAIL] ") ++ "Self-loop on root node is classified as cycle edge"
    return ok

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.Graph.SpanningTree] Verifying Logic..."

    putStrLn "  Conservation of Mass"
    r1 <- isSuccess <$> quickCheckResult (forAll (genGraphWithConfig defaultGenConfig) prop_partitionConservation)

    putStrLn "  Orthogonality"
    r2 <- isSuccess <$> quickCheckResult (forAll (genGraphWithConfig defaultGenConfig) prop_disjointSets)

    putStrLn "  Spanning Tree Property (Connected)"
    r3 <- isSuccess <$> quickCheckResult (forAll genConnectedGraph prop_isSpanningTree)

    putStrLn "  Spanning Forest Property (Disconnected: |E_T| = |V| - k)"
    r4 <- isSuccess <$> quickCheckResult (forAll genDisconnectedGraph prop_isSpanningForest)

    r5 <- checkSelfLoopClassification

    return $ and [r1, r2, r3, r4, r5]
