-- | Public facade for the Hodge decomposition and HodgeRank library.
module Hodge
    ( module Hodge.Domain.Types
    , module Hodge.Domain.Validation
    , decompose
    , decomposeWithConfig
    , computeHodgeRank
    , computeHodgeRankWithConfig
    ) where

import Hodge.Domain.Types
import Hodge.Domain.Validation
import Hodge.Math.Decomposition (decompose, decomposeWithConfig)
import Hodge.Rank.HodgeRank (computeHodgeRank, computeHodgeRankWithConfig)
