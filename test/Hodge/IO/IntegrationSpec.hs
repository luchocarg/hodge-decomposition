{-# LANGUAGE OverloadedStrings #-}

module Hodge.IO.IntegrationSpec (tests) where

import Data.Aeson (eitherDecode, encode)
import qualified Data.ByteString.Lazy.Char8 as BSLC
import qualified Data.Map.Strict as Map
import qualified Data.Text as T
import Test.QuickCheck
import Hodge.Domain.Types
import Hodge.IO.Api
import Hodge.IO.JsonDto
import Hodge.Math.Decomposition (decompose)
import Support.Generators (genWeightedGraph)

toDecompositionReq :: ComputationalGraph -> DecompositionRequestDto
toDecompositionReq (ComputationalGraph adj) =
    let allNodes = Map.keys adj
        allEdges = concat (Map.elems adj)
        nodeIds = map (\(NodeIdentifier i) -> i) allNodes
        edgeDtos = map (\e -> EdgeInputDto
            { edgeInputId     = let (EdgeIdentifier i) = edgeIdentifier e in i
            , edgeInputFrom   = let (NodeIdentifier i) = sourceNode e in i
            , edgeInputTo     = let (NodeIdentifier i) = destinationNode e in i
            , edgeInputFlow   = currentFlow e
            , edgeInputWeight = Just (edgeWeight e)
            }) allEdges
    in DecompositionRequestDto nodeIds edgeDtos Nothing Nothing

prop_decompositionApiPipeline :: ComputationalGraph -> Property
prop_decompositionApiPipeline graph =
    let inputJson = encode (toDecompositionReq graph)
        (ok, outputJson) = handleDecompositionJson inputJson
        direct = decompose graph
    in case eitherDecode outputJson :: Either String (ApiResponseDto DecompositionResultDto) of
        Left err -> counterexample ("Failed to decode API response JSON: " ++ err) False
        Right (ApiFailure e) -> counterexample ("Unexpected API failure: " ++ show e) False
        Right (ApiSuccess resDto) ->
            counterexample "API response diverged from direct domain decomposition" $
                ok
                && decompResIsConservative resDto == isSystemConservative direct
                && length (decompResNodes resDto) == length (nodeResults direct)
                && length (decompResEdges resDto) == length (edgeResults direct)
                && diagTriangleCount (decompResDiagnostics resDto) == triangleCount direct
                && diagConnectedComponents (decompResDiagnostics resDto) == connectedComponents direct

runUnit :: String -> Bool -> IO Bool
runUnit label ok = do
    putStrLn $ "  [" ++ (if ok then "OK" else "FAIL") ++ "] " ++ label
    return ok

expectApiError :: T.Text -> (Bool, BSLC.ByteString) -> Bool
expectApiError expectedCode (ok, body) =
    not ok && case eitherDecode body :: Either String (ApiResponseDto DecompositionResultDto) of
        Right (ApiFailure err) -> apiErrorCode err == expectedCode
        _ -> False

test_apiErrorEnvelopes :: IO Bool
test_apiErrorEnvelopes = do
    -- Malformed JSON with quotes & backslashes must still produce valid JSON envelope
    u1 <- runUnit "Malformed JSON with quotes/backslashes yields valid JSON_DECODE_ERROR envelope" $
        expectApiError "JSON_DECODE_ERROR" (handleDecompositionJson "{\"nodes\": \"bad\\\"\\\\")

    u2 <- runUnit "Empty graph returns EMPTY_GRAPH" $
        expectApiError "EMPTY_GRAPH" (handleDecompositionJson "{\"nodes\": [], \"edges\": []}")

    u3 <- runUnit "Duplicate node ID returns DUPLICATE_NODE_ID" $
        expectApiError "DUPLICATE_NODE_ID" (handleDecompositionJson "{\"nodes\": [1, 1], \"edges\": []}")

    u4 <- runUnit "Duplicate edge ID returns DUPLICATE_EDGE_ID" $
        expectApiError "DUPLICATE_EDGE_ID"
            (handleDecompositionJson "{\"nodes\":[1,2],\"edges\":[{\"id\":1,\"from\":1,\"to\":2,\"flow\":1},{\"id\":1,\"from\":2,\"to\":1,\"flow\":1}]}")

    u5 <- runUnit "Unknown endpoint returns UNKNOWN_ENDPOINT" $
        expectApiError "UNKNOWN_ENDPOINT"
            (handleDecompositionJson "{\"nodes\":[1,2],\"edges\":[{\"id\":1,\"from\":1,\"to\":3,\"flow\":1}]}")

    u6 <- runUnit "Non-positive weight returns INVALID_WEIGHT" $
        expectApiError "INVALID_WEIGHT"
            (handleDecompositionJson "{\"nodes\":[1,2],\"edges\":[{\"id\":1,\"from\":1,\"to\":2,\"flow\":1,\"weight\":-2}]}")

    u7 <- runUnit "Invalid solver tolerance returns INVALID_SOLVER_CONFIG" $
        expectApiError "INVALID_SOLVER_CONFIG"
            (handleDecompositionJson "{\"nodes\":[1,2],\"edges\":[],\"tolerance\":0}")

    u8 <- runUnit "HodgeRank self-comparison returns SELF_COMPARISON" $
        let (ok, body) = handleHodgeRankJson "{\"comparisons\":[{\"from\":1,\"to\":1,\"score\":2.0}]}"
        in not ok && case eitherDecode body :: Either String (ApiResponseDto HodgeRankResultDto) of
            Right (ApiFailure err) -> apiErrorCode err == "SELF_COMPARISON"
            _ -> False

    return (and [u1, u2, u3, u4, u5, u6, u7, u8])

test_apiExamplesRoundtrip :: IO Bool
test_apiExamplesRoundtrip = do
    -- Condorcet 3-cycle JSON
    let triReq = "{\"nodes\":[1,2,3],\"edges\":[{\"id\":1,\"from\":1,\"to\":2,\"flow\":4.0},{\"id\":2,\"from\":2,\"to\":3,\"flow\":4.0},{\"id\":3,\"from\":3,\"to\":1,\"flow\":4.0}]}"
        (okTri, bodyTri) = handleDecompositionJson triReq
    u1 <- runUnit "run_decomposition JSON on 3-cycle returns curlRatio=1.0, total=48.0" $
        okTri && case eitherDecode bodyTri :: Either String (ApiResponseDto DecompositionResultDto) of
            Right (ApiSuccess dto) ->
                not (decompResIsConservative dto)
                && abs (energyDtoTotal (decompResEnergy dto) - 48.0) < 1e-9
                && abs (energyDtoCurlRatio (decompResEnergy dto) - 1.0) < 1e-9
                && diagTriangleCount (decompResDiagnostics dto) == 1
            _ -> False

    -- HodgeRank tournament JSON (including optional weight default)
    let hrReq = "{\"items\":[1,2,3,4],\"comparisons\":[{\"from\":1,\"to\":2,\"score\":3.0,\"weight\":2.0},{\"from\":2,\"to\":3,\"score\":2.0,\"weight\":1.0},{\"from\":3,\"to\":1,\"score\":1.0,\"weight\":1.0},{\"from\":1,\"to\":4,\"score\":5.0,\"weight\":2.0},{\"from\":2,\"to\":4,\"score\":2.0,\"weight\":1.0}]}"
        (okHr, bodyHr) = handleHodgeRankJson hrReq
    u2 <- runUnit "run_hodgerank JSON on tournament returns ranking [1..4] and top triangle [1,2,3]" $
        okHr && case eitherDecode bodyHr :: Either String (ApiResponseDto HodgeRankResultDto) of
            Right (ApiSuccess dto) ->
                rankEntryItem (head (hrResRanking dto)) == 1
                && rankEntryItem (last (hrResRanking dto)) == 4
                && hrMetricsIsConnected (hrResMetrics dto)
                && abs (hrMetricsGlobalInconsistency (hrResMetrics dto)) < 1e-8
                && case hrResTopInconsistentTriangles dto of
                    [t] -> triResultNodes t == [1, 2, 3] && abs (triResultFlowCurl t - 6.0) < 1e-9
                    _ -> False
            _ -> False

    -- Text decomposition API with negative flow and @ weight
    let (okTxt, bodyTxt) = handleDecompositionText defaultSolverConfig "1 -> 2 : 10.5 @ 2.0\n2 -> 3 : 4.5\n3 -> 1 : -15.0"
    u3 <- runUnit "handleDecompositionText parses negative flow and optional @ weight" $
        okTxt && case eitherDecode bodyTxt :: Either String (ApiResponseDto DecompositionResultDto) of
            Right (ApiSuccess dto) ->
                decompResIsConservative dto
                && diagTriangleCount (decompResDiagnostics dto) == 1
            _ -> False

    return (and [u1, u2, u3])

tests :: IO Bool
tests = do
    putStrLn "\n[System.Integration] Verifying 0.2.0.0 JSON API & Pipeline..."
    u1 <- test_apiErrorEnvelopes
    u2 <- test_apiExamplesRoundtrip
    putStrLn "  QuickCheck: Full Decomposition JSON API Pipeline (Weighted)"
    r1 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_decompositionApiPipeline)
    return (and [u1, u2, r1])
