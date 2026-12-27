{-# LANGUAGE OverloadedStrings #-}

module Hodge.IO.FfiSpec (tests) where

import Control.Exception (bracket)
import Data.Aeson (FromJSON, eitherDecode)
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy as BSL
import Foreign.C.String (CString)
import Foreign.Ptr (nullPtr)
import Hodge.IO.Ffi (freeHaskellString, runDecompositionCString, runHodgeRankCString)
import Hodge.IO.JsonDto

callCStringEndpoint :: FromJSON a
                    => (CString -> IO CString)
                    -> BS.ByteString
                    -> IO (Either String (ApiResponseDto a))
callCStringEndpoint endpoint inputBytes =
    BS.useAsCString inputBytes $ \inPtr ->
        bracket (endpoint inPtr) freeHaskellString $ \outPtr -> do
            if outPtr == nullPtr
                then return (Left "FFI endpoint returned nullPtr")
                else do
                    outBytes <- BS.packCString outPtr
                    return (eitherDecode (BSL.fromStrict outBytes))

runUnit :: String -> Bool -> IO Bool
runUnit label ok = do
    putStrLn $ "  [" ++ (if ok then "OK" else "FAIL") ++ "] " ++ label
    return ok

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.IO.Ffi] Verifying C-ABI / WASM Marshalling Smoke Tests..."

    -- 1. Condorcet triangle via CString FFI
    triBytes <- BS.readFile "examples/condorcet_triangle.json"
    triRes <- callCStringEndpoint runDecompositionCString triBytes :: IO (Either String (ApiResponseDto DecompositionResultDto))
    r1 <- runUnit "FFI run_decomposition on examples/condorcet_triangle.json" $
        case triRes of
            Right (ApiSuccess dto) ->
                diagTriangleCount (decompResDiagnostics dto) == 1
                && abs (energyDtoCurlRatio (decompResEnergy dto) - 1.0) < 1e-9
            _ -> False

    -- 2. Harmonic 4-cycle via CString FFI
    c4Bytes <- BS.readFile "examples/harmonic_4cycle.json"
    c4Res <- callCStringEndpoint runDecompositionCString c4Bytes :: IO (Either String (ApiResponseDto DecompositionResultDto))
    r2 <- runUnit "FFI run_decomposition on examples/harmonic_4cycle.json" $
        case c4Res of
            Right (ApiSuccess dto) ->
                diagTriangleCount (decompResDiagnostics dto) == 0
                && abs (energyDtoHarmonicRatio (decompResEnergy dto) - 1.0) < 1e-9
            _ -> False

    -- 3. Real-world HodgeRank: FIFA World Cup 2022 Group E
    wcBytes <- BS.readFile "examples/wc2022_group_e.json"
    wcRes <- callCStringEndpoint runHodgeRankCString wcBytes :: IO (Either String (ApiResponseDto HodgeRankResultDto))
    r3 <- runUnit "FFI run_hodgerank on examples/wc2022_group_e.json (45.5% R^2, 54.5% curl)" $
        case wcRes of
            Right (ApiSuccess dto) ->
                let m = hrResMetrics dto
                in length (hrResRanking dto) == 4
                   && abs (hrMetricsGlobalConsistency m - (25.5 / 56.0)) < 1e-9
                   && abs (hrMetricsLocalInconsistency m - (30.5 / 56.0)) < 1e-9
                   && abs (hrMetricsGlobalInconsistency m) < 1e-9
                   && case hrResTopInconsistentTriangles dto of
                        (t:_) -> triResultNodes t == [1, 2, 4] && abs (triResultFlowCurl t - 9.0) < 1e-9
                        [] -> False
            _ -> False

    -- 4. Real-world HodgeRank: 2024 Six Nations Championship
    snBytes <- BS.readFile "examples/six_nations_2024.json"
    snRes <- callCStringEndpoint runHodgeRankCString snBytes :: IO (Either String (ApiResponseDto HodgeRankResultDto))
    r4 <- runUnit "FFI run_hodgerank on examples/six_nations_2024.json (Ireland #1, 64.1% R^2)" $
        case snRes of
            Right (ApiSuccess dto) ->
                let m = hrResMetrics dto
                in length (hrResRanking dto) == 6
                   && rankEntryItem (head (hrResRanking dto)) == 1
                   && abs (hrMetricsGlobalConsistency m - 0.6409323632444085) < 1e-9
                   && abs (hrMetricsLocalInconsistency m - 0.3590676367555916) < 1e-9
                   && abs (hrMetricsGlobalInconsistency m) < 1e-9
            _ -> False

    -- 5. Null pointer safety + UTF-8 error envelope escaping
    nullRes <- bracket (runDecompositionCString nullPtr) freeHaskellString $ \outPtr -> do
        outBytes <- BS.packCString outPtr
        return (eitherDecode (BSL.fromStrict outBytes) :: Either String (ApiResponseDto DecompositionResultDto))
    freeHaskellString nullPtr
    r5 <- runUnit "FFI handles nullPtr safely and returns JSON_DECODE_ERROR" $
        case nullRes of
            Right (ApiFailure err) -> apiErrorCode err == "JSON_DECODE_ERROR"
            _ -> False

    return (and [r1, r2, r3, r4, r5])
