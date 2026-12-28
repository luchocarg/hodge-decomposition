{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE StrictData #-}

module Hodge.IO.JsonDto
    ( -- * Unified Response Envelope
      ApiErrorDto(..)
    , ApiResponseDto(..)
      -- * Decomposition Request / Response DTOs (0.2.0.0)
    , EdgeInputDto(..)
    , DecompositionRequestDto(..)
    , NodeResultDto(..)
    , EdgeResultDto(..)
    , TriangleResultDto(..)
    , EnergyDto(..)
    , SolverDiagnosticsDto(..)
    , DecompositionDiagnosticsDto(..)
    , DecompositionResultDto(..)
      -- * HodgeRank Request / Response DTOs (0.2.0.0)
    , ComparisonInputDto(..)
    , HodgeRankRequestDto(..)
    , RankingEntryDto(..)
    , HodgeRankMetricsDto(..)
    , HodgeRankResultDto(..)
    ) where

import Data.Aeson
import Data.Map.Strict (Map)
import Data.Text (Text)

-- ============================================================================
-- Unified Response Envelope
-- ============================================================================

data ApiErrorDto = ApiErrorDto
    { apiErrorCode    :: !Text
    , apiErrorMessage :: !Text
    } deriving (Show, Eq)

instance ToJSON ApiErrorDto where
    toJSON err = object
        [ "code"    .= apiErrorCode err
        , "message" .= apiErrorMessage err
        ]

instance FromJSON ApiErrorDto where
    parseJSON = withObject "ApiErrorDto" $ \v -> ApiErrorDto
        <$> v .: "code"
        <*> v .: "message"

data ApiResponseDto a
    = ApiSuccess !a
    | ApiFailure !ApiErrorDto
    deriving (Show, Eq)

instance ToJSON a => ToJSON (ApiResponseDto a) where
    toJSON (ApiSuccess res) = object
        [ "ok"     .= True
        , "result" .= res
        ]
    toJSON (ApiFailure err) = object
        [ "ok"    .= False
        , "error" .= err
        ]

instance FromJSON a => FromJSON (ApiResponseDto a) where
    parseJSON = withObject "ApiResponseDto" $ \v -> do
        ok <- v .: "ok"
        if ok
            then ApiSuccess <$> v .: "result"
            else ApiFailure <$> v .: "error"

-- ============================================================================
-- Decomposition Request / Response DTOs
-- ============================================================================

data EdgeInputDto = EdgeInputDto
    { edgeInputId     :: !Int
    , edgeInputFrom   :: !Int
    , edgeInputTo     :: !Int
    , edgeInputFlow   :: !Double
    , edgeInputWeight :: !(Maybe Double)
    } deriving (Show, Eq)

instance FromJSON EdgeInputDto where
    parseJSON = withObject "EdgeInputDto" $ \v -> EdgeInputDto
        <$> v .: "id"
        <*> v .: "from"
        <*> v .: "to"
        <*> v .: "flow"
        <*> v .:? "weight"

instance ToJSON EdgeInputDto where
    toJSON e = object $
        [ "id"   .= edgeInputId e
        , "from" .= edgeInputFrom e
        , "to"   .= edgeInputTo e
        , "flow" .= edgeInputFlow e
        ] ++ maybe [] (\w -> ["weight" .= w]) (edgeInputWeight e)

data DecompositionRequestDto = DecompositionRequestDto
    { decompReqNodes         :: ![Int]
    , decompReqEdges         :: ![EdgeInputDto]
    , decompReqTolerance     :: !(Maybe Double)
    , decompReqMaxIterations :: !(Maybe Int)
    } deriving (Show, Eq)

instance FromJSON DecompositionRequestDto where
    parseJSON = withObject "DecompositionRequestDto" $ \v -> DecompositionRequestDto
        <$> v .: "nodes"
        <*> v .: "edges"
        <*> v .:? "tolerance"
        <*> v .:? "maxIterations"

instance ToJSON DecompositionRequestDto where
    toJSON req = object $
        [ "nodes" .= decompReqNodes req
        , "edges" .= decompReqEdges req
        ]
        ++ maybe [] (\t -> ["tolerance" .= t]) (decompReqTolerance req)
        ++ maybe [] (\m -> ["maxIterations" .= m]) (decompReqMaxIterations req)

data NodeResultDto = NodeResultDto
    { nodeResultId         :: !Int
    , nodeResultDivergence :: !Double
    , nodeResultPotential  :: !Double
    , nodeResultComponent  :: !Int
    } deriving (Show, Eq)

instance ToJSON NodeResultDto where
    toJSON n = object
        [ "id"         .= nodeResultId n
        , "divergence" .= nodeResultDivergence n
        , "potential"  .= nodeResultPotential n
        , "component"  .= nodeResultComponent n
        ]

instance FromJSON NodeResultDto where
    parseJSON = withObject "NodeResultDto" $ \v -> NodeResultDto
        <$> v .: "id"
        <*> v .: "divergence"
        <*> v .: "potential"
        <*> v .: "component"

data EdgeResultDto = EdgeResultDto
    { edgeResultId       :: !Int
    , edgeResultFrom     :: !Int
    , edgeResultTo       :: !Int
    , edgeResultFlow     :: !Double
    , edgeResultWeight   :: !Double
    , edgeResultGradient :: !Double
    , edgeResultCurl     :: !Double
    , edgeResultHarmonic :: !Double
    } deriving (Show, Eq)

instance ToJSON EdgeResultDto where
    toJSON e = object
        [ "id"       .= edgeResultId e
        , "from"     .= edgeResultFrom e
        , "to"       .= edgeResultTo e
        , "flow"     .= edgeResultFlow e
        , "weight"   .= edgeResultWeight e
        , "gradient" .= edgeResultGradient e
        , "curl"     .= edgeResultCurl e
        , "harmonic" .= edgeResultHarmonic e
        ]

instance FromJSON EdgeResultDto where
    parseJSON = withObject "EdgeResultDto" $ \v -> EdgeResultDto
        <$> v .: "id"
        <*> v .: "from"
        <*> v .: "to"
        <*> v .: "flow"
        <*> v .: "weight"
        <*> v .: "gradient"
        <*> v .: "curl"
        <*> v .: "harmonic"

data TriangleResultDto = TriangleResultDto
    { triResultNodes         :: ![Int]
    , triResultCurlPotential :: !Double
    , triResultFlowCurl      :: !Double
    } deriving (Show, Eq)

instance ToJSON TriangleResultDto where
    toJSON t = object
        [ "nodes"         .= triResultNodes t
        , "curlPotential" .= triResultCurlPotential t
        , "flowCurl"      .= triResultFlowCurl t
        ]

instance FromJSON TriangleResultDto where
    parseJSON = withObject "TriangleResultDto" $ \v -> TriangleResultDto
        <$> v .: "nodes"
        <*> v .: "curlPotential"
        <*> v .: "flowCurl"

data EnergyDto = EnergyDto
    { energyDtoTotal         :: !Double
    , energyDtoGradient      :: !Double
    , energyDtoCurl          :: !Double
    , energyDtoHarmonic      :: !Double
    , energyDtoGradientRatio :: !Double
    , energyDtoCurlRatio     :: !Double
    , energyDtoHarmonicRatio :: !Double
    } deriving (Show, Eq)

instance ToJSON EnergyDto where
    toJSON e = object
        [ "total"         .= energyDtoTotal e
        , "gradient"      .= energyDtoGradient e
        , "curl"          .= energyDtoCurl e
        , "harmonic"      .= energyDtoHarmonic e
        , "gradientRatio" .= energyDtoGradientRatio e
        , "curlRatio"     .= energyDtoCurlRatio e
        , "harmonicRatio" .= energyDtoHarmonicRatio e
        ]

instance FromJSON EnergyDto where
    parseJSON = withObject "EnergyDto" $ \v -> EnergyDto
        <$> v .: "total"
        <*> v .: "gradient"
        <*> v .: "curl"
        <*> v .: "harmonic"
        <*> v .: "gradientRatio"
        <*> v .: "curlRatio"
        <*> v .: "harmonicRatio"

data SolverDiagnosticsDto = SolverDiagnosticsDto
    { solverDtoIterations  :: !Int
    , solverDtoConverged   :: !Bool
    , solverDtoResidualInf :: !Double
    , solverDtoResidualL2  :: !Double
    } deriving (Show, Eq)

instance ToJSON SolverDiagnosticsDto where
    toJSON d = object
        [ "iterations"  .= solverDtoIterations d
        , "converged"   .= solverDtoConverged d
        , "residualInf" .= solverDtoResidualInf d
        , "residualL2"  .= solverDtoResidualL2 d
        ]

instance FromJSON SolverDiagnosticsDto where
    parseJSON = withObject "SolverDiagnosticsDto" $ \v -> SolverDiagnosticsDto
        <$> v .: "iterations"
        <*> v .: "converged"
        <*> v .: "residualInf"
        <*> v .: "residualL2"

data DecompositionDiagnosticsDto = DecompositionDiagnosticsDto
    { diagConnectedComponents :: !Int
    , diagTriangleCount       :: !Int
    , diagPotentialSolver     :: !SolverDiagnosticsDto
    , diagCurlSolver          :: !SolverDiagnosticsDto
    , diagOrthogonalityError  :: !Double
    } deriving (Show, Eq)

instance ToJSON DecompositionDiagnosticsDto where
    toJSON d = object
        [ "connectedComponents" .= diagConnectedComponents d
        , "triangleCount"       .= diagTriangleCount d
        , "potentialSolver"     .= diagPotentialSolver d
        , "curlSolver"          .= diagCurlSolver d
        , "orthogonalityError"  .= diagOrthogonalityError d
        ]

instance FromJSON DecompositionDiagnosticsDto where
    parseJSON = withObject "DecompositionDiagnosticsDto" $ \v -> DecompositionDiagnosticsDto
        <$> v .: "connectedComponents"
        <*> v .: "triangleCount"
        <*> v .: "potentialSolver"
        <*> v .: "curlSolver"
        <*> v .: "orthogonalityError"

data DecompositionResultDto = DecompositionResultDto
    { decompResNodes          :: ![NodeResultDto]
    , decompResEdges          :: ![EdgeResultDto]
    , decompResTriangles      :: ![TriangleResultDto]
    , decompResEnergy         :: !EnergyDto
    , decompResIsConservative :: !Bool
    , decompResDiagnostics    :: !DecompositionDiagnosticsDto
    , decompResLabels         :: !(Maybe (Map Int Text))
    } deriving (Show, Eq)

instance ToJSON DecompositionResultDto where
    toJSON r = object $
        [ "nodes"          .= decompResNodes r
        , "edges"          .= decompResEdges r
        , "triangles"      .= decompResTriangles r
        , "energy"         .= decompResEnergy r
        , "isConservative" .= decompResIsConservative r
        , "diagnostics"    .= decompResDiagnostics r
        ] ++ maybe [] (\lbls -> ["labels" .= lbls]) (decompResLabels r)

instance FromJSON DecompositionResultDto where
    parseJSON = withObject "DecompositionResultDto" $ \v -> DecompositionResultDto
        <$> v .: "nodes"
        <*> v .: "edges"
        <*> v .: "triangles"
        <*> v .: "energy"
        <*> v .: "isConservative"
        <*> v .: "diagnostics"
        <*> v .:? "labels"

-- ============================================================================
-- HodgeRank Request / Response DTOs
-- ============================================================================

data ComparisonInputDto = ComparisonInputDto
    { compInputFrom   :: !Int
    , compInputTo     :: !Int
    , compInputScore  :: !Double
    , compInputWeight :: !(Maybe Double)
    } deriving (Show, Eq)

instance FromJSON ComparisonInputDto where
    parseJSON = withObject "ComparisonInputDto" $ \v -> ComparisonInputDto
        <$> v .: "from"
        <*> v .: "to"
        <*> v .: "score"
        <*> v .:? "weight"

instance ToJSON ComparisonInputDto where
    toJSON c = object $
        [ "from"  .= compInputFrom c
        , "to"    .= compInputTo c
        , "score" .= compInputScore c
        ] ++ maybe [] (\w -> ["weight" .= w]) (compInputWeight c)

data HodgeRankRequestDto = HodgeRankRequestDto
    { rankReqItems         :: !(Maybe [Int])
    , rankReqComparisons   :: ![ComparisonInputDto]
    , rankReqTolerance     :: !(Maybe Double)
    , rankReqMaxIterations :: !(Maybe Int)
    } deriving (Show, Eq)

instance FromJSON HodgeRankRequestDto where
    parseJSON = withObject "HodgeRankRequestDto" $ \v -> HodgeRankRequestDto
        <$> v .:? "items"
        <*> v .: "comparisons"
        <*> v .:? "tolerance"
        <*> v .:? "maxIterations"

instance ToJSON HodgeRankRequestDto where
    toJSON req = object $
        [ "comparisons" .= rankReqComparisons req ]
        ++ maybe [] (\is -> ["items" .= is]) (rankReqItems req)
        ++ maybe [] (\t -> ["tolerance" .= t]) (rankReqTolerance req)
        ++ maybe [] (\m -> ["maxIterations" .= m]) (rankReqMaxIterations req)

data RankingEntryDto = RankingEntryDto
    { rankEntryRank      :: !Int
    , rankEntryItem      :: !Int
    , rankEntryScore     :: !Double
    , rankEntryComponent :: !Int
    } deriving (Show, Eq)

instance ToJSON RankingEntryDto where
    toJSON r = object
        [ "rank"      .= rankEntryRank r
        , "item"      .= rankEntryItem r
        , "score"     .= rankEntryScore r
        , "component" .= rankEntryComponent r
        ]

instance FromJSON RankingEntryDto where
    parseJSON = withObject "RankingEntryDto" $ \v -> RankingEntryDto
        <$> v .: "rank"
        <*> v .: "item"
        <*> v .: "score"
        <*> v .: "component"

data HodgeRankMetricsDto = HodgeRankMetricsDto
    { hrMetricsGlobalConsistency   :: !Double
    , hrMetricsLocalInconsistency  :: !Double
    , hrMetricsGlobalInconsistency :: !Double
    , hrMetricsTotalInconsistency  :: !Double
    , hrMetricsIsConnected         :: !Bool
    , hrMetricsConnectedComponents :: !Int
    } deriving (Show, Eq)

instance ToJSON HodgeRankMetricsDto where
    toJSON m = object
        [ "globalConsistency"   .= hrMetricsGlobalConsistency m
        , "localInconsistency"  .= hrMetricsLocalInconsistency m
        , "globalInconsistency" .= hrMetricsGlobalInconsistency m
        , "totalInconsistency"  .= hrMetricsTotalInconsistency m
        , "isConnected"         .= hrMetricsIsConnected m
        , "connectedComponents" .= hrMetricsConnectedComponents m
        ]

instance FromJSON HodgeRankMetricsDto where
    parseJSON = withObject "HodgeRankMetricsDto" $ \v -> HodgeRankMetricsDto
        <$> v .: "globalConsistency"
        <*> v .: "localInconsistency"
        <*> v .: "globalInconsistency"
        <*> v .: "totalInconsistency"
        <*> v .: "isConnected"
        <*> v .: "connectedComponents"

data HodgeRankResultDto = HodgeRankResultDto
    { hrResRanking                  :: ![RankingEntryDto]
    , hrResMetrics                  :: !HodgeRankMetricsDto
    , hrResTopInconsistentTriangles :: ![TriangleResultDto]
    , hrResDecomposition            :: !DecompositionResultDto
    , hrResLabels                   :: !(Maybe (Map Int Text))
    } deriving (Show, Eq)

instance ToJSON HodgeRankResultDto where
    toJSON r = object $
        [ "ranking"                  .= hrResRanking r
        , "metrics"                  .= hrResMetrics r
        , "topInconsistentTriangles" .= hrResTopInconsistentTriangles r
        , "decomposition"            .= hrResDecomposition r
        ] ++ maybe [] (\lbls -> ["labels" .= lbls]) (hrResLabels r)

instance FromJSON HodgeRankResultDto where
    parseJSON = withObject "HodgeRankResultDto" $ \v -> HodgeRankResultDto
        <$> v .: "ranking"
        <*> v .: "metrics"
        <*> v .: "topInconsistentTriangles"
        <*> v .: "decomposition"
        <*> v .:? "labels"
