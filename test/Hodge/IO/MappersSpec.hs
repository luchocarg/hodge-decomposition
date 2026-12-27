module Hodge.IO.MappersSpec (tests) where

import Data.List (sort)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Test.QuickCheck

import Hodge.Domain.Types
import Hodge.IO.JsonDto
import Hodge.IO.Mappers (fromTextEdgesToGraph, fromTupleToGraph, toComputationalGraph)
import Support.Generators (genConnectedGraph, genWeightedGraph)

prop_mapperRoundtrip :: ComputationalGraph -> Property
prop_mapperRoundtrip originalGraph =
    let dto = mockDecompositionRequestDto originalGraph
        mappedGraph = toComputationalGraph dto
    in counterexample "Data Corruption: JSON Roundtrip altered the graph structure or weights" $
            areGraphsEquivalent originalGraph mappedGraph

prop_sourceNodeIntegrity :: ComputationalGraph -> Property
prop_sourceNodeIntegrity g =
    let dto = mockDecompositionRequestDto g
        (ComputationalGraph m) = toComputationalGraph dto
        checkNode (u, edges) = all (\e -> sourceNode e == u) edges
        validNodes = filter checkNode (Map.toList m)
    in counterexample "Schema Violation: Edge 'sourceNode' contradicts adjacency map key" $
            length validNodes == Map.size m

prop_tupleMapperTopology :: ComputationalGraph -> Property
prop_tupleMapperTopology originalGraph =
    let tuples = toTuples originalGraph
        mappedGraph = fromTupleToGraph tuples
    in counterexample "Data Corruption: Tuple mapping altered topology or flow" $
            areGraphsTopologicallyEquivalent originalGraph mappedGraph

prop_textEdgesMapperWeighted :: ComputationalGraph -> Property
prop_textEdgesMapperWeighted originalGraph =
    let weightedTuples = toWeightedTuples originalGraph
    in case fromTextEdgesToGraph weightedTuples of
        Left err -> counterexample ("Unexpected validation error: " ++ show err) False
        Right mappedGraph ->
            counterexample "Data Corruption: Weighted text edge mapping altered topology, flow, or weight" $
                areGraphsTopologicallyEquivalent originalGraph mappedGraph

toTuples :: ComputationalGraph -> [(Int, Int, Double)]
toTuples (ComputationalGraph m) =
    let allEdges = concat (Map.elems m)
    in map (\e -> (toInt (sourceNode e), toInt (destinationNode e), currentFlow e)) allEdges
  where toInt (NodeIdentifier i) = i

toWeightedTuples :: ComputationalGraph -> [(Int, Int, Double, Double)]
toWeightedTuples (ComputationalGraph m) =
    let allEdges = concat (Map.elems m)
    in map (\e -> (toInt (sourceNode e), toInt (destinationNode e), currentFlow e, edgeWeight e)) allEdges
  where toInt (NodeIdentifier i) = i

areGraphsTopologicallyEquivalent :: ComputationalGraph -> ComputationalGraph -> Bool
areGraphsTopologicallyEquivalent (ComputationalGraph m1) (ComputationalGraph m2) =
    let nodes1 = Map.keysSet m1
        nodes2 = Map.keysSet m2
        extractData e = (destinationNode e, currentFlow e, edgeWeight e)
        sortEdges = sort . map extractData
        edgesMatch = all (\n ->
            let e1 = Map.findWithDefault [] n m1
                e2 = Map.findWithDefault [] n m2
            in sortEdges e1 == sortEdges e2
            ) (Set.toList nodes1)
    in nodes1 == nodes2 && edgesMatch

-- | Full isomorphism comparator verifying node sets and every edge field.
areGraphsEquivalent :: ComputationalGraph -> ComputationalGraph -> Bool
areGraphsEquivalent (ComputationalGraph m1) (ComputationalGraph m2) =
    let nodes1 = Map.keysSet m1
        nodes2 = Map.keysSet m2
        extractFull e = (edgeIdentifier e, sourceNode e, destinationNode e, currentFlow e, edgeWeight e)
        sortEdges = sort . map extractFull
        edgesMatch = all (\n ->
            let e1 = Map.findWithDefault [] n m1
                e2 = Map.findWithDefault [] n m2
            in sortEdges e1 == sortEdges e2
            ) (Set.toList nodes1)
    in nodes1 == nodes2 && edgesMatch

mockDecompositionRequestDto :: ComputationalGraph -> DecompositionRequestDto
mockDecompositionRequestDto (ComputationalGraph m) =
    DecompositionRequestDto
        { decompReqNodes         = map (\(NodeIdentifier i) -> i) (Map.keys m)
        , decompReqEdges         = concatMap toDtoEdges (Map.toList m)
        , decompReqTolerance     = Nothing
        , decompReqMaxIterations = Nothing
        }
  where
    toDtoEdges (u, edges) = map (toDtoEdge u) edges
    toDtoEdge (NodeIdentifier uId) edge = EdgeInputDto
        { edgeInputId     = let (EdgeIdentifier i) = edgeIdentifier edge in i
        , edgeInputFrom   = uId
        , edgeInputTo     = let (NodeIdentifier i) = destinationNode edge in i
        , edgeInputFlow   = currentFlow edge
        , edgeInputWeight = Just (edgeWeight edge)
        }

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.IO.Mappers] Verifying Boundary..."

    putStrLn "  Roundtrip Integrity (Weighted Domain -> DTO -> Domain)"
    r1 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_mapperRoundtrip)

    putStrLn "  SourceNode Consistency"
    r2 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_sourceNodeIntegrity)

    putStrLn "  Tuple Mapping Topology (Unweighted Text -> Domain)"
    r3 <- isSuccess <$> quickCheckResult (forAll genConnectedGraph prop_tupleMapperTopology)

    putStrLn "  Weighted Text Edges Mapping (Text -> Domain)"
    r4 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_textEdgesMapperWeighted)

    return $ and [r1, r2, r3, r4]
