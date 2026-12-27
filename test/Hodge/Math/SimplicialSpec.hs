module Hodge.Math.SimplicialSpec (tests) where

import Data.Array.Unboxed (UArray, (!), listArray)
import qualified Data.Map.Strict as Map
import Test.QuickCheck
import Hodge.Domain.Types
import Hodge.Math.Simplicial
    ( SimplicialComplex(..)
    , applyD1
    , applyD1Adjoint
    , buildSimplicialComplex
    , findCliqueTriangles
    )
import Support.Generators (genWeightedGraph)

-- | Exactness: d_1 (d_0 phi) = 0 for arbitrary vertex potentials phi.
prop_exactnessD1D0 :: Property
prop_exactnessD1D0 = forAll genWeightedGraph $ \graph@(ComputationalGraph adjMap) ->
    let nodes = Map.keys adjMap
        sc = buildSimplicialComplex graph
    in forAll (vectorOf (length nodes) (choose (-50.0, 50.0))) $ \phiVals ->
        let potMap = Map.fromList (zip nodes phiVals)
            d0Phi = listArray (0, scEdgeCount sc - 1)
                [ Map.findWithDefault 0.0 (sourceNode e) potMap
                  - Map.findWithDefault 0.0 (destinationNode e) potMap
                | e <- scEdges sc
                ]
            curl = applyD1 sc d0Phi
            maxErr = maximum (0.0 : [ abs (curl ! tau) | tau <- [0 .. scTriCount sc - 1] ])
        in counterexample ("Exactness failed: max |d_1 d_0 phi| = " ++ show maxErr) $
            maxErr < 1e-10

-- | Adjointness: <d_1 f, psi>_2 == <f, d_1^* psi>_w.
prop_d1Adjointness :: Property
prop_d1Adjointness = forAll genWeightedGraph $ \graph ->
    let sc = buildSimplicialComplex graph
        t = scTriCount sc
        m = scEdgeCount sc
    in forAll (vectorOf t (choose (-20.0, 20.0))) $ \psiVals ->
        let psi :: UArray Int Double
            psi = listArray (0, t - 1) psiVals
            d1f = applyD1 sc (scEdgeFlows sc)
            d1StarPsi = applyD1Adjoint sc psi
            lhs = sum [ (d1f ! tau) * (psi ! tau) | tau <- [0 .. t - 1] ]
            rhs = sum [ (scEdgeWeights sc ! ei) * (scEdgeFlows sc ! ei) * (d1StarPsi ! ei)
                      | ei <- [0 .. m - 1] ]
            tol = 1e-9 * max 1.0 (max (abs lhs) (abs rhs))
        in counterexample ("Adjointness failed: lhs=" ++ show lhs ++ ", rhs=" ++ show rhs) $
            abs (lhs - rhs) < tol

runUnit :: String -> Bool -> IO Bool
runUnit label ok = do
    putStrLn $ "  [" ++ (if ok then "OK" else "FAIL") ++ "] " ++ label
    return ok

mkGraph :: [Int] -> [(Int, Int, Int, Double, Double)] -> ComputationalGraph
mkGraph ns es =
    let base = Map.fromList [ (NodeIdentifier n, []) | n <- ns ]
        edges = [ InternalEdge (EdgeIdentifier eid) (NodeIdentifier u) (NodeIdentifier v) f w
                | (eid, u, v, f, w) <- es ]
    in ComputationalGraph $ foldr (\e acc -> Map.insertWith (++) (sourceNode e) [e] acc) base edges

test_triangleCounts :: IO Bool
test_triangleCounts = do
    let triGraph = mkGraph [1, 2, 3]
            [ (1, 1, 2, 4.0, 1.0)
            , (2, 2, 3, 4.0, 1.0)
            , (3, 3, 1, 4.0, 1.0)
            ]
        cycle4Graph = mkGraph [1, 2, 3, 4]
            [ (1, 1, 2, 4.0, 1.0)
            , (2, 2, 3, 4.0, 1.0)
            , (3, 3, 4, 4.0, 1.0)
            , (4, 4, 1, 4.0, 1.0)
            ]
        k4Graph = mkGraph [1, 2, 3, 4]
            [ (1, 1, 2, 1.0, 1.0)
            , (2, 1, 3, 2.0, 1.0)
            , (3, 1, 4, 3.0, 1.0)
            , (4, 2, 3, 4.0, 1.0)
            , (5, 2, 4, 5.0, 1.0)
            , (6, 3, 4, 6.0, 1.0)
            ]
        multiGraph = mkGraph [1, 2, 3]
            [ (1, 1, 2, 4.0, 1.0)
            , (2, 2, 1, 1.0, 1.0) -- antiparallel edge makes {1,2} multiplicity 2
            , (3, 2, 3, 4.0, 1.0)
            , (4, 3, 1, 4.0, 1.0)
            ]
    r1 <- runUnit "3-cycle has exactly 1 triangle (1,2,3) with signs (+1,+1,+1)" $
        case findCliqueTriangles triGraph of
            [t] -> triangleNodeA t == 1 && triangleNodeB t == 2 && triangleNodeC t == 3
                && triangleSignAB t == 1.0 && triangleSignBC t == 1.0 && triangleSignCA t == 1.0
            _ -> False
    r2 <- runUnit "Chordless 4-cycle has 0 triangles" $
        null (findCliqueTriangles cycle4Graph)
    r3 <- runUnit "Tetrahedron K4 has 4 canonical triangles" $
        length (findCliqueTriangles k4Graph) == 4
    r4 <- runUnit "Parallel/antiparallel edge pair is excluded from clique triangles" $
        null (findCliqueTriangles multiGraph)
    return (and [r1, r2, r3, r4])

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.Math.Simplicial] Verifying 2-Simplicial Complex..."
    u1 <- test_triangleCounts
    putStrLn "  Exactness d_1 d_0 = 0 (Weighted Connected)"
    r1 <- isSuccess <$> quickCheckResult prop_exactnessD1D0
    putStrLn "  Adjointness <d_1 f, psi>_2 == <f, d_1^* psi>_w"
    r2 <- isSuccess <$> quickCheckResult prop_d1Adjointness
    return (and [u1, r1, r2])
