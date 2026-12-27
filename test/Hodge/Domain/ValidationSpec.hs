module Hodge.Domain.ValidationSpec (tests) where

import Test.QuickCheck
import qualified Data.Map.Strict as Map
import Hodge.Domain.Types
import Hodge.Domain.Validation
import Support.Generators (genDisconnectedGraph, genWeightedGraph)

mkEdge :: Int -> Int -> Int -> Double -> Double -> InternalEdge
mkEdge eid u v f w = InternalEdge
    { edgeIdentifier  = EdgeIdentifier eid
    , sourceNode      = NodeIdentifier u
    , destinationNode = NodeIdentifier v
    , currentFlow     = f
    , edgeWeight      = w
    }

expectErrorCode :: String -> ErrorCode -> Either ValidationError a -> IO Bool
expectErrorCode label expected res = case res of
    Left err | validationErrorCode err == expected -> do
        putStrLn ("  [OK] " ++ label)
        return True
    Left err -> do
        putStrLn ("  [FAIL] " ++ label ++ " — expected " ++ show expected ++ ", got " ++ show (validationErrorCode err))
        return False
    Right _ -> do
        putStrLn ("  [FAIL] " ++ label ++ " — expected error " ++ show expected ++ ", got Right")
        return False

expectValid :: String -> Either ValidationError a -> IO Bool
expectValid label res = case res of
    Right _ -> do
        putStrLn ("  [OK] " ++ label)
        return True
    Left err -> do
        putStrLn ("  [FAIL] " ++ label ++ " — unexpected error: " ++ show err)
        return False

prop_generatedWeightedValid :: ComputationalGraph -> Property
prop_generatedWeightedValid g =
    counterexample "Generated weighted graph failed validation" $
        case validateComputationalGraph g of
            Right _ -> True
            Left _  -> False

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.Domain.Validation] Verifying Semantic Contracts..."

    let nanVal = 0.0 / 0.0
        infVal = 1.0 / 0.0

    c1 <- expectErrorCode "Rejects empty graph" EmptyGraph $
        validateGraphInput [] []

    c2 <- expectErrorCode "Rejects duplicate node IDs" DuplicateNodeId $
        validateGraphInput [NodeIdentifier 1, NodeIdentifier 2, NodeIdentifier 1] []

    c3 <- expectErrorCode "Rejects duplicate edge IDs" DuplicateEdgeId $
        validateGraphInput [NodeIdentifier 1, NodeIdentifier 2]
            [mkEdge 10 1 2 1.0 1.0, mkEdge 10 2 1 2.0 1.0]

    c4 <- expectErrorCode "Rejects unknown source endpoint" UnknownEndpoint $
        validateGraphInput [NodeIdentifier 1, NodeIdentifier 2]
            [mkEdge 1 99 2 1.0 1.0]

    c5 <- expectErrorCode "Rejects unknown target endpoint" UnknownEndpoint $
        validateGraphInput [NodeIdentifier 1, NodeIdentifier 2]
            [mkEdge 1 1 99 1.0 1.0]

    c6 <- expectErrorCode "Rejects NaN flow" NonFiniteFlow $
        validateGraphInput [NodeIdentifier 1, NodeIdentifier 2]
            [mkEdge 1 1 2 nanVal 1.0]

    c7 <- expectErrorCode "Rejects Infinite flow" NonFiniteFlow $
        validateGraphInput [NodeIdentifier 1, NodeIdentifier 2]
            [mkEdge 1 1 2 infVal 1.0]

    c8 <- expectErrorCode "Rejects zero weight" InvalidWeight $
        validateGraphInput [NodeIdentifier 1, NodeIdentifier 2]
            [mkEdge 1 1 2 5.0 0.0]

    c9 <- expectErrorCode "Rejects negative weight" InvalidWeight $
        validateGraphInput [NodeIdentifier 1, NodeIdentifier 2]
            [mkEdge 1 1 2 5.0 (-2.0)]

    c10 <- expectErrorCode "Rejects NaN weight" InvalidWeight $
        validateGraphInput [NodeIdentifier 1, NodeIdentifier 2]
            [mkEdge 1 1 2 5.0 nanVal]

    c11 <- expectErrorCode "Rejects non-positive solver tolerance" InvalidSolverConfig $
        validateSolverConfig (SolverConfig 0.0 Nothing)

    c12 <- expectErrorCode "Rejects NaN solver tolerance" InvalidSolverConfig $
        validateSolverConfig (SolverConfig nanVal Nothing)

    c13 <- expectErrorCode "Rejects non-positive maxIterations" InvalidSolverConfig $
        validateSolverConfig (SolverConfig 1e-10 (Just 0))

    c14 <- expectValid "Accepts valid default solver config" $
        validateSolverConfig defaultSolverConfig

    c15 <- expectValid "Accepts valid multigraph with isolated node and self-loop" $
        validateGraphInput [NodeIdentifier 1, NodeIdentifier 2, NodeIdentifier 3]
            [ mkEdge 1 1 2 3.0 1.5
            , mkEdge 2 1 2 (-1.0) 2.5
            , mkEdge 3 2 2 4.0 1.0
            ]

    c16 <- expectErrorCode "Rejects corrupted adjacency key mismatch" UnknownEndpoint $
        validateComputationalGraph $ ComputationalGraph $ Map.fromList
            [ (NodeIdentifier 1, [mkEdge 1 2 1 1.0 1.0])
            , (NodeIdentifier 2, [])
            ]

    putStrLn "  QuickCheck: Weighted connected graphs validate"
    q1 <- isSuccess <$> quickCheckResult (forAll genWeightedGraph prop_generatedWeightedValid)

    putStrLn "  QuickCheck: Disconnected weighted graphs validate"
    q2 <- isSuccess <$> quickCheckResult (forAll genDisconnectedGraph prop_generatedWeightedValid)

    return $ and [c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15, c16, q1, q2]
