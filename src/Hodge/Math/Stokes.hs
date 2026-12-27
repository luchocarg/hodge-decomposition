{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE StrictData #-}

module Hodge.Math.Stokes
    ( CurlSolution(..)
    , calculateRotationalFlow
    , solveCurlWithConfig
    , solveCurl
    ) where

import Data.Array.Unboxed ((!))
import Data.List (foldl')
import qualified Data.Map.Strict as Map
import qualified Hodge.Domain.Types as Dom
import Hodge.Math.LinearSolver (PCGResult(..), solvePCG)
import Hodge.Math.Simplicial
    ( SimplicialComplex(..)
    , applyD1
    , applyD1Adjoint
    , buildL2Operator
    )

-- | Full output of the 2-Laplacian curl solve @L_2 psi = d_1 f@ and
-- coexact reconstruction @f_curl = d_1^* psi = W^{-1} d_1^T psi@.
data CurlSolution = CurlSolution
    { curlTriangleResults   :: ![Dom.CalculatedTriangleResult]
    , curlFlowMap           :: !(Map.Map Dom.EdgeIdentifier Dom.FlowAmount)
    , curlSolverDiagnostics :: !Dom.SolverDiagnostics
    } deriving (Show, Eq)

-- | Computes the total solenoidal (divergence-free) residual @f - d_0 phi@.
calculateRotationalFlow :: [Dom.InternalEdge]
                        -> Map.Map Dom.NodeIdentifier Dom.PotentialValue
                        -> Map.Map Dom.EdgeIdentifier Dom.FlowAmount
calculateRotationalFlow allEdges potMap =
    foldl' calculateEdgeRes Map.empty allEdges
  where
    calculateEdgeRes acc edge =
        let eid = Dom.edgeIdentifier edge
            u = Dom.sourceNode edge
            v = Dom.destinationNode edge
            totalF = Dom.currentFlow edge
            phiU = Map.findWithDefault 0.0 u potMap
            phiV = Map.findWithDefault 0.0 v potMap
            gradF = phiU - phiV
            rotF = totalF - gradF
        in Map.insert eid rotF acc

-- | Solves @L_2 psi = d_1 f@ via matrix-free diagonal PCG and reconstructs
-- the coexact curl flow @f_curl = W^{-1} d_1^T psi@.
solveCurlWithConfig :: Dom.SolverConfig -> SimplicialComplex -> CurlSolution
solveCurlWithConfig cfg sc
    | scTriCount sc <= 0 =
        CurlSolution
            { curlTriangleResults   = []
            , curlFlowMap           = Map.fromList
                [ (Dom.edgeIdentifier e, 0.0) | e <- scEdges sc ]
            , curlSolverDiagnostics = Dom.zeroSolverDiagnostics
            }
    | otherwise =
        let !rhs = applyD1 sc (scEdgeFlows sc)
            !opL2 = buildL2Operator sc
            PCGResult psiVec diags = solvePCG cfg opL2 rhs
            !curlVec = applyD1Adjoint sc psiVec
            triResults =
                [ Dom.CalculatedTriangleResult
                    { Dom.triangleNodes = (Dom.triangleNodeA tri, Dom.triangleNodeB tri, Dom.triangleNodeC tri)
                    , Dom.triangleCurlPotential = psiVec ! tau
                    , Dom.triangleFlowCurl      = rhs ! tau
                    }
                | (tau, tri) <- zip [0 :: Int ..] (scTriangles sc)
                ]
            edgeCurlMap = Map.fromList
                [ (Dom.edgeIdentifier e, curlVec ! ei)
                | (ei, e) <- zip [0 :: Int ..] (scEdges sc)
                ]
        in CurlSolution
            { curlTriangleResults   = triResults
            , curlFlowMap           = edgeCurlMap
            , curlSolverDiagnostics = diags
            }

-- | Convenience wrapper solving @L_2 psi = d_1 f@ with 'Dom.defaultSolverConfig'.
solveCurl :: SimplicialComplex -> CurlSolution
solveCurl = solveCurlWithConfig Dom.defaultSolverConfig
