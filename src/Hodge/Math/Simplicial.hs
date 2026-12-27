{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE FlexibleContexts #-}
{-# LANGUAGE StrictData #-}

module Hodge.Math.Simplicial
    ( SimplicialComplex(..)
    , buildSimplicialComplex
    , findCliqueTriangles
    , applyD1
    , applyD1Transpose
    , applyD1Adjoint
    , buildL2Operator
    ) where

import Data.Array.ST (newArray, readArray, runSTUArray, writeArray)
import Data.Array.Unboxed (UArray, (!), listArray)
import Data.List (foldl', sortOn)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Hodge.Domain.Types as Dom
import Hodge.Math.LinearSolver (SparseSymOperator(..))

-- | Oriented weighted clique 2-simplicial complex @K = (V, E, T)@ backed by
-- compact 0-based unboxed arrays for matrix-free @O(|T|)@ coboundary operators.
data SimplicialComplex = SimplicialComplex
    { scEdges       :: ![Dom.InternalEdge]
    , scEdgeCount   :: !Int
    , scEdgeIndex   :: !(Map.Map Dom.EdgeIdentifier Int)
    , scEdgeFlows   :: !(UArray Int Double)
    , scEdgeWeights :: !(UArray Int Double)
    , scTriangles   :: ![Dom.Triangle]
    , scTriCount    :: !Int
    , scTriE0       :: !(UArray Int Int)
    , scTriS0       :: !(UArray Int Double)
    , scTriE1       :: !(UArray Int Int)
    , scTriS1       :: !(UArray Int Double)
    , scTriE2       :: !(UArray Int Int)
    , scTriS2       :: !(UArray Int Double)
    } deriving (Show, Eq)

-- | Builds the clique 2-simplicial complex from a 'Dom.ComputationalGraph'.
--
-- Only unordered vertex pairs @{u, v}@ (@u /= v@) with edge multiplicity 1
-- participate in clique triangles @T@; self-loops and parallel/antiparallel
-- multi-edges remain in @E@ without forming ambiguous triangles, preserving
-- @d_1 d_0 = 0@ and exact three-term W-orthogonality.
buildSimplicialComplex :: Dom.ComputationalGraph -> SimplicialComplex
buildSimplicialComplex graph@(Dom.ComputationalGraph adjMap) =
    let allEdges = sortOn Dom.edgeIdentifier (concat (Map.elems adjMap))
        !m = length allEdges
        edgeIdxMap = Map.fromList (zip (map Dom.edgeIdentifier allEdges) [0 .. m - 1])
        flowsArr = listArray (0, m - 1) (map Dom.currentFlow allEdges)
        weightsArr = listArray (0, m - 1) (map Dom.edgeWeight allEdges)
        tris = findCliqueTriangles graph
        !t = length tris
        lookupIdx eid = Map.findWithDefault 0 eid edgeIdxMap
        e0Arr = listArray (0, t - 1) [ lookupIdx (Dom.triangleEdgeAB tri) | tri <- tris ]
        s0Arr = listArray (0, t - 1) [ Dom.triangleSignAB tri             | tri <- tris ]
        e1Arr = listArray (0, t - 1) [ lookupIdx (Dom.triangleEdgeBC tri) | tri <- tris ]
        s1Arr = listArray (0, t - 1) [ Dom.triangleSignBC tri             | tri <- tris ]
        e2Arr = listArray (0, t - 1) [ lookupIdx (Dom.triangleEdgeCA tri) | tri <- tris ]
        s2Arr = listArray (0, t - 1) [ Dom.triangleSignCA tri             | tri <- tris ]
    in SimplicialComplex
        { scEdges       = allEdges
        , scEdgeCount   = m
        , scEdgeIndex   = edgeIdxMap
        , scEdgeFlows   = flowsArr
        , scEdgeWeights = weightsArr
        , scTriangles   = tris
        , scTriCount    = t
        , scTriE0       = e0Arr
        , scTriS0       = s0Arr
        , scTriE1       = e1Arr
        , scTriS1       = s1Arr
        , scTriE2       = e2Arr
        , scTriS2       = s2Arr
        }

-- | Enumerates all canonical oriented 3-cliques @(a, b, c)@ with @a < b < c@
-- formed exclusively by simple undirected edges (edge multiplicity 1).
-- Returned in deterministic ascending lexicographic order of @(a, b, c)@.
findCliqueTriangles :: Dom.ComputationalGraph -> [Dom.Triangle]
findCliqueTriangles (Dom.ComputationalGraph adjMap) =
    let allEdges = concat (Map.elems adjMap)
        -- Group non-self-loop edges by unordered canonical pair (min u v, max u v)
        grouped :: Map.Map (Dom.NodeIdentifier, Dom.NodeIdentifier) [Dom.InternalEdge]
        grouped = foldl' insertPair Map.empty allEdges

        insertPair acc e =
            let u = Dom.sourceNode e
                v = Dom.destinationNode e
            in if u == v
               then acc
               else
                   let key = if u < v then (u, v) else (v, u)
                   in Map.insertWith (++) key [e] acc

        -- Retain only unordered pairs with multiplicity == 1.
        -- Value stores (edgeId, sign along canonical p -> q where p < q).
        simpleEdges :: Map.Map (Dom.NodeIdentifier, Dom.NodeIdentifier) (Dom.EdgeIdentifier, Double)
        simpleEdges = Map.mapMaybe extractSimple grouped

        extractSimple [e] =
            let u = Dom.sourceNode e
                v = Dom.destinationNode e
                sgn = if u < v then 1.0 else -1.0
            in Just (Dom.edgeIdentifier e, sgn)
        extractSimple _ = Nothing

        -- Higher-ID adjacency map: a -> { b | b > a and {a, b} is simple }
        higherAdj :: Map.Map Dom.NodeIdentifier (Set.Set Dom.NodeIdentifier)
        higherAdj = Map.foldlWithKey'
            (\acc (p, q) _ -> Map.insertWith Set.union p (Set.singleton q) acc)
            Map.empty
            simpleEdges
    in
        [ Dom.Triangle
            { Dom.triangleNodeA  = a
            , Dom.triangleNodeB  = b
            , Dom.triangleNodeC  = c
            , Dom.triangleEdgeAB = eAB
            , Dom.triangleSignAB = sAB
            , Dom.triangleEdgeBC = eBC
            , Dom.triangleSignBC = sBC
            , Dom.triangleEdgeCA = eCA
            -- simpleEdges stores sign along canonical a -> c,
            -- whereas triangle boundary traverses c -> a, so negate.
            , Dom.triangleSignCA = negate sAC
            }
        | (a, nbrsA) <- Map.toAscList higherAdj
        , b <- Set.toAscList nbrsA
        , let nbrsB = Map.findWithDefault Set.empty b higherAdj
        , c <- Set.toAscList (Set.intersection nbrsA nbrsB)
        , Just (eAB, sAB) <- [Map.lookup (a, b) simpleEdges]
        , Just (eBC, sBC) <- [Map.lookup (b, c) simpleEdges]
        , Just (eCA, sAC) <- [Map.lookup (a, c) simpleEdges]
        ]

-- | Applies the 1-coboundary (discrete curl) @d_1 : C^1 -> C^2@ in @O(|T|)@.
-- @(d_1 f)_tau = s_ab f_{e_ab} + s_bc f_{e_bc} + s_ca f_{e_ca}@.
applyD1 :: SimplicialComplex -> UArray Int Double -> UArray Int Double
applyD1 sc f
    | t <= 0    = listArray (0, -1) []
    | otherwise = runSTUArray $ do
        out <- newArray (0, t - 1) 0.0
        let go !tau
                | tau >= t  = return ()
                | otherwise = do
                    let !val = (s0 ! tau) * (f ! (e0 ! tau))
                             + (s1 ! tau) * (f ! (e1 ! tau))
                             + (s2 ! tau) * (f ! (e2 ! tau))
                    writeArray out tau val
                    go (tau + 1)
        go 0
        return out
  where
    !t = scTriCount sc
    !e0 = scTriE0 sc
    !s0 = scTriS0 sc
    !e1 = scTriE1 sc
    !s1 = scTriS1 sc
    !e2 = scTriE2 sc
    !s2 = scTriS2 sc

-- | Applies the transpose @d_1^T : C^2 -> C^1@ in @O(|T|)@.
applyD1Transpose :: SimplicialComplex -> UArray Int Double -> UArray Int Double
applyD1Transpose sc psi
    | m <= 0    = listArray (0, -1) []
    | otherwise = runSTUArray $ do
        out <- newArray (0, m - 1) 0.0
        let go !tau
                | tau >= t  = return ()
                | otherwise = do
                    let !p = psi ! tau
                        !i0 = e0 ! tau
                        !i1 = e1 ! tau
                        !i2 = e2 ! tau
                    v0 <- readArray out i0
                    writeArray out i0 (v0 + (s0 ! tau) * p)
                    v1 <- readArray out i1
                    writeArray out i1 (v1 + (s1 ! tau) * p)
                    v2 <- readArray out i2
                    writeArray out i2 (v2 + (s2 ! tau) * p)
                    go (tau + 1)
        go 0
        return out
  where
    !m = scEdgeCount sc
    !t = scTriCount sc
    !e0 = scTriE0 sc
    !s0 = scTriS0 sc
    !e1 = scTriE1 sc
    !s1 = scTriS1 sc
    !e2 = scTriE2 sc
    !s2 = scTriS2 sc

-- | Applies the weighted formal adjoint @d_1^* = W^{-1} d_1^T : C^2 -> C^1@.
applyD1Adjoint :: SimplicialComplex -> UArray Int Double -> UArray Int Double
applyD1Adjoint sc psi
    | m <= 0    = listArray (0, -1) []
    | otherwise =
        let !d1t = applyD1Transpose sc psi
            !ws  = scEdgeWeights sc
        in runSTUArray $ do
            out <- newArray (0, m - 1) 0.0
            let go !ei
                    | ei >= m   = return ()
                    | otherwise = do
                        writeArray out ei ((d1t ! ei) / (ws ! ei))
                        go (ei + 1)
            go 0
            return out
  where
    !m = scEdgeCount sc

-- | Builds the matrix-free symmetric positive semi-definite 2-Laplacian
-- @L_2 = d_1 d_1^* = d_1 W^{-1} d_1^T@ on @C^2(K)@.
--
-- Its diagonal entries are strictly positive:
-- @(L_2)_{tau,tau} = 1/w_{e_ab} + 1/w_{e_bc} + 1/w_{e_ca}@.
buildL2Operator :: SimplicialComplex -> SparseSymOperator
buildL2Operator sc =
    let !t = scTriCount sc
        !ws = scEdgeWeights sc
        !e0 = scTriE0 sc
        !e1 = scTriE1 sc
        !e2 = scTriE2 sc
        diagArr :: UArray Int Double
        diagArr
            | t <= 0    = listArray (0, -1) []
            | otherwise = runSTUArray $ do
                arr <- newArray (0, t - 1) 0.0
                let go !tau
                        | tau >= t  = return ()
                        | otherwise = do
                            let !d = (1.0 / (ws ! (e0 ! tau)))
                                   + (1.0 / (ws ! (e1 ! tau)))
                                   + (1.0 / (ws ! (e2 ! tau)))
                            writeArray arr tau d
                            go (tau + 1)
                go 0
                return arr
    in SparseSymOperator
        { opSize    = t
        , opDiag    = diagArr
        , opApply   = applyD1 sc . applyD1Adjoint sc
        , opProject = Nothing
        }
