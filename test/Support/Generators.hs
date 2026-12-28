{-# OPTIONS_GHC -Wno-orphans #-}

module Support.Generators
    ( genConnectedGraph
    , genWeightedGraph
    , genSmallWeightedGraph
    , genSmallDisconnectedGraph
    , genLargeGraph
    , genDisconnectedGraph
    , genMultiK4Graph
    , genExtremeWeightRatioGraph
    , genDisconnectedTwoNodeGraph
    , genPureTreeGraph
    , genTriangleFreeCycleGraph
    , genZeroFlowGraph
    , genGraphWithConfig
    , GraphGenConfig(..)
    , defaultGenConfig
    ) where

import Test.QuickCheck
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Hodge.Domain.Types

data GraphGenConfig = GraphGenConfig
    { minNodes    :: Int
    , maxNodes    :: Int
    , density     :: Double -- ^ 0.0 to 1.0
    , flowRange   :: (Double, Double)
    , weightRange :: (Double, Double)
    } deriving (Show, Eq)

defaultGenConfig :: GraphGenConfig
defaultGenConfig = GraphGenConfig
    { minNodes    = 2
    , maxNodes    = 20
    , density     = 0.3
    , flowRange   = (-100.0, 100.0)
    , weightRange = (1.0, 1.0)
    }

type RawEdge = (NodeIdentifier, NodeIdentifier)

instance Arbitrary ComputationalGraph where
    arbitrary = genGraphWithConfig defaultGenConfig

genConnectedGraph :: Gen ComputationalGraph
genConnectedGraph = arbitrary

-- | Connected graphs with strictly positive random edge weights.
genWeightedGraph :: Gen ComputationalGraph
genWeightedGraph = genGraphWithConfig defaultGenConfig
    { weightRange = (0.1, 25.0) }

-- | Small weighted connected graphs (|V| <= 15) suitable for direct dense oracle verification.
genSmallWeightedGraph :: Gen ComputationalGraph
genSmallWeightedGraph = do
    n <- choose (2, 15 :: Int)
    let dens = if n <= 9 then 0.35 else 0.18
    genGraphWithConfig defaultGenConfig
        { minNodes    = n
        , maxNodes    = n
        , density     = dens
        , flowRange   = (-50.0, 50.0)
        , weightRange = (0.2, 20.0)
        }

-- | Small disconnected weighted graphs (|V| <= 15) for direct oracle verification.
genSmallDisconnectedGraph :: Gen ComputationalGraph
genSmallDisconnectedGraph = do
    numComps <- choose (2, 3 :: Int)
    compSpecs <- vectorOf numComps (choose (1, 5 :: Int))
    buildComponents 1 1 compSpecs Map.empty
  where
    buildComponents _ _ [] acc = return (ComputationalGraph acc)
    buildComponents nextNodeId nextEdgeId (sz:rest) acc = do
        let nodes = map NodeIdentifier [nextNodeId .. nextNodeId + sz - 1]
        if sz == 1
            then buildComponents (nextNodeId + 1) nextEdgeId rest (Map.insert (head nodes) [] acc)
            else do
                skeleton <- genLinearSpanningTree nodes
                noise <- genCycleEdges nodes 0.3 skeleton
                let topology = skeleton ++ noise
                edges <- generateDomainEdgesWithStart nextEdgeId (-50.0, 50.0) (0.2, 10.0) topology
                let ComputationalGraph compMap = buildGraph nodes edges
                buildComponents (nextNodeId + sz) (nextEdgeId + length topology) rest (Map.unionWith (++) acc compMap)

-- | Larger weighted connected graphs (50..150 nodes) to stress PCG convergence.
genLargeGraph :: Gen ComputationalGraph
genLargeGraph = genGraphWithConfig defaultGenConfig
    { minNodes    = 50
    , maxNodes    = 150
    , density     = 0.04
    , flowRange   = (-100.0, 100.0)
    , weightRange = (0.2, 10.0)
    }

-- | Multi-component disconnected weighted graphs (2 to 4 components, including possible isolated nodes).
genDisconnectedGraph :: Gen ComputationalGraph
genDisconnectedGraph = do
    numComps <- choose (2, 4 :: Int)
    compSpecs <- vectorOf numComps (choose (1, 10 :: Int))
    buildComponents 1 1 compSpecs Map.empty
  where
    buildComponents _ _ [] acc = return (ComputationalGraph acc)
    buildComponents nextNodeId nextEdgeId (sz:rest) acc = do
        let nodes = map NodeIdentifier [nextNodeId .. nextNodeId + sz - 1]
        if sz == 1
            then
                let acc' = Map.insert (head nodes) [] acc
                in buildComponents (nextNodeId + sz) nextEdgeId rest acc'
            else do
                skeleton <- genLinearSpanningTree nodes
                noise <- genCycleEdges nodes 0.25 skeleton
                let topology = skeleton ++ noise
                edges <- generateDomainEdgesWithStart nextEdgeId (-100.0, 100.0) (0.2, 10.0) topology
                let ComputationalGraph compMap = buildGraph nodes edges
                    acc' = Map.unionWith (++) acc compMap
                buildComponents (nextNodeId + sz) (nextEdgeId + length topology) rest acc'

-- ============================================================================
-- Pathological Graph Generators
-- ============================================================================

-- | K_4 and multi-4-clique graphs where ker(L_2) /= {0} (each K_4 forms a 2-cycle).
-- Generates 1..3 K_4 cliques (either single K_4, vertex-glued, edge-glued, or bridged),
-- keeping |V| <= 12 so both PCG and the direct dense oracle can verify them.
genMultiK4Graph :: Gen ComputationalGraph
genMultiK4Graph = do
    numCliques <- choose (1, 3 :: Int)
    joinMode <- elements [0, 1, 2 :: Int] -- 0: vertex-shared, 1: edge-shared, 2: bridged
    let buildCliques 1 = ([NodeIdentifier 1 .. NodeIdentifier 4], k4Pairs 1 2 3 4)
        buildCliques k =
            let (prevNodes, prevPairs) = buildCliques (k - 1)
                NodeIdentifier maxId = maximum prevNodes
            in case joinMode of
                0 -> -- Share 1 vertex (maxId)
                    let a = maxId; b = maxId + 1; c = maxId + 2; d = maxId + 3
                        newNodes = prevNodes ++ map NodeIdentifier [b, c, d]
                    in (newNodes, prevPairs ++ k4Pairs a b c d)
                1 -> -- Share 2 vertices (edge maxId-1 -- maxId)
                    let a = maxId - 1; b = maxId; c = maxId + 1; d = maxId + 2
                        newNodes = prevNodes ++ map NodeIdentifier [c, d]
                    in (newNodes, prevPairs ++ k4Pairs a b c d)
                _ -> -- Disjoint K_4 connected by a bridge edge
                    let a = maxId + 1; b = maxId + 2; c = maxId + 3; d = maxId + 4
                        newNodes = prevNodes ++ map NodeIdentifier [a, b, c, d]
                        bridge = (NodeIdentifier maxId, NodeIdentifier a)
                    in (newNodes, prevPairs ++ [bridge] ++ k4Pairs a b c d)
        (nodes, rawPairs) = buildCliques numCliques
        uniqueUndirected = Set.toList $ Set.fromList
            [ (min u v, max u v) | (u, v) <- rawPairs, u /= v ]
    oriented <- mapM (\(u, v) -> do
        flipDir <- arbitrary
        return $ if flipDir then (v, u) else (u, v)
        ) uniqueUndirected
    edges <- generateDomainEdgesWithStart 1 (-50.0, 50.0) (0.2, 10.0) oriented
    return $ buildGraph nodes edges
  where
    k4Pairs a b c d =
        [ (NodeIdentifier x, NodeIdentifier y)
        | (x, y) <- [(a,b), (a,c), (a,d), (b,c), (b,d), (c,d)]
        ]

-- | Weighted connected graphs with extreme edge-weight ratios (w_max / w_min >= 1e6).
genExtremeWeightRatioGraph :: Gen ComputationalGraph
genExtremeWeightRatioGraph = do
    n <- choose (3, 12 :: Int)
    let nodes = map NodeIdentifier [1 .. n]
    skeleton <- genLinearSpanningTree nodes
    noise <- genCycleEdges nodes 0.25 skeleton
    let topology = skeleton ++ noise
        m = length topology
    -- Guarantee at least one tiny weight (<= 1e-3) and one huge weight (>= 1e3)
    -- so w_max / w_min >= 1e6 unconditionally.
    lowIdx <- choose (0, m - 1)
    highIdx <- choose (0, m - 1) `suchThat` (/= lowIdx)
    edges <- mapM (\(idx0, (u, v)) -> do
        f <- choose (-50.0, 50.0)
        w <- if idx0 == lowIdx
             then choose (1e-4, 1e-3)
             else if idx0 == highIdx
             then choose (1e3, 1e4)
             else do
                 -- Log-uniform across [1e-3, 1e3]
                 exp10 <- choose (-3.0, 3.0 :: Double)
                 return (10.0 ** exp10)
        let edge = InternalEdge
                { edgeIdentifier  = EdgeIdentifier (idx0 + 1)
                , sourceNode      = u
                , destinationNode = v
                , currentFlow     = f
                , edgeWeight      = w
                }
        return (u, edge)
        ) (zip [0 ..] topology)
    return $ buildGraph nodes edges

-- | Disconnected graphs explicitly containing isolated 2-node components
-- (single-edge components), optionally alongside a larger or singleton component.
genDisconnectedTwoNodeGraph :: Gen ComputationalGraph
genDisconnectedTwoNodeGraph = do
    numPairs <- choose (2, 4 :: Int)
    includeExtra <- arbitrary
    extraSizes <- if includeExtra
                  then do
                      sz <- elements [1, 3, 4 :: Int]
                      return [sz]
                  else return []
    let compSpecs = replicate numPairs 2 ++ extraSizes
    buildComponents 1 1 compSpecs Map.empty
  where
    buildComponents _ _ [] acc = return (ComputationalGraph acc)
    buildComponents nextNodeId nextEdgeId (sz:rest) acc = do
        let nodes = map NodeIdentifier [nextNodeId .. nextNodeId + sz - 1]
        if sz == 1
            then buildComponents (nextNodeId + 1) nextEdgeId rest (Map.insert (head nodes) [] acc)
            else do
                skeleton <- genLinearSpanningTree nodes
                noise <- if sz >= 3 then genCycleEdges nodes 0.35 skeleton else return []
                let topology = skeleton ++ noise
                edges <- generateDomainEdgesWithStart nextEdgeId (-50.0, 50.0) (0.2, 15.0) topology
                let ComputationalGraph compMap = buildGraph nodes edges
                buildComponents (nextNodeId + sz) (nextEdgeId + length topology) rest (Map.unionWith (++) acc compMap)

-- | Pure weighted trees (|E| = |V| - 1, acyclic): guaranteed f_curl = f_harm = 0.
genPureTreeGraph :: Gen ComputationalGraph
genPureTreeGraph = do
    n <- choose (2, 15 :: Int)
    let nodes = map NodeIdentifier [1 .. n]
    -- Build a random labeled tree (not just a path): each node i connects to a random earlier node
    shuffled <- shuffle nodes
    rawEdges <- mapM (\k -> do
        parentIdx <- choose (0, k - 1)
        let u = shuffled !! parentIdx
            v = shuffled !! k
        flipDir <- arbitrary
        return $ if flipDir then (v, u) else (u, v)
        ) [1 .. n - 1]
    edges <- generateDomainEdgesWithStart 1 (-50.0, 50.0) (0.1, 20.0) rawEdges
    return $ buildGraph nodes edges

-- | Triangle-free graphs containing cycles of length >= 4 (girth >= 4): guaranteed f_curl = 0.
-- Randomly generates either a chordless cycle C_L (L in 4..15, odd or even) or an even cycle
-- with bipartite chords (preserving zero odd cycles and zero triangles).
genTriangleFreeCycleGraph :: Gen ComputationalGraph
genTriangleFreeCycleGraph = oneof [genChordlessCycle, genBipartiteCycleWithChords]
  where
    genChordlessCycle = do
        len <- choose (4, 15 :: Int)
        let nodes = map NodeIdentifier [1 .. len]
            cyclePairs =
                [ (NodeIdentifier i, NodeIdentifier (if i == len then 1 else i + 1))
                | i <- [1 .. len]
                ]
        oriented <- mapM (\(u, v) -> do
            flipDir <- arbitrary
            return $ if flipDir then (v, u) else (u, v)
            ) cyclePairs
        edges <- generateDomainEdgesWithStart 1 (-50.0, 50.0) (0.2, 20.0) oriented
        return $ buildGraph nodes edges

    genBipartiteCycleWithChords = do
        halfL <- choose (2, 7 :: Int)
        let len = 2 * halfL
            nodes = map NodeIdentifier [1 .. len]
            cyclePairs =
                [ (NodeIdentifier i, NodeIdentifier (if i == len then 1 else i + 1))
                | i <- [1 .. len]
                ]
            existingSet = Set.fromList [ (min u v, max u v) | (u, v) <- cyclePairs ]
            bipartiteChords =
                [ (NodeIdentifier i, NodeIdentifier j)
                | i <- [1, 3 .. len - 1]
                , j <- [2, 4 .. len]
                , not (Set.member (min (NodeIdentifier i) (NodeIdentifier j), max (NodeIdentifier i) (NodeIdentifier j)) existingSet)
                ]
        extraCount <- choose (0, min 3 (length bipartiteChords))
        shuffledChords <- shuffle bipartiteChords
        let selected = cyclePairs ++ take extraCount shuffledChords
        oriented <- mapM (\(u, v) -> do
            flipDir <- arbitrary
            return $ if flipDir then (v, u) else (u, v)
            ) selected
        edges <- generateDomainEdgesWithStart 1 (-50.0, 50.0) (0.2, 20.0) oriented
        return $ buildGraph nodes edges

-- | Degenerate zero-flow weighted graphs (||f||_w^2 == 0) across varied topologies.
genZeroFlowGraph :: Gen ComputationalGraph
genZeroFlowGraph = do
    baseGraph <- oneof
        [ genSmallWeightedGraph
        , genSmallDisconnectedGraph
        , genMultiK4Graph
        , genPureTreeGraph
        ]
    let ComputationalGraph adjMap = baseGraph
        zeroed = Map.map (map (\e -> e { currentFlow = 0.0 })) adjMap
    return (ComputationalGraph zeroed)

-- ============================================================================
-- Generic Configurable Generator Helpers
-- ============================================================================

genGraphWithConfig :: GraphGenConfig -> Gen ComputationalGraph
genGraphWithConfig config = do
    nodes <- genNodeUniverse (minNodes config) (maxNodes config)
    skeleton <- genLinearSpanningTree nodes
    noise <- genCycleEdges nodes (density config) skeleton
    let topology = skeleton ++ noise
    weightedEdges <- generateDomainEdgesWithStart 1 (flowRange config) (weightRange config) topology
    return $ buildGraph nodes weightedEdges

genNodeUniverse :: Int -> Int -> Gen [NodeIdentifier]
genNodeUniverse minN maxN = do
    count <- choose (minN, maxN)
    return $ map NodeIdentifier [1 .. count]

genLinearSpanningTree :: [NodeIdentifier] -> Gen [RawEdge]
genLinearSpanningTree nodes = do
    shuffled <- shuffle nodes
    return $ zip shuffled (drop 1 shuffled)

genCycleEdges :: [NodeIdentifier] -> Double -> [RawEdge] -> Gen [RawEdge]
genCycleEdges nodes dens existingEdges = do
    let maxPossibleEdges = length nodes * (length nodes - 1)
        targetNoiseCount = floor $ fromIntegral maxPossibleEdges * dens
        existingSet = Set.fromList existingEdges
        allPossiblePairs = [ (u, v) | u <- nodes, v <- nodes, u /= v ]
        candidatePairs = filter (\edge -> not (Set.member edge existingSet)) allPossiblePairs
    shuffledCandidates <- shuffle candidatePairs
    return $ take targetNoiseCount shuffledCandidates

generateDomainEdgesWithStart :: Int
                             -> (Double, Double)
                             -> (Double, Double)
                             -> [RawEdge]
                             -> Gen [(NodeIdentifier, InternalEdge)]
generateDomainEdgesWithStart startId fRange wRange rawEdges =
    mapM toDomainPair (zip [startId ..] rawEdges)
  where
    toDomainPair (idx, (u, v)) = do
        f <- choose fRange
        w <- if fst wRange == snd wRange then return (fst wRange) else choose wRange
        let edge = InternalEdge
                { edgeIdentifier  = EdgeIdentifier idx
                , sourceNode      = u
                , destinationNode = v
                , currentFlow     = f
                , edgeWeight      = w
                }
        return (u, edge)

buildGraph :: [NodeIdentifier] -> [(NodeIdentifier, InternalEdge)] -> ComputationalGraph
buildGraph nodes edgeList = ComputationalGraph $
    Map.unionWith (++) edgesMap emptyNodesMap
  where
    emptyNodesMap = Map.fromList [ (n, []) | n <- nodes ]
    edgesMap = Map.fromListWith (++) [ (u, [e]) | (u, e) <- edgeList ]
