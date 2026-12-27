{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE StrictData #-}

module Hodge.Domain.Validation
    ( isFiniteDouble
    , validateSolverConfig
    , validateGraphInput
    , validateComputationalGraph
    , validateHodgeRankInput
    ) where

import Control.Monad (foldM)
import Data.List (foldl')
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.Text as T
import Hodge.Domain.Types

-- | Returns True iff the floating-point value is neither NaN nor infinite.
isFiniteDouble :: Double -> Bool
isFiniteDouble x = not (isNaN x || isInfinite x)

-- | Validates PCG solver tolerance and optional iteration limit.
validateSolverConfig :: SolverConfig -> Either ValidationError SolverConfig
validateSolverConfig cfg
    | not (isFiniteDouble (solverTolerance cfg)) || solverTolerance cfg <= 0.0 =
        Left $ ValidationError InvalidSolverConfig
            "Solver tolerance must be a finite strictly positive number."
    | Just maxIters <- solverMaxIterations cfg, maxIters <= 0 =
        Left $ ValidationError InvalidSolverConfig
            "Solver maxIterations must be a strictly positive integer."
    | otherwise = Right cfg

-- | Validates raw node and edge lists and builds a 'ComputationalGraph'.
validateGraphInput :: [NodeIdentifier]
                   -> [InternalEdge]
                   -> Either ValidationError ComputationalGraph
validateGraphInput nodes edges
    | null nodes =
        Left $ ValidationError EmptyGraph
            "Graph must contain at least one node."
    | otherwise = do
        nodeSet <- checkUniqueNodes nodes
        _       <- checkUniqueEdges edges
        mapM_ (validateEdge nodeSet) edges
        let initialMap = Map.fromList [ (n, []) | n <- nodes ]
            finalMap   = foldr (\e acc -> Map.insertWith (++) (sourceNode e) [e] acc) initialMap edges
        Right (ComputationalGraph finalMap)

-- | Validates an existing 'ComputationalGraph' against all semantic invariants.
validateComputationalGraph :: ComputationalGraph
                           -> Either ValidationError ComputationalGraph
validateComputationalGraph graph@(ComputationalGraph adjMap)
    | Map.null adjMap =
        Left $ ValidationError EmptyGraph
            "Graph must contain at least one node."
    | otherwise = do
        let nodeSet = Map.keysSet adjMap
            allPairs = [ (u, e) | (u, es) <- Map.toList adjMap, e <- es ]
            allEdges = map snd allPairs
        _ <- checkUniqueEdges allEdges
        mapM_ (validateAdjacencyEntry nodeSet) allPairs
        Right graph

checkUniqueNodes :: [NodeIdentifier] -> Either ValidationError (Set.Set NodeIdentifier)
checkUniqueNodes = foldM step Set.empty
  where
    step seen nid@(NodeIdentifier rawId)
        | Set.member nid seen =
            Left $ ValidationError DuplicateNodeId $
                "Duplicate node identifier: " <> T.pack (show rawId)
        | otherwise = Right (Set.insert nid seen)

checkUniqueEdges :: [InternalEdge] -> Either ValidationError (Set.Set EdgeIdentifier)
checkUniqueEdges = foldM step Set.empty
  where
    step seen edge =
        let eid@(EdgeIdentifier rawId) = edgeIdentifier edge
        in if Set.member eid seen
           then Left $ ValidationError DuplicateEdgeId $
                    "Duplicate edge identifier: " <> T.pack (show rawId)
           else Right (Set.insert eid seen)

validateEdge :: Set.Set NodeIdentifier -> InternalEdge -> Either ValidationError ()
validateEdge nodeSet edge
    | not (Set.member u nodeSet) =
        Left $ ValidationError UnknownEndpoint $
            "Edge " <> showEdgeId eid <> " references undeclared source node " <> showNodeId u
    | not (Set.member v nodeSet) =
        Left $ ValidationError UnknownEndpoint $
            "Edge " <> showEdgeId eid <> " references undeclared target node " <> showNodeId v
    | not (isFiniteDouble (currentFlow edge)) =
        Left $ ValidationError NonFiniteFlow $
            "Edge " <> showEdgeId eid <> " has a non-finite flow value."
    | not (isFiniteDouble (edgeWeight edge)) || edgeWeight edge <= 0.0 =
        Left $ ValidationError InvalidWeight $
            "Edge " <> showEdgeId eid <> " must have a finite strictly positive weight."
    | otherwise = Right ()
  where
    eid = edgeIdentifier edge
    u   = sourceNode edge
    v   = destinationNode edge

validateAdjacencyEntry :: Set.Set NodeIdentifier
                       -> (NodeIdentifier, InternalEdge)
                       -> Either ValidationError ()
validateAdjacencyEntry nodeSet (keyNode, edge)
    | sourceNode edge /= keyNode =
        Left $ ValidationError UnknownEndpoint $
            "Edge " <> showEdgeId (edgeIdentifier edge)
            <> " is stored under node " <> showNodeId keyNode
            <> " but has sourceNode " <> showNodeId (sourceNode edge)
    | otherwise = validateEdge nodeSet edge

showNodeId :: NodeIdentifier -> T.Text
showNodeId (NodeIdentifier i) = T.pack (show i)

showEdgeId :: EdgeIdentifier -> T.Text
showEdgeId (EdgeIdentifier i) = T.pack (show i)

-- | Validates optional declared item IDs and pairwise comparisons for HodgeRank.
-- When 'Nothing' is passed for items, the item universe is inferred from the
-- comparison endpoints.
validateHodgeRankInput :: Maybe [NodeIdentifier]
                       -> [PairwiseComparison]
                       -> Either ValidationError ([NodeIdentifier], [PairwiseComparison])
validateHodgeRankInput mItems comps = case mItems of
    Just items
        | null items ->
            Left $ ValidationError EmptyGraph
                "HodgeRank items list must contain at least one item."
        | otherwise -> do
            itemSet <- checkUniqueNodes items
            mapM_ (validateComparison (Just itemSet)) comps
            Right (Set.toAscList itemSet, comps)
    Nothing
        | null comps ->
            Left $ ValidationError EmptyGraph
                "HodgeRank input must contain at least one item or comparison."
        | otherwise -> do
            mapM_ (validateComparison Nothing) comps
            let inferredSet = foldl'
                    (\acc c -> Set.insert (comparisonFrom c) (Set.insert (comparisonTo c) acc))
                    Set.empty
                    comps
            Right (Set.toAscList inferredSet, comps)

validateComparison :: Maybe (Set.Set NodeIdentifier)
                   -> PairwiseComparison
                   -> Either ValidationError ()
validateComparison mItemSet comp
    | Just itemSet <- mItemSet, not (Set.member u itemSet) =
        Left $ ValidationError UnknownEndpoint $
            "Comparison references undeclared item " <> showNodeId u
    | Just itemSet <- mItemSet, not (Set.member v itemSet) =
        Left $ ValidationError UnknownEndpoint $
            "Comparison references undeclared item " <> showNodeId v
    | u == v =
        Left $ ValidationError SelfComparison $
            "Self-comparison is not allowed on item " <> showNodeId u
    | not (isFiniteDouble (comparisonScore comp)) =
        Left $ ValidationError NonFiniteFlow $
            "Comparison between " <> showNodeId u <> " and " <> showNodeId v
            <> " has a non-finite score."
    | not (isFiniteDouble (comparisonWeight comp)) || comparisonWeight comp <= 0.0 =
        Left $ ValidationError InvalidWeight $
            "Comparison between " <> showNodeId u <> " and " <> showNodeId v
            <> " must have a finite strictly positive weight."
    | otherwise = Right ()
  where
    u = comparisonFrom comp
    v = comparisonTo comp
