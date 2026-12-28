{-# LANGUAGE StrictData #-}

module Hodge.IO.Mappers
    ( -- * DTO -> Domain (Validated & Unchecked)
      toSolverConfig
    , toValidatedDecompositionInput
    , toComputationalGraph
    , toHodgeRankInput
    , fromTextEdgesToGraph
    , fromTupleToGraph
      -- * Domain -> DTO
    , toApiErrorDto
    , toDecompositionResultDto
    , toHodgeRankResultDto
    ) where

import Data.Maybe (fromMaybe)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Hodge.Domain.Types as Dom
import qualified Hodge.Domain.Validation as Val
import qualified Hodge.IO.JsonDto as Dto

-- ============================================================================
-- DTO -> Domain
-- ============================================================================

toSolverConfig :: Maybe Double -> Maybe Int -> Dom.SolverConfig
toSolverConfig mTol mMaxIter = Dom.SolverConfig
    { Dom.solverTolerance     = fromMaybe (Dom.solverTolerance Dom.defaultSolverConfig) mTol
    , Dom.solverMaxIterations = mMaxIter
    }

-- | Validates a 'Dto.DecompositionRequestDto' and builds a '(SolverConfig, ComputationalGraph)'.
toValidatedDecompositionInput :: Dto.DecompositionRequestDto
                              -> Either Dom.ValidationError (Dom.SolverConfig, Dom.ComputationalGraph)
toValidatedDecompositionInput req = do
    cfg <- Val.validateSolverConfig
        (toSolverConfig (Dto.decompReqTolerance req) (Dto.decompReqMaxIterations req))
    let nodes = map Dom.NodeIdentifier (Dto.decompReqNodes req)
        edges = map toInternalEdge (Dto.decompReqEdges req)
    graph <- Val.validateGraphInput nodes edges
    Right (cfg, graph)

-- | Direct conversion from 'Dto.DecompositionRequestDto' to 'Dom.ComputationalGraph'
-- without semantic validation (prefer 'toValidatedDecompositionInput' at API boundaries).
toComputationalGraph :: Dto.DecompositionRequestDto -> Dom.ComputationalGraph
toComputationalGraph req =
    let initialMap = Map.fromList [ (Dom.NodeIdentifier n, []) | n <- Dto.decompReqNodes req ]
        edges = map toInternalEdge (Dto.decompReqEdges req)
        finalMap = foldr (\e acc -> Map.insertWith (++) (Dom.sourceNode e) [e] acc) initialMap edges
    in Dom.ComputationalGraph finalMap

toInternalEdge :: Dto.EdgeInputDto -> Dom.InternalEdge
toInternalEdge e = Dom.InternalEdge
    { Dom.edgeIdentifier  = Dom.EdgeIdentifier (Dto.edgeInputId e)
    , Dom.sourceNode      = Dom.NodeIdentifier (Dto.edgeInputFrom e)
    , Dom.destinationNode = Dom.NodeIdentifier (Dto.edgeInputTo e)
    , Dom.currentFlow     = Dto.edgeInputFlow e
    , Dom.edgeWeight      = fromMaybe 1.0 (Dto.edgeInputWeight e)
    }

-- | Converts a 'Dto.HodgeRankRequestDto' into domain solver config, optional
-- declared item IDs, and pairwise comparisons (validated by 'computeHodgeRankWithConfig').
toHodgeRankInput :: Dto.HodgeRankRequestDto
                 -> (Dom.SolverConfig, Maybe [Dom.NodeIdentifier], [Dom.PairwiseComparison])
toHodgeRankInput req =
    let cfg = toSolverConfig (Dto.rankReqTolerance req) (Dto.rankReqMaxIterations req)
        mItems = fmap (map Dom.NodeIdentifier) (Dto.rankReqItems req)
        comps = map toComparison (Dto.rankReqComparisons req)
    in (cfg, mItems, comps)
  where
    toComparison c = Dom.PairwiseComparison
        { Dom.comparisonFrom   = Dom.NodeIdentifier (Dto.compInputFrom c)
        , Dom.comparisonTo     = Dom.NodeIdentifier (Dto.compInputTo c)
        , Dom.comparisonScore  = Dto.compInputScore c
        , Dom.comparisonWeight = fromMaybe 1.0 (Dto.compInputWeight c)
        }

-- | Validates parsed text edges @(from, to, flow, weight)@ and builds a 'Dom.ComputationalGraph'.
fromTextEdgesToGraph :: [(Int, Int, Double, Double)]
                     -> Either Dom.ValidationError Dom.ComputationalGraph
fromTextEdgesToGraph edges =
    let uniqueNodes = Set.toAscList $ foldr
            (\(u, v, _, _) acc -> Set.insert (Dom.NodeIdentifier u) (Set.insert (Dom.NodeIdentifier v) acc))
            Set.empty
            edges
        domainEdges =
            [ Dom.InternalEdge
                { Dom.edgeIdentifier  = Dom.EdgeIdentifier idx
                , Dom.sourceNode      = Dom.NodeIdentifier u
                , Dom.destinationNode = Dom.NodeIdentifier v
                , Dom.currentFlow     = f
                , Dom.edgeWeight      = w
                }
            | (idx, (u, v, f, w)) <- zip [1 :: Int ..] edges
            ]
    in Val.validateGraphInput uniqueNodes domainEdges

-- | Unchecked conversion from unweighted @(from, to, flow)@ tuples (weight 1.0).
fromTupleToGraph :: [(Int, Int, Double)] -> Dom.ComputationalGraph
fromTupleToGraph edges =
    let uniqueNodes = Set.toAscList $ foldr (\(u, v, _) acc -> Set.insert u (Set.insert v acc)) Set.empty edges
        initialMap = Map.fromList [ (Dom.NodeIdentifier n, []) | n <- uniqueNodes ]
        domainEdges =
            [ Dom.InternalEdge
                { Dom.edgeIdentifier  = Dom.EdgeIdentifier idx
                , Dom.sourceNode      = Dom.NodeIdentifier u
                , Dom.destinationNode = Dom.NodeIdentifier v
                , Dom.currentFlow     = f
                , Dom.edgeWeight      = 1.0
                }
            | (idx, (u, v, f)) <- zip [1 :: Int ..] edges
            ]
        finalMap = foldr (\e acc -> Map.insertWith (++) (Dom.sourceNode e) [e] acc) initialMap domainEdges
    in Dom.ComputationalGraph finalMap

-- ============================================================================
-- Domain -> DTO
-- ============================================================================

toApiErrorDto :: Dom.ValidationError -> Dto.ApiErrorDto
toApiErrorDto err = Dto.ApiErrorDto
    { Dto.apiErrorCode    = Dom.errorCodeText (Dom.validationErrorCode err)
    , Dto.apiErrorMessage = Dom.validationErrorMessage err
    }

toDecompositionResultDto :: Dom.SimulationResult -> Dto.DecompositionResultDto
toDecompositionResultDto res = Dto.DecompositionResultDto
    { Dto.decompResNodes          = map toNodeDto (Dom.nodeResults res)
    , Dto.decompResEdges          = map toEdgeDto (Dom.edgeResults res)
    , Dto.decompResTriangles      = map toTriangleDto (Dom.triangleResults res)
    , Dto.decompResEnergy         = toEnergyDto (Dom.energyBreakdown res)
    , Dto.decompResIsConservative = Dom.isSystemConservative res
    , Dto.decompResDiagnostics    = Dto.DecompositionDiagnosticsDto
        { Dto.diagConnectedComponents = Dom.connectedComponents res
        , Dto.diagTriangleCount       = Dom.triangleCount res
        , Dto.diagPotentialSolver     = toSolverDiagDto (Dom.potentialDiagnostics res)
        , Dto.diagCurlSolver          = toSolverDiagDto (Dom.curlDiagnostics res)
        , Dto.diagOrthogonalityError  = Dom.orthogonalityError res
        }
    , Dto.decompResLabels         = Nothing
    }

toHodgeRankResultDto :: Dom.HodgeRankResult -> Dto.HodgeRankResultDto
toHodgeRankResultDto res = Dto.HodgeRankResultDto
    { Dto.hrResRanking                  = map toRankingDto (Dom.hodgeRanking res)
    , Dto.hrResMetrics                  = toMetricsDto (Dom.hodgeMetrics res)
    , Dto.hrResTopInconsistentTriangles = map toTriangleDto (Dom.topInconsistentTriangles res)
    , Dto.hrResDecomposition            = toDecompositionResultDto (Dom.hodgeDecomposition res)
    , Dto.hrResLabels                   = Nothing
    }

toNodeDto :: Dom.CalculatedNodeResult -> Dto.NodeResultDto
toNodeDto nr = Dto.NodeResultDto
    { Dto.nodeResultId         = unNode (Dom.resultNodeIdentifier nr)
    , Dto.nodeResultDivergence = Dom.divergenceValue nr
    , Dto.nodeResultPotential  = Dom.potentialValue nr
    , Dto.nodeResultComponent  = Dom.nodeComponent nr
    }

toEdgeDto :: Dom.CalculatedEdgeResult -> Dto.EdgeResultDto
toEdgeDto er = Dto.EdgeResultDto
    { Dto.edgeResultId       = unEdge (Dom.resultEdgeIdentifier er)
    , Dto.edgeResultFrom     = unNode (Dom.resultSource er)
    , Dto.edgeResultTo       = unNode (Dom.resultTarget er)
    , Dto.edgeResultFlow     = Dom.resultOriginalFlow er
    , Dto.edgeResultWeight   = Dom.resultEdgeWeight er
    , Dto.edgeResultGradient = Dom.gradientComponent er
    , Dto.edgeResultCurl     = Dom.curlComponent er
    , Dto.edgeResultHarmonic = Dom.harmonicComponent er
    }

toTriangleDto :: Dom.CalculatedTriangleResult -> Dto.TriangleResultDto
toTriangleDto tr =
    let (a, b, c) = Dom.triangleNodes tr
    in Dto.TriangleResultDto
        { Dto.triResultNodes         = [unNode a, unNode b, unNode c]
        , Dto.triResultCurlPotential = Dom.triangleCurlPotential tr
        , Dto.triResultFlowCurl      = Dom.triangleFlowCurl tr
        }

toEnergyDto :: Dom.EnergyBreakdown -> Dto.EnergyDto
toEnergyDto eb = Dto.EnergyDto
    { Dto.energyDtoTotal         = Dom.totalEnergy eb
    , Dto.energyDtoGradient      = Dom.gradientEnergy eb
    , Dto.energyDtoCurl          = Dom.curlEnergy eb
    , Dto.energyDtoHarmonic      = Dom.harmonicEnergy eb
    , Dto.energyDtoGradientRatio = Dom.gradientRatio eb
    , Dto.energyDtoCurlRatio     = Dom.curlRatio eb
    , Dto.energyDtoHarmonicRatio = Dom.harmonicRatio eb
    }

toSolverDiagDto :: Dom.SolverDiagnostics -> Dto.SolverDiagnosticsDto
toSolverDiagDto d = Dto.SolverDiagnosticsDto
    { Dto.solverDtoIterations  = Dom.solverIterations d
    , Dto.solverDtoConverged   = Dom.solverConverged d
    , Dto.solverDtoResidualInf = Dom.solverResidualInf d
    , Dto.solverDtoResidualL2  = Dom.solverResidualL2 d
    }

toRankingDto :: Dom.RankingEntry -> Dto.RankingEntryDto
toRankingDto r = Dto.RankingEntryDto
    { Dto.rankEntryRank      = Dom.itemRank r
    , Dto.rankEntryItem      = unNode (Dom.itemId r)
    , Dto.rankEntryScore     = Dom.itemScore r
    , Dto.rankEntryComponent = Dom.itemComponent r
    }

toMetricsDto :: Dom.HodgeRankMetrics -> Dto.HodgeRankMetricsDto
toMetricsDto m = Dto.HodgeRankMetricsDto
    { Dto.hrMetricsGlobalConsistency   = Dom.globalConsistency m
    , Dto.hrMetricsLocalInconsistency  = Dom.localInconsistency m
    , Dto.hrMetricsGlobalInconsistency = Dom.globalInconsistency m
    , Dto.hrMetricsTotalInconsistency  = Dom.totalInconsistency m
    , Dto.hrMetricsIsConnected         = Dom.isComparisonGraphConnected m
    , Dto.hrMetricsConnectedComponents = Dom.hodgeRankConnectedComponents m
    }

unNode :: Dom.NodeIdentifier -> Int
unNode (Dom.NodeIdentifier i) = i

unEdge :: Dom.EdgeIdentifier -> Int
unEdge (Dom.EdgeIdentifier i) = i
