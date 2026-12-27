-- | Public facade for the Hodge decomposition library.
module Hodge
    ( module Hodge.Domain.Types
    , module Hodge.Domain.Validation
    , decompose
    , decomposeWithConfig
    ) where

import Hodge.Domain.Types
import Hodge.Domain.Validation
import Hodge.Math.Decomposition (decompose, decomposeWithConfig)
