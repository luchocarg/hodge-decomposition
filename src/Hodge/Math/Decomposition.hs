{-# LANGUAGE StrictData #-}

module Hodge.Math.Decomposition
    ( decompose
    , decomposeWithConfig
    ) where

import qualified Data.Map.Strict as Map
import qualified Hodge.Domain.Types as Dom
import qualified Hodge.Math.Gauss as Gauss
import qualified Hodge.Math.Potential as Potential
import qualified Hodge.Math.Stokes as Stokes

-- | Runs flow decomposition using 'defaultSolverConfig'.
decompose :: Dom.ComputationalGraph -> Dom.SimulationResult
decompose = decomposeWithConfig Dom.defaultSolverConfig

-- | Runs weighted flow decomposition:
-- 1. Weighted divergence d_0^* f = B W f
-- 2. Per-component PCG solve for L_0 phi = d_0^* f (zero-mean gauge)
-- 3. Gradient component d_0 phi and residual flow f - d_0 phi
decomposeWithConfig :: Dom.SolverConfig -> Dom.ComputationalGraph -> Dom.SimulationResult
decomposeWithConfig cfg graph@(Dom.ComputationalGraph adjMap) =
    let divMap = Gauss.calculateDivergences graph
        potSol = Potential.solvePotentialsWithConfig cfg graph divMap
        potMap = Potential.potentialMap potSol
        compMap = Potential.nodeComponentMap potSol

        allEdges = concat (Map.elems adjMap)
        rotMap = Stokes.calculateRotationalFlow allEdges potMap

        nodes = Map.keys adjMap
        nodeResults = map (\u ->
            Dom.CalculatedNodeResult
                { Dom.resultNodeIdentifier = u
                , Dom.divergenceValue      = Map.findWithDefault 0.0 u divMap
                , Dom.potentialValue       = Map.findWithDefault 0.0 u potMap
                , Dom.nodeComponent        = Map.findWithDefault 0 u compMap
                }
            ) nodes

        edgeResults = map (\e ->
            let eid = Dom.edgeIdentifier e
                u = Dom.sourceNode e
                v = Dom.destinationNode e
                phiU = Map.findWithDefault 0.0 u potMap
                phiV = Map.findWithDefault 0.0 v potMap
                grad = phiU - phiV
                rot = Map.findWithDefault 0.0 eid rotMap
            in Dom.CalculatedEdgeResult eid u v grad rot
            ) allEdges

        conservative = all (\r -> abs (Dom.rotationalComponent r) < 1e-7) edgeResults
    in Dom.SimulationResult
        { Dom.nodeResults          = nodeResults
        , Dom.edgeResults          = edgeResults
        , Dom.isSystemConservative = conservative
        , Dom.connectedComponents  = Potential.componentCount potSol
        , Dom.potentialDiagnostics = Potential.potentialSolverDiagnostics potSol
        }
