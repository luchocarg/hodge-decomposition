{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE StrictData #-}

module Hodge.Rank.HodgeRank
    ( aggregateComparisons
    , computeHodgeRank
    , computeHodgeRankWithConfig
    , defaultTopTrianglesLimit
    ) where

import Data.List (foldl', sortOn)
import qualified Data.Map.Strict as Map
import Data.Ord (Down(..))
import qualified Hodge.Domain.Types as Dom
import Hodge.Domain.Validation (validateHodgeRankInput, validateSolverConfig)
import Hodge.Math.Decomposition (decomposeWithConfig)

-- | Maximum number of triangles returned in 'Dom.topInconsistentTriangles'.
defaultTopTrianglesLimit :: Int
defaultTopTrianglesLimit = 10

-- | Aggregates raw weighted pairwise comparisons into a simple weighted
-- oriented graph where each unordered pair @{i, j}@ (@i < j@) yields one edge
-- @i -> j@ with total weight @W_ij = sum w_r@ and skew-symmetric weighted mean
-- flow @Y_ij = (sum sigma_r w_r s_r) / W_ij@.
aggregateComparisons :: [Dom.NodeIdentifier]
                     -> [Dom.PairwiseComparison]
                     -> Dom.ComputationalGraph
aggregateComparisons items comps =
    let aggMap :: Map.Map (Dom.NodeIdentifier, Dom.NodeIdentifier) (Double, Double)
        aggMap = foldl' step Map.empty comps

        step acc c =
            let u = Dom.comparisonFrom c
                v = Dom.comparisonTo c
                s = Dom.comparisonScore c
                w = Dom.comparisonWeight c
            in if u == v
               then acc
               else
                   let (key, sigma) = if u < v then ((u, v), 1.0) else ((v, u), -1.0)
                       !contrib = sigma * w * s
                   in Map.insertWith (\(w1, s1) (w2, s2) -> (w1 + w2, s1 + s2)) key (w, contrib) acc

        initialAdj = Map.fromList [ (item, []) | item <- items ]

        aggregatedEdges =
            [ Dom.InternalEdge
                { Dom.edgeIdentifier  = Dom.EdgeIdentifier eid
                , Dom.sourceNode      = i
                , Dom.destinationNode = j
                , Dom.currentFlow     = weightedSum / totalW
                , Dom.edgeWeight      = totalW
                }
            | (eid, ((i, j), (totalW, weightedSum))) <- zip [1 :: Int ..] (Map.toAscList aggMap)
            ]

        finalAdj = foldr
            (\e acc -> Map.insertWith (++) (Dom.sourceNode e) [e] acc)
            initialAdj
            aggregatedEdges
    in Dom.ComputationalGraph finalAdj

-- | Runs HodgeRank with 'Dom.defaultSolverConfig'.
computeHodgeRank :: Maybe [Dom.NodeIdentifier]
                 -> [Dom.PairwiseComparison]
                 -> Either Dom.ValidationError Dom.HodgeRankResult
computeHodgeRank = computeHodgeRankWithConfig Dom.defaultSolverConfig

-- | Validates pairwise comparisons, aggregates them into a weighted graph,
-- executes three-term combinatorial Hodge decomposition, and extracts global
-- rankings, consistency ratios ($R^2$, local/global inconsistency), and
-- top Condorcet inconsistent triangles.
computeHodgeRankWithConfig :: Dom.SolverConfig
                           -> Maybe [Dom.NodeIdentifier]
                           -> [Dom.PairwiseComparison]
                           -> Either Dom.ValidationError Dom.HodgeRankResult
computeHodgeRankWithConfig cfg mItems comps = do
    validCfg <- validateSolverConfig cfg
    (items, validComps) <- validateHodgeRankInput mItems comps
    let graph  = aggregateComparisons items validComps
        decomp = decomposeWithConfig validCfg graph

        sortedNodes = sortOn
            (\nr -> (Down (Dom.potentialValue nr), Dom.resultNodeIdentifier nr))
            (Dom.nodeResults decomp)

        ranking =
            [ Dom.RankingEntry
                { Dom.itemRank      = r
                , Dom.itemId        = Dom.resultNodeIdentifier nr
                , Dom.itemScore     = Dom.potentialValue nr
                , Dom.itemComponent = Dom.nodeComponent nr
                }
            | (r, nr) <- zip [1 :: Int ..] sortedNodes
            ]

        eb = Dom.energyBreakdown decomp
        !k = Dom.connectedComponents decomp
        metrics = Dom.HodgeRankMetrics
            { Dom.globalConsistency            = Dom.gradientRatio eb
            , Dom.localInconsistency           = Dom.curlRatio eb
            , Dom.globalInconsistency          = Dom.harmonicRatio eb
            , Dom.totalInconsistency           = Dom.curlRatio eb + Dom.harmonicRatio eb
            , Dom.isComparisonGraphConnected   = k == 1
            , Dom.hodgeRankConnectedComponents = k
            }

        inconsistentTris =
            take defaultTopTrianglesLimit
            $ sortOn (\t -> ( Down (abs (Dom.triangleFlowCurl t))
                            , Down (abs (Dom.triangleCurlPotential t))
                            , Dom.triangleNodes t
                            ))
            $ filter (\t -> abs (Dom.triangleFlowCurl t) > 1e-9)
            $ Dom.triangleResults decomp

    Right Dom.HodgeRankResult
        { Dom.hodgeRanking             = ranking
        , Dom.hodgeMetrics             = metrics
        , Dom.topInconsistentTriangles = inconsistentTris
        , Dom.hodgeDecomposition       = decomp
        }
