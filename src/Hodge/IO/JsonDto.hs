{-# LANGUAGE DeriveGeneric #-}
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
import Data.Char (toLower)
import Data.List (stripPrefix)
import Data.Map.Strict (Map)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import GHC.Generics (Generic)

-- | Shared Generic Aeson options: strips the record field prefix, lowercases
-- the leading character, and omits 'Nothing' fields (preserving 0.2.0.0 JSON
-- wire compatibility without hand-written boilerplate).
dtoOptions :: String -> Options
dtoOptions prefix = defaultOptions
    { fieldLabelModifier = lowerFirst . stripPrefixOrSelf prefix
    , omitNothingFields  = True
    }
  where
    stripPrefixOrSelf p s = fromMaybe s (stripPrefix p s)
    lowerFirst []         = []
    lowerFirst (c : cs)   = toLower c : cs

-- ============================================================================
-- Unified Response Envelope
-- ============================================================================

data ApiErrorDto = ApiErrorDto
    { apiErrorCode    :: !Text
    , apiErrorMessage :: !Text
    } deriving (Show, Eq, Generic)

instance ToJSON ApiErrorDto where
    toJSON     = genericToJSON     (dtoOptions "apiError")
    toEncoding = genericToEncoding (dtoOptions "apiError")

instance FromJSON ApiErrorDto where
    parseJSON  = genericParseJSON  (dtoOptions "apiError")

data ApiResponseDto a
    = ApiSuccess !a
    | ApiFailure !ApiErrorDto
    deriving (Show, Eq)

instance ToJSON a => ToJSON (ApiResponseDto a) where
    toJSON (ApiSuccess res) = object [ "ok" .= True,  "result" .= res ]
    toJSON (ApiFailure err) = object [ "ok" .= False, "error"  .= err ]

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
    } deriving (Show, Eq, Generic)

instance ToJSON EdgeInputDto where
    toJSON     = genericToJSON     (dtoOptions "edgeInput")
    toEncoding = genericToEncoding (dtoOptions "edgeInput")

instance FromJSON EdgeInputDto where
    parseJSON  = genericParseJSON  (dtoOptions "edgeInput")

data DecompositionRequestDto = DecompositionRequestDto
    { decompReqNodes         :: ![Int]
    , decompReqEdges         :: ![EdgeInputDto]
    , decompReqTolerance     :: !(Maybe Double)
    , decompReqMaxIterations :: !(Maybe Int)
    } deriving (Show, Eq, Generic)

instance ToJSON DecompositionRequestDto where
    toJSON     = genericToJSON     (dtoOptions "decompReq")
    toEncoding = genericToEncoding (dtoOptions "decompReq")

instance FromJSON DecompositionRequestDto where
    parseJSON  = genericParseJSON  (dtoOptions "decompReq")

data NodeResultDto = NodeResultDto
    { nodeResultId         :: !Int
    , nodeResultDivergence :: !Double
    , nodeResultPotential  :: !Double
    , nodeResultComponent  :: !Int
    } deriving (Show, Eq, Generic)

instance ToJSON NodeResultDto where
    toJSON     = genericToJSON     (dtoOptions "nodeResult")
    toEncoding = genericToEncoding (dtoOptions "nodeResult")

instance FromJSON NodeResultDto where
    parseJSON  = genericParseJSON  (dtoOptions "nodeResult")

data EdgeResultDto = EdgeResultDto
    { edgeResultId       :: !Int
    , edgeResultFrom     :: !Int
    , edgeResultTo       :: !Int
    , edgeResultFlow     :: !Double
    , edgeResultWeight   :: !Double
    , edgeResultGradient :: !Double
    , edgeResultCurl     :: !Double
    , edgeResultHarmonic :: !Double
    } deriving (Show, Eq, Generic)

instance ToJSON EdgeResultDto where
    toJSON     = genericToJSON     (dtoOptions "edgeResult")
    toEncoding = genericToEncoding (dtoOptions "edgeResult")

instance FromJSON EdgeResultDto where
    parseJSON  = genericParseJSON  (dtoOptions "edgeResult")

data TriangleResultDto = TriangleResultDto
    { triResultNodes         :: ![Int]
    , triResultCurlPotential :: !Double
    , triResultFlowCurl      :: !Double
    } deriving (Show, Eq, Generic)

instance ToJSON TriangleResultDto where
    toJSON     = genericToJSON     (dtoOptions "triResult")
    toEncoding = genericToEncoding (dtoOptions "triResult")

instance FromJSON TriangleResultDto where
    parseJSON  = genericParseJSON  (dtoOptions "triResult")

data EnergyDto = EnergyDto
    { energyDtoTotal         :: !Double
    , energyDtoGradient      :: !Double
    , energyDtoCurl          :: !Double
    , energyDtoHarmonic      :: !Double
    , energyDtoGradientRatio :: !Double
    , energyDtoCurlRatio     :: !Double
    , energyDtoHarmonicRatio :: !Double
    } deriving (Show, Eq, Generic)

instance ToJSON EnergyDto where
    toJSON     = genericToJSON     (dtoOptions "energyDto")
    toEncoding = genericToEncoding (dtoOptions "energyDto")

instance FromJSON EnergyDto where
    parseJSON  = genericParseJSON  (dtoOptions "energyDto")

data SolverDiagnosticsDto = SolverDiagnosticsDto
    { solverDtoIterations  :: !Int
    , solverDtoConverged   :: !Bool
    , solverDtoResidualInf :: !Double
    , solverDtoResidualL2  :: !Double
    } deriving (Show, Eq, Generic)

instance ToJSON SolverDiagnosticsDto where
    toJSON     = genericToJSON     (dtoOptions "solverDto")
    toEncoding = genericToEncoding (dtoOptions "solverDto")

instance FromJSON SolverDiagnosticsDto where
    parseJSON  = genericParseJSON  (dtoOptions "solverDto")

data DecompositionDiagnosticsDto = DecompositionDiagnosticsDto
    { diagConnectedComponents :: !Int
    , diagTriangleCount       :: !Int
    , diagPotentialSolver     :: !SolverDiagnosticsDto
    , diagCurlSolver          :: !SolverDiagnosticsDto
    , diagOrthogonalityError  :: !Double
    } deriving (Show, Eq, Generic)

instance ToJSON DecompositionDiagnosticsDto where
    toJSON     = genericToJSON     (dtoOptions "diag")
    toEncoding = genericToEncoding (dtoOptions "diag")

instance FromJSON DecompositionDiagnosticsDto where
    parseJSON  = genericParseJSON  (dtoOptions "diag")

data DecompositionResultDto = DecompositionResultDto
    { decompResNodes          :: ![NodeResultDto]
    , decompResEdges          :: ![EdgeResultDto]
    , decompResTriangles      :: ![TriangleResultDto]
    , decompResEnergy         :: !EnergyDto
    , decompResIsConservative :: !Bool
    , decompResDiagnostics    :: !DecompositionDiagnosticsDto
    , decompResLabels         :: !(Maybe (Map Int Text))
    } deriving (Show, Eq, Generic)

instance ToJSON DecompositionResultDto where
    toJSON     = genericToJSON     (dtoOptions "decompRes")
    toEncoding = genericToEncoding (dtoOptions "decompRes")

instance FromJSON DecompositionResultDto where
    parseJSON  = genericParseJSON  (dtoOptions "decompRes")

-- ============================================================================
-- HodgeRank Request / Response DTOs
-- ============================================================================

data ComparisonInputDto = ComparisonInputDto
    { compInputFrom   :: !Int
    , compInputTo     :: !Int
    , compInputScore  :: !Double
    , compInputWeight :: !(Maybe Double)
    } deriving (Show, Eq, Generic)

instance ToJSON ComparisonInputDto where
    toJSON     = genericToJSON     (dtoOptions "compInput")
    toEncoding = genericToEncoding (dtoOptions "compInput")

instance FromJSON ComparisonInputDto where
    parseJSON  = genericParseJSON  (dtoOptions "compInput")

data HodgeRankRequestDto = HodgeRankRequestDto
    { rankReqItems         :: !(Maybe [Int])
    , rankReqComparisons   :: ![ComparisonInputDto]
    , rankReqTolerance     :: !(Maybe Double)
    , rankReqMaxIterations :: !(Maybe Int)
    } deriving (Show, Eq, Generic)

instance ToJSON HodgeRankRequestDto where
    toJSON     = genericToJSON     (dtoOptions "rankReq")
    toEncoding = genericToEncoding (dtoOptions "rankReq")

instance FromJSON HodgeRankRequestDto where
    parseJSON  = genericParseJSON  (dtoOptions "rankReq")

data RankingEntryDto = RankingEntryDto
    { rankEntryRank      :: !Int
    , rankEntryItem      :: !Int
    , rankEntryScore     :: !Double
    , rankEntryComponent :: !Int
    } deriving (Show, Eq, Generic)

instance ToJSON RankingEntryDto where
    toJSON     = genericToJSON     (dtoOptions "rankEntry")
    toEncoding = genericToEncoding (dtoOptions "rankEntry")

instance FromJSON RankingEntryDto where
    parseJSON  = genericParseJSON  (dtoOptions "rankEntry")

data HodgeRankMetricsDto = HodgeRankMetricsDto
    { hrMetricsGlobalConsistency   :: !Double
    , hrMetricsLocalInconsistency  :: !Double
    , hrMetricsGlobalInconsistency :: !Double
    , hrMetricsTotalInconsistency  :: !Double
    , hrMetricsIsConnected         :: !Bool
    , hrMetricsConnectedComponents :: !Int
    } deriving (Show, Eq, Generic)

instance ToJSON HodgeRankMetricsDto where
    toJSON     = genericToJSON     (dtoOptions "hrMetrics")
    toEncoding = genericToEncoding (dtoOptions "hrMetrics")

instance FromJSON HodgeRankMetricsDto where
    parseJSON  = genericParseJSON  (dtoOptions "hrMetrics")

data HodgeRankResultDto = HodgeRankResultDto
    { hrResRanking                  :: ![RankingEntryDto]
    , hrResMetrics                  :: !HodgeRankMetricsDto
    , hrResTopInconsistentTriangles :: ![TriangleResultDto]
    , hrResDecomposition            :: !DecompositionResultDto
    , hrResLabels                   :: !(Maybe (Map Int Text))
    } deriving (Show, Eq, Generic)

instance ToJSON HodgeRankResultDto where
    toJSON     = genericToJSON     (dtoOptions "hrRes")
    toEncoding = genericToEncoding (dtoOptions "hrRes")

instance FromJSON HodgeRankResultDto where
    parseJSON  = genericParseJSON  (dtoOptions "hrRes")
