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

prop_hodgeRankPermutationInvariance :: Property
prop_hodgeRankPermutationInvariance = forAll genComparisons $ \(items, comps) ->
    let n = length items
        targetIds = map NodeIdentifier [201 .. 200 + n]
    in forAll (shuffle targetIds) $ \permTargets ->
        let permMap = Map.fromList (zip items permTargets)
            remap u = permMap Map.! u
            permItems = map remap items
            permComps = map (\c -> c { comparisonFrom = remap (comparisonFrom c)
                                     , comparisonTo   = remap (comparisonTo c) }) comps
        in case (computeHodgeRank (Just items) comps, computeHodgeRank (Just permItems) permComps) of
            (Right r1, Right r2) ->
                let s1 = Map.fromList [ (itemId e, itemScore e) | e <- hodgeRanking r1 ]
                    s2 = Map.fromList [ (itemId e, itemScore e) | e <- hodgeRanking r2 ]
                    m1 = hodgeMetrics r1
                    m2 = hodgeMetrics r2
                    scoresOk = all (\u -> abs ((s1 Map.! u) - (s2 Map.! remap u)) < 1e-8) items
                    metricsOk =
                        abs (globalConsistency m1 - globalConsistency m2) < 1e-8
                        && abs (localInconsistency m1 - localInconsistency m2) < 1e-8
                        && abs (globalInconsistency m1 - globalInconsistency m2) < 1e-8
                in counterexample "HodgeRank node permutation invariance violated" (scoresOk && metricsOk)
            _ -> counterexample "Unexpected validation error during permutation test" False

prop_hodgeRankScoreScaling :: Property
prop_hodgeRankScoreScaling = forAll genComparisons $ \(items, comps) ->
    forAll (oneof [choose (-25.0, -0.1), choose (0.1, 25.0)]) $ \c ->
        let scaledComps = map (\comp -> comp { comparisonScore = c * comparisonScore comp }) comps
        in case (computeHodgeRank (Just items) comps, computeHodgeRank (Just items) scaledComps) of
            (Right r1, Right r2) ->
                let s1 = Map.fromList [ (itemId e, itemScore e) | e <- hodgeRanking r1 ]
                    s2 = Map.fromList [ (itemId e, itemScore e) | e <- hodgeRanking r2 ]
                    m1 = hodgeMetrics r1
                    m2 = hodgeMetrics r2
                    tol = 1e-7 * max 1.0 (abs c * maximum (1.0 : map abs (Map.elems s1)))
                    scoresOk = all (\u -> abs ((s2 Map.! u) - c * (s1 Map.! u)) < tol) items
                    metricsOk =
                        abs (globalConsistency m1 - globalConsistency m2) < 1e-8
                        && abs (localInconsistency m1 - localInconsistency m2) < 1e-8
                        && abs (globalInconsistency m1 - globalInconsistency m2) < 1e-8
                in counterexample ("HodgeRank score scaling failed for c=" ++ show c) (scoresOk && metricsOk)
            _ -> counterexample "Unexpected validation error during score scaling test" False

prop_hodgeRankWeightScaling :: Property
prop_hodgeRankWeightScaling = forAll genComparisons $ \(items, comps) ->
    forAll (choose (0.05, 50.0)) $ \c ->
        let scaledComps = map (\comp -> comp { comparisonWeight = c * comparisonWeight comp }) comps
        in case (computeHodgeRank (Just items) comps, computeHodgeRank (Just items) scaledComps) of
            (Right r1, Right r2) ->
                let s1 = Map.fromList [ (itemId e, itemScore e) | e <- hodgeRanking r1 ]
                    s2 = Map.fromList [ (itemId e, itemScore e) | e <- hodgeRanking r2 ]
                    m1 = hodgeMetrics r1
                    m2 = hodgeMetrics r2
                    scoresOk = all (\u -> abs ((s2 Map.! u) - (s1 Map.! u)) < 1e-8) items
                    metricsOk =
                        abs (globalConsistency m1 - globalConsistency m2) < 1e-8
                        && abs (localInconsistency m1 - localInconsistency m2) < 1e-8
                        && abs (globalInconsistency m1 - globalInconsistency m2) < 1e-8
                in counterexample ("HodgeRank weight scaling failed for c=" ++ show c) (scoresOk && metricsOk)
            _ -> counterexample "Unexpected validation error during weight scaling test" False

prop_hodgeRankOrientationReversal :: Property
prop_hodgeRankOrientationReversal = forAll genComparisons $ \(items, comps) ->
    forAll (vectorOf (length comps) (arbitrary :: Gen Bool)) $ \flips ->
        let flippedComps = zipWith (\doFlip comp ->
                if doFlip
                then comp { comparisonFrom  = comparisonTo comp
                          , comparisonTo    = comparisonFrom comp
                          , comparisonScore = negate (comparisonScore comp)
                          }
                else comp
                ) flips comps
        in case (computeHodgeRank (Just items) comps, computeHodgeRank (Just items) flippedComps) of
            (Right r1, Right r2) ->
                let s1 = Map.fromList [ (itemId e, itemScore e) | e <- hodgeRanking r1 ]
                    s2 = Map.fromList [ (itemId e, itemScore e) | e <- hodgeRanking r2 ]
                    m1 = hodgeMetrics r1
                    m2 = hodgeMetrics r2
                    scoresOk = all (\u -> abs ((s2 Map.! u) - (s1 Map.! u)) < 1e-8) items
                    metricsOk =
                        abs (globalConsistency m1 - globalConsistency m2) < 1e-8
                        && abs (localInconsistency m1 - localInconsistency m2) < 1e-8
                        && abs (globalInconsistency m1 - globalInconsistency m2) < 1e-8
                in counterexample "HodgeRank orientation reversal invariance violated" (scoresOk && metricsOk)
            _ -> counterexample "Unexpected validation error during orientation reversal test" False

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.Rank.HodgeRank] Verifying Statistical Ranking & Symmetries..."
    u1 <- test_deterministicHodgeRank
    putStrLn "  QuickCheck: R^2 + eta_local + eta_global == 1, sorted ranking, zero-mean components"
    r1 <- isSuccess <$> quickCheckResult prop_hodgeRankConsistencyLaws
    putStrLn "  QuickCheck: Node ID Permutation Invariance (scores, R^2, eta_local, eta_global)"
    r2 <- isSuccess <$> quickCheckResult prop_hodgeRankPermutationInvariance
    putStrLn "  QuickCheck: Score Scaling Linearity (c /= 0)"
    r3 <- isSuccess <$> quickCheckResult prop_hodgeRankScoreScaling
    putStrLn "  QuickCheck: Weight Scaling Invariance (c > 0)"
    r4 <- isSuccess <$> quickCheckResult prop_hodgeRankWeightScaling
    putStrLn "  QuickCheck: Comparison Orientation Reversal ((u,v,s) -> (v,u,-s))"
    r5 <- isSuccess <$> quickCheckResult prop_hodgeRankOrientationReversal
    return (and [u1, r1, r2, r3, r4, r5])
