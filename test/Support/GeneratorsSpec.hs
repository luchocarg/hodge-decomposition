module Support.GeneratorsSpec (tests) where

import Test.QuickCheck
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Hodge.Domain.Types
import Hodge.Math.Simplicial (findCliqueTriangles)
import Support.Generators
    ( genConnectedGraph
    , genDisconnectedTwoNodeGraph
    , genExtremeWeightRatioGraph
    , genMultiK4Graph
    , genPureTreeGraph
    , genTriangleFreeCycleGraph
    , genZeroFlowGraph
    )

prop_nonTrivial :: ComputationalGraph -> Property
prop_nonTrivial (ComputationalGraph m) =
    counterexample ("Size violation: " ++ show (Map.size m) ++ " min 2 nodes required)") $
        Map.size m >= 2

prop_edgesAreValid :: ComputationalGraph -> Property
prop_edgesAreValid (ComputationalGraph m) =
    let existingNodes = Map.keysSet m
        allEdges = concat (Map.elems m)
        destinations = map destinationNode allEdges
        dangling = filter (\d -> not (Set.member d existingNodes)) destinations
    in counterexample ("Referential integrity failure. Invalid targets: " ++ show dangling) $
            null dangling

prop_isConnected :: ComputationalGraph -> Property
prop_isConnected g@(ComputationalGraph m) =
    let allNodes = Map.keysSet m
        root = fst $ Map.findMin m
        reachable = getReachableNodesUndirected root g
        missing = Set.difference allNodes reachable
    in counterexample ("Graph fragmentation. Unreachable nodes: " ++ show missing) $
            reachable == allNodes

prop_uniqueEdgeIds :: ComputationalGraph -> Property
prop_uniqueEdgeIds (ComputationalGraph m) =
    let allEdges = concat (Map.elems m)
        ids = map edgeIdentifier allEdges
        uniqueIds = Set.fromList ids
    in counterexample "Duplicate Edge IDs detected" $
            length ids == Set.size uniqueIds

prop_noSelfLoops :: ComputationalGraph -> Property
prop_noSelfLoops (ComputationalGraph m) =
    let hasSelfLoop (u, edges) = any (\e -> destinationNode e == u) edges
        badNodes = filter hasSelfLoop (Map.toList m)
    in counterexample ("Self-loops detected at nodes: " ++ show (map fst badNodes)) $
            null badNodes

prop_noMultiEdges :: ComputationalGraph -> Property
prop_noMultiEdges (ComputationalGraph m) =
    let allEdges = concat (Map.elems m)
        rawPairs = map (\e -> (sourceNode e, destinationNode e)) allEdges
        uniquePairs = Set.fromList rawPairs
    in counterexample ("Multi-edges detected, count: " ++ show (length rawPairs) ++ " Unique: " ++ show (Set.size uniquePairs)) $
            length rawPairs == Set.size uniquePairs

getReachableNodesUndirected :: NodeIdentifier -> ComputationalGraph -> Set.Set NodeIdentifier
getReachableNodesUndirected root graph =
    bfs (Set.singleton root) [root] (toUndirectedAdjacency graph)
  where
    bfs visited [] _ = visited
    bfs visited (u:queue) adj =
        let neighbors = Map.findWithDefault [] u adj
            newNodes = filter (\n -> not (Set.member n visited)) neighbors
        in bfs (Set.union visited (Set.fromList newNodes)) (queue ++ newNodes) adj

toUndirectedAdjacency :: ComputationalGraph -> Map.Map NodeIdentifier [NodeIdentifier]
toUndirectedAdjacency (ComputationalGraph m) =
    Map.foldlWithKey' addEdges Map.empty m
  where
    addEdges accMap u edges =
        let dests = map destinationNode edges
            acc1 = foldl (\acc v -> Map.insertWith (++) u [v] acc) accMap dests
            acc2 = foldl (\acc v -> Map.insertWith (++) v [u] acc) acc1 dests
        in acc2

tests :: IO Bool
tests = do
    putStrLn "\n[Support.Generators] Verifying Axioms..."

    putStrLn "  Minimum Size (>=2)"
    r1 <- isSuccess <$> quickCheckResult (forAll genConnectedGraph prop_nonTrivial)

    putStrLn "  Referential Integrity"
    r2 <- isSuccess <$> quickCheckResult (forAll genConnectedGraph prop_edgesAreValid)

    putStrLn "  Global Connectivity"
    r3 <- isSuccess <$> quickCheckWithResult stdArgs { maxSuccess = 500 } (forAll genConnectedGraph prop_isConnected)

    putStrLn "  ID Uniqueness"
    r4 <- isSuccess <$> quickCheckResult (forAll genConnectedGraph prop_uniqueEdgeIds)

    putStrLn "  Topological Simplicity"
    r5 <- isSuccess <$> quickCheckResult (forAll genConnectedGraph prop_noSelfLoops)

    putStrLn "  Simple Graph"
    r6 <- isSuccess <$> quickCheckResult (forAll genConnectedGraph prop_noMultiEdges)

    putStrLn "  Pathological Generators: Multi-K4 (>= 4 triangles)"
    r7 <- isSuccess <$> quickCheckResult (forAll genMultiK4Graph $ \g ->
        length (findCliqueTriangles g) >= 4)

    putStrLn "  Pathological Generators: Extreme Weight Ratios (w_max / w_min >= 1e6)"
    r8 <- isSuccess <$> quickCheckResult (forAll genExtremeWeightRatioGraph $ \(ComputationalGraph m) ->
        let ws = map edgeWeight (concat (Map.elems m))
        in not (null ws) && (maximum ws / minimum ws) >= 1e6)

    putStrLn "  Pathological Generators: Pure Trees (|E| == |V| - 1, connected, 0 triangles)"
    r9 <- isSuccess <$> quickCheckResult (forAll genPureTreeGraph $ \g@(ComputationalGraph m) ->
        length (concat (Map.elems m)) == Map.size m - 1 && null (findCliqueTriangles g))

    putStrLn "  Pathological Generators: Triangle-Free Cycles (|E| >= |V| >= 4, 0 triangles)"
    r10 <- isSuccess <$> quickCheckResult (forAll genTriangleFreeCycleGraph $ \g@(ComputationalGraph m) ->
        Map.size m >= 4 && length (concat (Map.elems m)) >= Map.size m && null (findCliqueTriangles g))

    putStrLn "  Pathological Generators: Disconnected with Isolated 2-Node Components"
    r11 <- isSuccess <$> quickCheckResult (forAll genDisconnectedTwoNodeGraph $ \(ComputationalGraph m) ->
        Map.size m >= 4 && not (null (concat (Map.elems m))))

    putStrLn "  Pathological Generators: Degenerate Zero-Flow (||f||_w^2 == 0)"
    r12 <- isSuccess <$> quickCheckResult (forAll genZeroFlowGraph $ \(ComputationalGraph m) ->
        all (\e -> currentFlow e == 0.0) (concat (Map.elems m)))

    return $ and [r1, r2, r3, r4, r5, r6, r7, r8, r9, r10, r11, r12]
