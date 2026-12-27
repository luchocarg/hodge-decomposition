module Hodge.Rank.HodgeRankSpec (tests) where

import qualified Data.Map.Strict as Map
import Test.QuickCheck
import Hodge.Domain.Types
import Hodge.Rank.HodgeRank (aggregateComparisons, computeHodgeRank, computeHodgeRankWithConfig)

runUnit :: String -> Bool -> IO Bool
runUnit label ok = do
    putStrLn $ "  [" ++ (if ok then "OK" else "FAIL") ++ "] " ++ label
    return ok

mkComp :: Int -> Int -> Double -> Double -> PairwiseComparison
mkComp u v s w = PairwiseComparison (NodeIdentifier u) (NodeIdentifier v) s w

genComparisons :: Gen ([NodeIdentifier], [PairwiseComparison])
genComparisons = do
    n <- choose (3, 12)
    let items = map NodeIdentifier [1 .. n]
    k <- choose (n, n * 2)
    comps <- vectorOf k $ do
        u <- choose (1, n)
        v <- choose (1, n) `suchThat` (/= u)
        s <- choose (-10.0, 10.0)
        w <- choose (0.2, 5.0)
        return (mkComp u v s w)
    return (items, comps)

prop_hodgeRankConsistencyLaws :: Property
prop_hodgeRankConsistencyLaws = forAll genComparisons $ \(items, comps) ->
    case computeHodgeRank (Just items) comps of
        Left err -> counterexample ("Unexpected validation error: " ++ show err) False
        Right res ->
            let m = hodgeMetrics res
                eb = energyBreakdown (hodgeDecomposition res)
                ratioSum = globalConsistency m + localInconsistency m + globalInconsistency m
                ratiosOk = if totalEnergy eb > 0.0
                           then abs (ratioSum - 1.0) < 1e-8
                           else ratioSum == 0.0
                totalIncOk = abs (totalInconsistency m - (localInconsistency m + globalInconsistency m)) < 1e-12
                ranks = hodgeRanking res
                ranksOrdered = and
                    [ itemRank a == idx
                      && (itemScore a > itemScore b + 1e-12
                          || (abs (itemScore a - itemScore b) <= 1e-12 && itemId a < itemId b)
                          || itemScore a >= itemScore b)
                    | (idx, (a, b)) <- zip [1..] (zip ranks (drop 1 ranks))
                    ]
                -- Zero-mean score per connected component
                byComp = Map.fromListWith (++) [ (itemComponent r, [itemScore r]) | r <- ranks ]
                zeroMeanOk = all (\ss -> abs (sum ss) < 1e-8) (Map.elems byComp)
            in counterexample ("HodgeRank law violated: metrics=" ++ show m) $
                ratiosOk && totalIncOk && ranksOrdered && zeroMeanOk && length ranks == length items

test_deterministicHodgeRank :: IO Bool
test_deterministicHodgeRank = do
    -- 1. Transitive ranking A > B > C > D with exact score differences
    let transitiveComps =
            [ mkComp 1 2 2.0 1.0
            , mkComp 2 3 3.0 2.0
            , mkComp 3 4 1.0 1.5
            , mkComp 1 3 5.0 1.0
            , mkComp 1 4 6.0 1.0
            ]
    u1 <- runUnit "Transitive ranking recovers exact order [1,2,3,4] and R^2 = 1.0" $
        case computeHodgeRank (Just [1, 2, 3, 4]) transitiveComps of
            Right res ->
                let m = hodgeMetrics res
                    order = map itemId (hodgeRanking res)
                in order == [1, 2, 3, 4]
                   && abs (globalConsistency m - 1.0) < 1e-9
                   && abs (localInconsistency m) < 1e-9
                   && abs (globalInconsistency m) < 1e-9
                   && null (topInconsistentTriangles res)
            Left _ -> False

    -- 2. Condorcet 3-cycle
    let condorcetComps =
            [ mkComp 1 2 4.0 1.0
            , mkComp 2 3 4.0 1.0
            , mkComp 3 1 4.0 1.0
            ]
    u2 <- runUnit "Condorcet 3-cycle: R^2 = 0, localInconsistency = 1, top triangle (1,2,3)" $
        case computeHodgeRank Nothing condorcetComps of
            Right res ->
                let m = hodgeMetrics res
                in abs (globalConsistency m) < 1e-9
                   && abs (localInconsistency m - 1.0) < 1e-9
                   && abs (globalInconsistency m) < 1e-9
                   && case topInconsistentTriangles res of
                        [t] -> triangleNodes t == (1, 2, 3) && abs (triangleFlowCurl t - 12.0) < 1e-9
                        _ -> False
            Left _ -> False

    -- 3. Worked tournament example (examples/hodgerank_tournament.json)
    let tournamentComps =
            [ mkComp 1 2 3.0 2.0
            , mkComp 2 3 2.0 1.0
            , mkComp 3 1 1.0 1.0
            , mkComp 1 4 5.0 2.0
            , mkComp 2 4 2.0 1.0
            ]
    u3 <- runUnit "Tournament example: item 1 highest, item 4 lowest, globalInc=0, conflict (1,2,3)" $
        case computeHodgeRank (Just [1, 2, 3, 4]) tournamentComps of
            Right res ->
                let m = hodgeMetrics res
                    ranking = hodgeRanking res
                in itemId (head ranking) == 1
                   && itemId (last ranking) == 4
                   && isComparisonGraphConnected m
                   && abs (globalInconsistency m) < 1e-8
                   && globalConsistency m > 0.5
                   && localInconsistency m > 0.0
                   && abs (globalConsistency m + localInconsistency m - 1.0) < 1e-8
                   && case topInconsistentTriangles res of
                        [t] -> triangleNodes t == (1, 2, 3) && abs (triangleFlowCurl t - 6.0) < 1e-9
                        _ -> False
            Left _ -> False

    -- 4. Weighted opposing comparison aggregation
    let oppComps =
            [ mkComp 1 2 6.0 2.0  -- +12
            , mkComp 2 1 3.0 1.0  -- -3  => total W = 3, weighted sum = +9, Y_12 = 3.0
            ]
        ComputationalGraph aggAdj = aggregateComparisons [1, 2] oppComps
    u4 <- runUnit "Opposing comparisons aggregate via W_ij = sum w_r and Y_ij = sum(sigma*w*s)/W_ij" $
        case Map.lookup 1 aggAdj of
            Just [e] -> destinationNode e == 2
                     && abs (edgeWeight e - 3.0) < 1e-12
                     && abs (currentFlow e - 3.0) < 1e-12
            _ -> False

    -- 5. Disconnected comparison graph
    let discComps =
            [ mkComp 1 2 4.0 1.0
            , mkComp 3 4 2.0 1.0
            ]
    u5 <- runUnit "Disconnected comparisons flag isConnected=False, components=2, zero-mean per component" $
        case computeHodgeRank (Just [1, 2, 3, 4]) discComps of
            Right res ->
                let m = hodgeMetrics res
                    scoreOf nid = head [ itemScore r | r <- hodgeRanking res, itemId r == nid ]
                in not (isComparisonGraphConnected m)
                   && hodgeRankConnectedComponents m == 2
                   && abs (scoreOf 1 + scoreOf 2) < 1e-9
                   && abs (scoreOf 3 + scoreOf 4) < 1e-9
                   && abs (scoreOf 1 - 2.0) < 1e-9
                   && abs (scoreOf 3 - 1.0) < 1e-9
            Left _ -> False

    -- 6. Validation errors
    let expectErr code res = case res of
            Left (ValidationError c _) -> c == code
            Right _ -> False
    u6 <- runUnit "Rejects empty items, self-comparison, unknown item, NaN score, invalid weight, bad config" $
        expectErr EmptyGraph (computeHodgeRank (Just []) [])
        && expectErr EmptyGraph (computeHodgeRank Nothing [])
        && expectErr DuplicateNodeId (computeHodgeRank (Just [1, 1]) [])
        && expectErr UnknownEndpoint (computeHodgeRank (Just [1, 2]) [mkComp 1 3 1.0 1.0])
        && expectErr SelfComparison (computeHodgeRank (Just [1, 2]) [mkComp 1 1 2.0 1.0])
        && expectErr NonFiniteFlow (computeHodgeRank Nothing [mkComp 1 2 (0.0 / 0.0) 1.0])
        && expectErr InvalidWeight (computeHodgeRank Nothing [mkComp 1 2 1.0 0.0])
        && expectErr InvalidSolverConfig (computeHodgeRankWithConfig (SolverConfig 0.0 Nothing) Nothing [mkComp 1 2 1.0 1.0])

    return (and [u1, u2, u3, u4, u5, u6])

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.Rank.HodgeRank] Verifying Statistical Ranking..."
    u1 <- test_deterministicHodgeRank
    putStrLn "  QuickCheck: R^2 + eta_local + eta_global == 1, sorted ranking, zero-mean components"
    r1 <- isSuccess <$> quickCheckResult prop_hodgeRankConsistencyLaws
    return (and [u1, r1])
