{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE StrictData #-}

module Hodge.IO.Api
    ( handleDecompositionJson
    , runDecompositionJson
    , handleHodgeRankJson
    , runHodgeRankJson
    , handleDecompositionText
    , handleDecompositionCsv
    , handleHodgeRankCsv
    ) where

import Data.Aeson (eitherDecode, encode)
import qualified Data.ByteString.Lazy as BSL
import qualified Data.Text as T
import qualified Hodge.Domain.Types as Dom
import qualified Hodge.Domain.Validation as Val
import qualified Hodge.IO.CsvParser as CsvParser
import qualified Hodge.IO.JsonDto as Dto
import qualified Hodge.IO.Mappers as Mappers
import qualified Hodge.IO.TextParser as TextParser
import qualified Hodge.Math.Decomposition as Decomp
import qualified Hodge.Rank.HodgeRank as HodgeRank

-- | Processes a UTF-8 JSON 'Dto.DecompositionRequestDto' and returns
-- @(ok, utf8JsonResponse)@ wrapped in the unified @0.2.0.0@ response envelope.
handleDecompositionJson :: BSL.ByteString -> (Bool, BSL.ByteString)
handleDecompositionJson inputBytes =
    case eitherDecode inputBytes :: Either String Dto.DecompositionRequestDto of
        Left decodeErr ->
            failEnvelope Dom.JsonDecodeError (T.pack decodeErr)
        Right reqDto ->
            case Mappers.toValidatedDecompositionInput reqDto of
                Left valErr ->
                    failValidation valErr
                Right (cfg, graph) ->
                    let res = Decomp.decomposeWithConfig cfg graph
                        dto = Mappers.toDecompositionResultDto res
                    in (True, encode (Dto.ApiSuccess dto))

-- | Pure UTF-8 JSON-to-JSON handler for @run_decomposition@.
runDecompositionJson :: BSL.ByteString -> BSL.ByteString
runDecompositionJson = snd . handleDecompositionJson

-- | Processes a UTF-8 JSON 'Dto.HodgeRankRequestDto' and returns
-- @(ok, utf8JsonResponse)@ wrapped in the unified @0.2.0.0@ response envelope.
handleHodgeRankJson :: BSL.ByteString -> (Bool, BSL.ByteString)
handleHodgeRankJson inputBytes =
    case eitherDecode inputBytes :: Either String Dto.HodgeRankRequestDto of
        Left decodeErr ->
            failEnvelope Dom.JsonDecodeError (T.pack decodeErr)
        Right reqDto ->
            let (cfg, mItems, comps) = Mappers.toHodgeRankInput reqDto
            in case HodgeRank.computeHodgeRankWithConfig cfg mItems comps of
                Left valErr ->
                    failValidation valErr
                Right res ->
                    let dto = Mappers.toHodgeRankResultDto res
                    in (True, encode (Dto.ApiSuccess dto))

-- | Pure UTF-8 JSON-to-JSON handler for @run_hodgerank@.
runHodgeRankJson :: BSL.ByteString -> BSL.ByteString
runHodgeRankJson = snd . handleHodgeRankJson

-- | Processes text graph syntax (@u -> v : flow [\@ weight]@) with the given
-- solver configuration and returns @(ok, utf8JsonResponse)@.
handleDecompositionText :: Dom.SolverConfig -> String -> (Bool, BSL.ByteString)
handleDecompositionText cfg textInput =
    case TextParser.parseGraphText textInput of
        Left parseErr ->
            failEnvelope Dom.JsonDecodeError (T.pack (show parseErr))
        Right parsedEdges ->
            case (,) <$> Val.validateSolverConfig cfg <*> Mappers.fromTextEdgesToGraph parsedEdges of
                Left valErr ->
                    failValidation valErr
                Right (validCfg, graph) ->
                    let res = Decomp.decomposeWithConfig validCfg graph
                        dto = Mappers.toDecompositionResultDto res
                    in (True, encode (Dto.ApiSuccess dto))

-- | Processes labeled CSV/TSV edge flows (@from,to,flow[,weight]@) and returns
-- @(ok, utf8JsonResponse)@ with an attached @"labels"@ dictionary mapping
-- deterministic 1-based node IDs back to their original string labels.
handleDecompositionCsv :: Dom.SolverConfig -> Maybe Char -> T.Text -> (Bool, BSL.ByteString)
handleDecompositionCsv cfg mDelim csvText =
    case CsvParser.parseDelimitedTable mDelim csvText of
        Left parseErr ->
            failEnvelope Dom.JsonDecodeError parseErr
        Right ds ->
            case (,) <$> Val.validateSolverConfig cfg <*> CsvParser.toLabeledGraph ds of
                Left valErr ->
                    failValidation valErr
                Right (validCfg, graph) ->
                    let res = Decomp.decomposeWithConfig validCfg graph
                        lbls = CsvParser.idToLabelIntMap ds
                        dto = (Mappers.toDecompositionResultDto res)
                            { Dto.decompResLabels = Just lbls }
                    in (True, encode (Dto.ApiSuccess dto))

-- | Processes labeled CSV/TSV pairwise comparisons (@from,to,score[,weight]@)
-- for HodgeRank and returns @(ok, utf8JsonResponse)@ with an attached
-- @"labels"@ dictionary.
handleHodgeRankCsv :: Dom.SolverConfig -> Maybe Char -> T.Text -> (Bool, BSL.ByteString)
handleHodgeRankCsv cfg mDelim csvText =
    case CsvParser.parseDelimitedTable mDelim csvText of
        Left parseErr ->
            failEnvelope Dom.JsonDecodeError parseErr
        Right ds ->
            let (items, comps) = CsvParser.toLabeledComparisons ds
            in case HodgeRank.computeHodgeRankWithConfig cfg (Just items) comps of
                Left valErr ->
                    failValidation valErr
                Right res ->
                    let lbls = CsvParser.idToLabelIntMap ds
                        baseDto = Mappers.toHodgeRankResultDto res
                        decompDto = (Dto.hrResDecomposition baseDto)
                            { Dto.decompResLabels = Just lbls }
                        dto = baseDto
                            { Dto.hrResDecomposition = decompDto
                            , Dto.hrResLabels        = Just lbls
                            }
                    in (True, encode (Dto.ApiSuccess dto))

failValidation :: Dom.ValidationError -> (Bool, BSL.ByteString)
failValidation err =
    (False, encode (Dto.ApiFailure (Mappers.toApiErrorDto err) :: Dto.ApiResponseDto ()))

failEnvelope :: Dom.ErrorCode -> T.Text -> (Bool, BSL.ByteString)
failEnvelope code msg =
    let errDto = Dto.ApiErrorDto (Dom.errorCodeText code) msg
    in (False, encode (Dto.ApiFailure errDto :: Dto.ApiResponseDto ()))
