module Hodge.Math.GaussSpec (tests) where

import Test.QuickCheck
import qualified Data.Map.Strict as Map
import Hodge.Domain.Types
import Support.Generators (genGraphWithConfig, defaultGenConfig)
import Hodge.Math.Gauss (calculateTotalSystemDivergence)


prop_conservationOfMass :: ComputationalGraph -> Property
prop_conservationOfMass graph =
    let 
        totalDiv = calculateTotalSystemDivergence graph
        epsilon = 1e-9
    in 
        counterexample ("System is leaking mass. Net Divergence: " ++ show totalDiv) $
        abs totalDiv < epsilon

tests :: IO ()
tests = do
    putStrLn "\n[Hodge.Math.Gauss] Verifying Laws..."
    
    putStrLn "Global Conservation of Mass"
    quickCheck $ forAll (genGraphWithConfig defaultGenConfig) prop_conservationOfMass