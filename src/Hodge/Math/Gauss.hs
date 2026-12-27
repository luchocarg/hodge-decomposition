{-# LANGUAGE StrictData #-}

module Hodge.Math.Gauss
    ( calculateDivergences
    , calculateTotalSystemDivergence
    ) where

import Data.List (foldl')
import qualified Data.Map.Strict as Map
import qualified Hodge.Domain.Types as Dom

-- | Computes weighted divergence d_0^* f = B W f for every declared node.
-- Each edge e = (u -> v) with flow f and weight w adds +w*f to u and -w*f to v.
-- Self-loops (u == v) contribute zero.
calculateDivergences :: Dom.ComputationalGraph
                     -> Map.Map Dom.NodeIdentifier Dom.FlowAmount
calculateDivergences (Dom.ComputationalGraph adjMap) =
    let initialMap = Map.map (const 0.0) adjMap
        allEdges   = concat (Map.elems adjMap)
    in foldl' processEdge initialMap allEdges

processEdge :: Map.Map Dom.NodeIdentifier Dom.FlowAmount
            -> Dom.InternalEdge
            -> Map.Map Dom.NodeIdentifier Dom.FlowAmount
processEdge accMap edge =
    let u = Dom.sourceNode edge
        v = Dom.destinationNode edge
        wf = Dom.edgeWeight edge * Dom.currentFlow edge
    in if u == v
       then accMap
       else
           let acc1 = Map.insertWith (+) u wf accMap
               acc2 = Map.insertWith (+) v (-wf) acc1
           in acc2

-- | Sum of weighted divergences across all nodes (mathematically zero).
calculateTotalSystemDivergence :: Dom.ComputationalGraph -> Dom.FlowAmount
calculateTotalSystemDivergence graph =
    sum (Map.elems (calculateDivergences graph))
