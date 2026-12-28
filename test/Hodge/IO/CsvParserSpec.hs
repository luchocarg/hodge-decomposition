{-# LANGUAGE OverloadedStrings #-}

module Hodge.IO.CsvParserSpec (tests) where

import Data.Aeson (eitherDecode)
import qualified Data.ByteString.Lazy.Char8 as BSLC
import Data.Either (isLeft)
import Data.List (isInfixOf)
import qualified Data.Map.Strict as Map
import qualified Data.Text.IO as TIO
import Hodge.Domain.Types
import Hodge.IO.Api
import Hodge.IO.CsvParser
import Hodge.IO.JsonDto

runUnit :: String -> Bool -> IO Bool
runUnit label ok = do
    putStrLn $ "  [" ++ (if ok then "OK" else "FAIL") ++ "] " ++ label
    return ok

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.IO.CsvParser] Verifying Labeled CSV/TSV Parsing & API..."

    -- 1. Header, comments, quoted labels, default weight, deterministic sorted IDs
    let sampleCsv =
            "# comment line\n\
            \from,to,score,weight\n\
            \Spain,\"Costa Rica\",7.0,\n\
            \Japan,Spain,1.0,2.5\n"
    r1 <- runUnit "Parses CSV header, comments, quoted label with space, default weight, sorted IDs" $
        case parseDelimitedTable Nothing sampleCsv of
            Right ds ->
                idToLabelIntMap ds == Map.fromList [(1, "Costa Rica"), (2, "Japan"), (3, "Spain")]
                && length (datasetRows ds) == 2
                && rowWeight (head (datasetRows ds)) == 1.0
                && rowWeight (datasetRows ds !! 1) == 2.5
            Left _ -> False

    -- 2. TSV auto-detection (3 columns, no header)
    let sampleTsv = "Japan\tGermany\t1.0\nGermany\tCosta Rica\t2.0\n"
    r2 <- runUnit "Auto-detects TSV delimiter without header" $
        case parseDelimitedTable Nothing sampleTsv of
            Right ds ->
                length (datasetRows ds) == 2
                && idToLabelIntMap ds == Map.fromList [(1, "Costa Rica"), (2, "Germany"), (3, "Japan")]
            Left _ -> False

    -- 3. Rejects malformed CSV rows and semantic validation errors
    r3 <- runUnit "Rejects non-numeric score, bad column count, unterminated quote, empty graph, self-comparison" $
        isLeft (parseDelimitedTable (Just ',') "Japan,Spain,notanumber\n")
        && isLeft (parseDelimitedTable (Just ',') "Japan,Spain\n")
        && isLeft (parseDelimitedTable (Just ',') "\"Japan,Spain,1.0\n")
        && let (okEmpty, bodyEmpty) = handleHodgeRankCsv defaultSolverConfig (Just ',') "# only comments\n"
           in not okEmpty && case eitherDecode bodyEmpty :: Either String (ApiResponseDto HodgeRankResultDto) of
                Right (ApiFailure err) -> apiErrorCode err == "EMPTY_GRAPH"
                _ -> False
        && let (okSelf, bodySelf) = handleHodgeRankCsv defaultSolverConfig (Just ',') "Japan,Japan,1.0\n"
           in not okSelf && case eitherDecode bodySelf :: Either String (ApiResponseDto HodgeRankResultDto) of
                Right (ApiFailure err) -> apiErrorCode err == "SELF_COMPARISON"
                _ -> False
        && let (okW, bodyW) = handleDecompositionCsv defaultSolverConfig (Just ',') "Japan,Spain,1.0,-2.0\n"
           in not okW && case eitherDecode bodyW :: Either String (ApiResponseDto DecompositionResultDto) of
                Right (ApiFailure err) -> apiErrorCode err == "INVALID_WEIGHT"
                _ -> False

    -- 4. Real dataset: examples/wc2022_group_e.csv matches wc2022_group_e.json
    wcCsv <- TIO.readFile "examples/wc2022_group_e.csv"
    let (okWc, bodyWc) = handleHodgeRankCsv defaultSolverConfig (Just ',') wcCsv
    r4 <- runUnit "examples/wc2022_group_e.csv matches JSON R^2=45.54%, Spain #1, top triangle (Costa Rica,Japan,Spain)" $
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

    -- 5. Real dataset contrast: examples/wc2022_group_e_wdl.csv puts Japan #1
    wcWdlCsv <- TIO.readFile "examples/wc2022_group_e_wdl.csv"
    let (okWdl, bodyWdl) = handleHodgeRankCsv defaultSolverConfig (Just ',') wcWdlCsv
    r5 <- runUnit "examples/wc2022_group_e_wdl.csv ranks Japan #1 while preserving Condorcet cycle (|flowCurl|=3)" $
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

    -- 6. Real dataset: examples/six_nations_2024.csv
    snCsv <- TIO.readFile "examples/six_nations_2024.csv"
    let (okSn, bodySn) = handleHodgeRankCsv defaultSolverConfig (Just ',') snCsv
    r6 <- runUnit "examples/six_nations_2024.csv ranks Ireland #1 with R^2=64.09% and 6 labels" $
        okSn && case eitherDecode bodySn :: Either String (ApiResponseDto HodgeRankResultDto) of
            Right (ApiSuccess dto) ->
                let m = hrResMetrics dto
                    lbls = maybe Map.empty id (hrResLabels dto)
                    topLabel = Map.lookup (rankEntryItem (head (hrResRanking dto))) lbls
                in Map.size lbls == 6
                   && topLabel == Just "Ireland"
                   && abs (hrMetricsGlobalConsistency m - 0.6409323632444085) < 1e-9
            _ -> False

    -- 7. Backward compatibility: numeric JSON requests omit "labels" key
    let (_, numBody) = handleDecompositionJson "{\"nodes\":[1,2],\"edges\":[{\"id\":1,\"from\":1,\"to\":2,\"flow\":4.0}]}"
    r7 <- runUnit "Numeric JSON endpoint omits optional \"labels\" key (100% 0.2.0.0 compatible)" $
        not ("\"labels\"" `isInfixOf` BSLC.unpack numBody)

    return (and [r1, r2, r3, r4, r5, r6, r7])
