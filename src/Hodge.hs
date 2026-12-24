-- | Public facade for the Hodge decomposition library.
module Hodge
    ( module Hodge.Domain.Types
    , decompose
    ) where

import Hodge.Domain.Types
import Hodge.Math.Decomposition (decompose)
