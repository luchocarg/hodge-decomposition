{-# LANGUAGE OverloadedStrings #-}

module Hodge.IO.CsvParserSpec (tests) where

import Data.Aeson (FromJSON(..), eitherDecode, withObject, (.:), (.:?))
import qualified Data.ByteString.Lazy as BSL
import qualified Data.ByteString.Lazy.Char8 as BSLC
import Data.List (isInfixOf)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.IO as TIO
import Hodge.Domain.Types
import Hodge.IO.Api
import Hodge.IO.CsvParser
import Hodge.IO.JsonDto

-- ============================================================================
-- Shared Parity Fixture Loader (`test/fixtures/csv-parity.json`)
-- ============================================================================

newtype ParitySuite = ParitySuite { suiteCases :: [ParityCase] }

instance FromJSON ParitySuite where
    parseJSON = withObject "ParitySuite" $ \v ->
        ParitySuite <$> v .: "cases"

data ParityCase = ParityCase
    { pcName      :: !String
    , pcCategory  :: !String
    , pcDelimiter :: !(Maybe Text)
    , pcInput     :: !(Maybe Text)
    , pcInputFile :: !(Maybe FilePath)
    , pcExpect    :: !ParityExpectation
    }

instance FromJSON ParityCase where
    parseJSON = withObject "ParityCase" $ \v -> ParityCase
        <$> v .:  "name"
        <*> v .:  "category"
        <*> v .:? "delimiter"
        <*> v .:? "input"
        <*> v .:? "inputFile"
        <*> v .:  "expect"

data ParityRow = ParityRow
    { prFrom   :: !Text
    , prTo     :: !Text
    , prValue  :: !Double
    , prWeight :: !Double
    } deriving (Eq, Show)

instance FromJSON ParityRow where
    parseJSON = withObject "ParityRow" $ \v -> ParityRow
        <$> v .: "from"
        <*> v .: "to"
        <*> v .: "value"
        <*> v .: "weight"

data ParityExpectation
    = ExpectOk !(Map.Map Int Text) ![ParityRow]
    | ExpectErr !Text

instance FromJSON ParityExpectation where
    parseJSON = withObject "ParityExpectation" $ \v -> do
        ok <- v .: "ok"
        if ok
            then ExpectOk <$> v .: "idToLabel" <*> v .: "rows"
            else ExpectErr <$> v .: "errorMessage"

runParityCase :: ParityCase -> IO Bool
runParityCase pc = do
    rawText <- case (pcInput pc, pcInputFile pc) of
        (Just txt, _)  -> return txt
        (_, Just path) -> TIO.readFile path
        _              -> error ("Fixture missing input/inputFile: " ++ pcName pc)
    let mDelim = case pcDelimiter pc of
            Nothing -> Nothing
            Just d  -> case T.unpack d of
                [c] -> Just c
                _   -> error ("Invalid delimiter in fixture: " ++ pcName pc)
        actual = parseDelimitedTable mDelim rawText
        label  = "[" ++ pcCategory pc ++ "] " ++ pcName pc
    case (pcExpect pc, actual) of
        (ExpectOk expLabels expRows, Right ds) ->
            let actualLabels = idToLabelIntMap ds
                expLabelToId = Map.fromList
                    [ (lbl, NodeIdentifier i) | (i, lbl) <- Map.toList expLabels ]
                rowsMatch =
                    length (datasetRows ds) == length expRows
                    && and (zipWith rowMatches (datasetRows ds) expRows)
                ok = actualLabels == expLabels
                    && datasetLabelToId ds == expLabelToId
                    && rowsMatch
            in runUnit label ok
        (ExpectErr expMsg, Left actMsg) ->
            runUnit label (actMsg == expMsg)
        _ ->
            runUnit label False
  where
    rowMatches r e =
        rowFrom r == prFrom e
        && rowTo r == prTo e
        && abs (rowValue r - prValue e) <= 1e-12
        && abs (rowWeight r - prWeight e) <= 1e-12

runUnit :: String -> Bool -> IO Bool
runUnit label ok = do
    putStrLn $ "  [" ++ (if ok then "OK" else "FAIL") ++ "] " ++ label
    return ok

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.IO.CsvParser] Verifying Labeled CSV/TSV Parity Fixtures & API..."

    -- 1. Shared parity fixtures (`test/fixtures/csv-parity.json`)
    rawFixtures <- BSL.readFile "test/fixtures/csv-parity.json"
    parityOk <- case eitherDecode rawFixtures :: Either String ParitySuite of
        Left err -> do
            putStrLn $ "  [FAIL] Could not decode test/fixtures/csv-parity.json: " ++ err
            return False
        Right suite -> do
            results <- mapM runParityCase (suiteCases suite)
            return (and results)

    -- 2. Semantic validation error envelopes through CSV API
    rSem <- runUnit "CSV API returns EMPTY_GRAPH, SELF_COMPARISON, and INVALID_WEIGHT envelopes" $
        let (okEmpty, bodyEmpty) = handleHodgeRankCsv defaultSolverConfig (Just ',') "# only comments\n"
            (okSelf, bodySelf) = handleHodgeRankCsv defaultSolverConfig (Just ',') "Japan,Japan,1.0\n"
            (okW, bodyW) = handleDecompositionCsv defaultSolverConfig (Just ',') "Japan,Spain,1.0,-2.0\n"
            checkCode expected (ok, body) =
                not ok && case eitherDecode body :: Either String (ApiResponseDto ()) of
                    Right (ApiFailure err) -> apiErrorCode err == expected
                    _ -> False
        in checkCode "EMPTY_GRAPH" (okEmpty, bodyEmpty)
           && checkCode "SELF_COMPARISON" (okSelf, bodySelf)
           && checkCode "INVALID_WEIGHT" (okW, bodyW)

    -- 3. Real dataset: examples/wc2022_group_e.csv matches wc2022_group_e.json
    wcCsv <- TIO.readFile "examples/wc2022_group_e.csv"
    let (okWc, bodyWc) = handleHodgeRankCsv defaultSolverConfig (Just ',') wcCsv
    rWc <- runUnit "examples/wc2022_group_e.csv matches JSON R^2=45.54%, Spain #1, top triangle (Costa Rica,Japan,Spain)" $
        okWc && case eitherDecode bodyWc :: Either String (ApiResponseDto HodgeRankResultDto) of
            Right (ApiSuccess dto) ->
                let m = hrResMetrics dto
                    lbls = maybe Map.empty id (hrResLabels dto)
                    topLabel = Map.lookup (rankEntryItem (head (hrResRanking dto))) lbls
                    topTriLabels = case hrResTopInconsistentTriangles dto of
                        (t:_) -> map (\i -> Map.findWithDefault "" i lbls) (triResultNodes t)
                        [] -> []
                    topTriCurl = case hrResTopInconsistentTriangles dto of
                        (t:_) -> abs (triResultFlowCurl t)
                        [] -> 0.0
                in topLabel == Just "Spain"
                   && abs (hrMetricsGlobalConsistency m - (25.5 / 56.0)) < 1e-9
                   && abs (hrMetricsLocalInconsistency m - (30.5 / 56.0)) < 1e-9
                   && topTriLabels == ["Costa Rica", "Japan", "Spain"]
                   && abs (topTriCurl - 9.0) < 1e-9
            _ -> False

    -- 4. Real dataset contrast: examples/wc2022_group_e_wdl.csv puts Japan #1
    wcWdlCsv <- TIO.readFile "examples/wc2022_group_e_wdl.csv"
    let (okWdl, bodyWdl) = handleHodgeRankCsv defaultSolverConfig (Just ',') wcWdlCsv
    rWdl <- runUnit "examples/wc2022_group_e_wdl.csv ranks Japan #1 while preserving Condorcet cycle (|flowCurl|=3)" $
        okWdl && case eitherDecode bodyWdl :: Either String (ApiResponseDto HodgeRankResultDto) of
            Right (ApiSuccess dto) ->
                let lbls = maybe Map.empty id (hrResLabels dto)
                    topLabel = Map.lookup (rankEntryItem (head (hrResRanking dto))) lbls
                    topTriCurl = case hrResTopInconsistentTriangles dto of
                        (t:_) -> abs (triResultFlowCurl t)
                        [] -> 0.0
                in topLabel == Just "Japan"
                   && hrMetricsLocalInconsistency (hrResMetrics dto) > 0.0
                   && abs (topTriCurl - 3.0) < 1e-9
            _ -> False

    -- 5. Backward compatibility: numeric JSON requests omit "labels" key
    let (_, numBody) = handleDecompositionJson "{\"nodes\":[1,2],\"edges\":[{\"id\":1,\"from\":1,\"to\":2,\"flow\":4.0}]}"
    rCompat <- runUnit "Numeric JSON endpoint omits optional \"labels\" key (100% 0.2.0.0 compatible)" $
        not ("\"labels\"" `isInfixOf` BSLC.unpack numBody)

    return (and [parityOk, rSem, rWc, rWdl, rCompat])
