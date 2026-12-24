module Main where

import qualified Support.GeneratorsSpec as GenSpec

import qualified Hodge.Graph.SpanningTreeSpec as DecomposeSpec
import qualified Hodge.Graph.TreePathSpec as PathSpec

import qualified Hodge.Math.GaussSpec as GaussSpec
import qualified Hodge.Math.StokesSpec as StokesSpec
import qualified Hodge.Math.DecompositionSpec as DecompSpec
import qualified Hodge.Math.PotentialSpec as PotSpec

import qualified Hodge.IO.TextParserSpec as TextParserSpec
import qualified Hodge.IO.MappersSpec as MapSpec

import qualified Hodge.IO.IntegrationSpec as IntegrationSpec

main :: IO ()
main = do
    putStrLn "\n----------------------------------------"
    
    TextParserSpec.tests
    MapSpec.tests

    putStrLn "\n----------------------------------------"

    GenSpec.tests

    putStrLn "\n----------------------------------------"

    DecomposeSpec.tests
    PathSpec.tests

    putStrLn "\n----------------------------------------"

    GaussSpec.tests
    StokesSpec.tests
    PotSpec.tests
    DecompSpec.tests

    putStrLn "\n----------------------------------------"

    IntegrationSpec.tests

    putStrLn "\n════════════════════════════════════════"
    putStrLn "\nAll right"