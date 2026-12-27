{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE FlexibleContexts #-}
{-# LANGUAGE StrictData #-}

module Hodge.Math.Potential
    ( PotentialSolution(..)
    , findConnectedComponents
    , solvePotentialsWithConfig
    , solvePotentials
    ) where

import Data.Array.ST (newArray, readArray, runSTUArray, writeArray)
import Data.Array.Unboxed (UArray, (!), listArray)
import Data.List (foldl')
import qualified Data.Map.Strict as Map
import Data.Sequence (Seq, ViewL(..), (|>), viewl)
import qualified Data.Sequence as Seq
import qualified Data.Set as Set
import qualified Hodge.Domain.Types as Dom
import Hodge.Math.LinearSolver
    ( PCGResult(..)
    , SparseSymOperator(..)
    , projectZeroMean
    , solvePCG
    )

-- | Full output of per-component weighted Poisson resolution L_0 phi = d_0^* f.
data PotentialSolution = PotentialSolution
    { potentialMap               :: !(Map.Map Dom.NodeIdentifier Dom.PotentialValue)
    , nodeComponentMap           :: !(Map.Map Dom.NodeIdentifier Int)
    , componentCount             :: !Int
    , potentialSolverDiagnostics :: !Dom.SolverDiagnostics
    } deriving (Show, Eq)

-- | Partitions the graph into undirected connected components.
-- Nodes within each component are sorted ascending, and components are ordered
-- deterministically by their smallest 'NodeIdentifier'.
findConnectedComponents :: Dom.ComputationalGraph -> [[Dom.NodeIdentifier]]
findConnectedComponents (Dom.ComputationalGraph adjMap) =
    let undirected = buildUndirectedAdjacency adjMap
        allNodes = Map.keys adjMap
        (_, compsRev) = foldl' (visitStart undirected) (Set.empty, []) allNodes
    in reverse compsRev
  where
    visitStart undirected (visited, acc) startNode
        | Set.member startNode visited = (visited, acc)
        | otherwise =
            let (visited', compSet) = bfs undirected (Set.insert startNode visited) (Set.singleton startNode) (Seq.singleton startNode)
            in (visited', Set.toAscList compSet : acc)

    bfs undirected visited compSet queue =
        case viewl queue of
            EmptyL -> (visited, compSet)
            u :< rest ->
                let nbrs = Map.findWithDefault [] u undirected
                    step (vSet, cSet, q) v
                        | Set.member v vSet = (vSet, cSet, q)
                        | otherwise = (Set.insert v vSet, Set.insert v cSet, q |> v)
                    (visited', compSet', queue') = foldl' step (visited, compSet, rest) nbrs
                in bfs undirected visited' compSet' queue'

-- | Solves the weighted Poisson equation L_0 phi = d_0^* f independently
-- on every connected component using PCG with canonical zero-mean gauge.
solvePotentialsWithConfig :: Dom.SolverConfig
                          -> Dom.ComputationalGraph
                          -> Map.Map Dom.NodeIdentifier Dom.FlowAmount
                          -> PotentialSolution
solvePotentialsWithConfig cfg graph@(Dom.ComputationalGraph adjMap) divMap =
    let comps = findConnectedComponents graph
        indexedComps = zip [0 :: Int ..] comps
        solved = map (solveComponent cfg adjMap divMap) indexedComps
        potMap = Map.unions [ pm | (pm, _, _) <- solved ]
        compMap = Map.unions [ cm | (_, cm, _) <- solved ]
        diags = [ d | (_, _, d) <- solved ]
        aggDiags = aggregateDiagnostics diags
    in PotentialSolution
        { potentialMap               = potMap
        , nodeComponentMap           = compMap
        , componentCount             = length comps
        , potentialSolverDiagnostics = aggDiags
        }

-- | Convenience wrapper solving L_0 phi = d_0^* f with 'defaultSolverConfig'.
solvePotentials :: Dom.ComputationalGraph
                -> Map.Map Dom.NodeIdentifier Dom.FlowAmount
                -> Map.Map Dom.NodeIdentifier Dom.PotentialValue
solvePotentials graph divMap =
    potentialMap (solvePotentialsWithConfig Dom.defaultSolverConfig graph divMap)

solveComponent :: Dom.SolverConfig
               -> Map.Map Dom.NodeIdentifier [Dom.InternalEdge]
               -> Map.Map Dom.NodeIdentifier Dom.FlowAmount
               -> (Int, [Dom.NodeIdentifier])
               -> ( Map.Map Dom.NodeIdentifier Dom.PotentialValue
                  , Map.Map Dom.NodeIdentifier Int
                  , Dom.SolverDiagnostics
                  )
solveComponent cfg adjMap divMap (compIdx, compNodes) =
    let !k = length compNodes
        compMap = Map.fromList [ (u, compIdx) | u <- compNodes ]
    in case compNodes of
        [] -> (Map.empty, Map.empty, Dom.zeroSolverDiagnostics)
        [single] ->
            ( Map.singleton single 0.0
            , compMap
            , Dom.zeroSolverDiagnostics
            )
        _ ->
            let idxMap = Map.fromList (zip compNodes [0 .. k - 1])
                compEdges =
                    [ (iu, iv, Dom.edgeWeight e)
                    | u <- compNodes
                    , e <- Map.findWithDefault [] u adjMap
                    , let v = Dom.destinationNode e
                    , u /= v
                    , Just iu <- [Map.lookup u idxMap]
                    , Just iv <- [Map.lookup v idxMap]
                    ]
                !m = length compEdges
                edgeU :: UArray Int Int
                edgeU = listArray (0, m - 1) [ iu | (iu, _, _) <- compEdges ]
                edgeV :: UArray Int Int
                edgeV = listArray (0, m - 1) [ iv | (_, iv, _) <- compEdges ]
                edgeW :: UArray Int Double
                edgeW = listArray (0, m - 1) [ w  | (_, _, w)  <- compEdges ]

                diagArr :: UArray Int Double
                diagArr = runSTUArray $ do
                    arr <- newArray (0, k - 1) 0.0
                    let go !ei
                            | ei >= m   = return ()
                            | otherwise = do
                                let !iu = edgeU ! ei
                                    !iv = edgeV ! ei
                                    !w  = edgeW ! ei
                                du <- readArray arr iu
                                writeArray arr iu (du + w)
                                dv <- readArray arr iv
                                writeArray arr iv (dv + w)
                                go (ei + 1)
                    go 0
                    return arr

                applyL0 :: UArray Int Double -> UArray Int Double
                applyL0 x = runSTUArray $ do
                    y <- newArray (0, k - 1) 0.0
                    let go !ei
                            | ei >= m   = return ()
                            | otherwise = do
                                let !iu = edgeU ! ei
                                    !iv = edgeV ! ei
                                    !w  = edgeW ! ei
                                    !diff = w * ((x ! iu) - (x ! iv))
                                yu <- readArray y iu
                                writeArray y iu (yu + diff)
                                yv <- readArray y iv
                                writeArray y iv (yv - diff)
                                go (ei + 1)
                    go 0
                    return y

                rhs :: UArray Int Double
                rhs = listArray (0, k - 1)
                    [ Map.findWithDefault 0.0 u divMap | u <- compNodes ]

                op = SparseSymOperator
                    { opSize    = k
                    , opDiag    = diagArr
                    , opApply   = applyL0
                    , opProject = Just projectZeroMean
                    }

                PCGResult solVec diags = solvePCG cfg op rhs
                potMap = Map.fromList
                    [ (u, solVec ! i) | (u, i) <- zip compNodes [0 .. k - 1] ]
            in (potMap, compMap, diags)

aggregateDiagnostics :: [Dom.SolverDiagnostics] -> Dom.SolverDiagnostics
aggregateDiagnostics [] = Dom.zeroSolverDiagnostics
aggregateDiagnostics ds =
    let !totalIters = foldl' (\acc d -> acc + Dom.solverIterations d) 0 ds
        !allConv    = all Dom.solverConverged ds
        !maxInf     = foldl' (\acc d -> max acc (Dom.solverResidualInf d)) 0.0 ds
        !sumL2Sq    = foldl' (\acc d -> let r = Dom.solverResidualL2 d in acc + r * r) 0.0 ds
    in Dom.SolverDiagnostics
        { Dom.solverIterations  = totalIters
        , Dom.solverConverged   = allConv
        , Dom.solverResidualInf = maxInf
        , Dom.solverResidualL2  = sqrt sumL2Sq
        }

buildUndirectedAdjacency :: Map.Map Dom.NodeIdentifier [Dom.InternalEdge]
                         -> Map.Map Dom.NodeIdentifier [Dom.NodeIdentifier]
buildUndirectedAdjacency adjMap =
    Map.foldlWithKey' addEdges Map.empty adjMap
  where
    addEdges acc u edges =
        foldl' (\innerAcc edge ->
            let v = Dom.destinationNode edge
            in if u == v
               then innerAcc
               else
                   let a1 = Map.insertWith (++) u [v] innerAcc
                       a2 = Map.insertWith (++) v [u] a1
                   in a2
        ) acc edges
