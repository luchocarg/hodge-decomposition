module Support.Generators
    ( genConnectedGraph
    , genWeightedGraph
    , genLargeGraph
    , genDisconnectedGraph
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
