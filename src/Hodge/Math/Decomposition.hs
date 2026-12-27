{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE StrictData #-}

module Hodge.Math.Decomposition
    ( decompose
    , decomposeWithConfig
    ) where

import Data.List (foldl')
import qualified Data.Map.Strict as Map
import qualified Hodge.Domain.Types as Dom
import qualified Hodge.Math.Gauss as Gauss
import qualified Hodge.Math.Potential as Potential
import qualified Hodge.Math.Simplicial as Simplicial
import qualified Hodge.Math.Stokes as Stokes

-- | Runs three-term combinatorial Hodge decomposition using 'Dom.defaultSolverConfig'.
decompose :: Dom.ComputationalGraph -> Dom.SimulationResult
decompose = decomposeWithConfig Dom.defaultSolverConfig

-- | Runs full weighted three-term combinatorial Hodge decomposition:
--
-- 1. Weighted divergence @d_0^* f = B W f@
-- 2. Per-component PCG solve for @L_0 phi = d_0^* f@ (zero-mean gauge)
-- 3. Clique 2-simplicial complex @K = (V, E, T)@ and PCG solve for @L_2 psi = d_1 f@
-- 4. Orthogonal split @f = f_grad + f_curl + f_harm@ with weighted energies
--    and pairwise W-orthogonality error diagnostic.
decomposeWithConfig :: Dom.SolverConfig -> Dom.ComputationalGraph -> Dom.SimulationResult
decomposeWithConfig cfg graph@(Dom.ComputationalGraph adjMap) =
    let divMap  = Gauss.calculateDivergences graph
        potSol  = Potential.solvePotentialsWithConfig cfg graph divMap
        potMap  = Potential.potentialMap potSol
        compMap = Potential.nodeComponentMap potSol

        sc      = Simplicial.buildSimplicialComplex graph
        curlSol = Stokes.solveCurlWithConfig cfg sc
        curlMap = Stokes.curlFlowMap curlSol

        allEdges = Simplicial.scEdges sc

        nodes = Map.keys adjMap
        nodeResultsList = map (\u ->
            Dom.CalculatedNodeResult
                { Dom.resultNodeIdentifier = u
                , Dom.divergenceValue      = Map.findWithDefault 0.0 u divMap
                , Dom.potentialValue       = Map.findWithDefault 0.0 u potMap
                , Dom.nodeComponent        = Map.findWithDefault 0 u compMap
                }
            ) nodes

        edgeResultsList = map (\e ->
            let eid  = Dom.edgeIdentifier e
                u    = Dom.sourceNode e
                v    = Dom.destinationNode e
                f    = Dom.currentFlow e
                w    = Dom.edgeWeight e
                phiU = Map.findWithDefault 0.0 u potMap
                phiV = Map.findWithDefault 0.0 v potMap
                grad = phiU - phiV
                curl = Map.findWithDefault 0.0 eid curlMap
                harm = f - grad - curl
            in Dom.CalculatedEdgeResult
                { Dom.resultEdgeIdentifier = eid
                , Dom.resultSource         = u
                , Dom.resultTarget         = v
                , Dom.resultOriginalFlow   = f
                , Dom.resultEdgeWeight     = w
                , Dom.gradientComponent    = grad
                , Dom.curlComponent        = curl
                , Dom.harmonicComponent    = harm
                }
            ) allEdges

        (!eTot, !eGrad, !eCurl, !eHarm, !ipGC, !ipGH, !ipCH) =
            foldl' accumulateEnergy (0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0) edgeResultsList

        ratio eVal
            | eTot > 0.0 = eVal / eTot
            | otherwise  = 0.0

        energies = Dom.EnergyBreakdown
            { Dom.totalEnergy    = eTot
            , Dom.gradientEnergy = eGrad
            , Dom.curlEnergy     = eCurl
            , Dom.harmonicEnergy = eHarm
            , Dom.gradientRatio  = ratio eGrad
            , Dom.curlRatio      = ratio eCurl
            , Dom.harmonicRatio  = ratio eHarm
            }

        !rawOrth = max (abs ipGC) (max (abs ipGH) (abs ipCH))
        !orthErr = rawOrth / max 1.0 eTot

        !conservative = all (\r ->
            abs (Dom.curlComponent r) < 1e-7 && abs (Dom.harmonicComponent r) < 1e-7
            ) edgeResultsList
    in Dom.SimulationResult
        { Dom.nodeResults          = nodeResultsList
        , Dom.edgeResults          = edgeResultsList
        , Dom.triangleResults      = Stokes.curlTriangleResults curlSol
        , Dom.energyBreakdown      = energies
        , Dom.isSystemConservative = conservative
        , Dom.connectedComponents  = Potential.componentCount potSol
        , Dom.triangleCount        = Simplicial.scTriCount sc
        , Dom.potentialDiagnostics = Potential.potentialSolverDiagnostics potSol
        , Dom.curlDiagnostics      = Stokes.curlSolverDiagnostics curlSol
        , Dom.orthogonalityError   = orthErr
        }
  where
    accumulateEnergy (!tAcc, !gAcc, !cAcc, !hAcc, !gcAcc, !ghAcc, !chAcc) r =
        let !w = Dom.resultEdgeWeight r
            !f = Dom.resultOriginalFlow r
            !g = Dom.gradientComponent r
            !c = Dom.curlComponent r
            !h = Dom.harmonicComponent r
        in ( tAcc  + w * f * f
           , gAcc  + w * g * g
           , cAcc  + w * c * c
           , hAcc  + w * h * h
           , gcAcc + w * g * c
           , ghAcc + w * g * h
           , chAcc + w * c * h
           )
