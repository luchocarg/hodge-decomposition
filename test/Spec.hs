module Main where

import System.Exit (exitFailure, exitSuccess)

import qualified Support.GeneratorsSpec as GenSpec

import qualified Hodge.Domain.ValidationSpec as ValidationSpec

import qualified Hodge.Graph.SpanningTreeSpec as DecomposeSpec
import qualified Hodge.Graph.TreePathSpec as PathSpec

import qualified Hodge.Math.LinearSolverSpec as SolverSpec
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

    r1 <- TextParserSpec.tests
    r2 <- MapSpec.tests

    putStrLn "\n----------------------------------------"

    r3 <- GenSpec.tests
    r4 <- ValidationSpec.tests

    putStrLn "\n----------------------------------------"

    r5 <- DecomposeSpec.tests
    r6 <- PathSpec.tests

    putStrLn "\n----------------------------------------"

    r7  <- SolverSpec.tests
    r8  <- GaussSpec.tests
    r9  <- StokesSpec.tests
    r10 <- PotSpec.tests
    r11 <- DecompSpec.tests

    putStrLn "\n----------------------------------------"

    r12 <- IntegrationSpec.tests

    putStrLn "\n========================================"
    let allPassed = and [r1, r2, r3, r4, r5, r6, r7, r8, r9, r10, r11, r12]
    if allPassed
        then do
            putStrLn "All tests passed."
            exitSuccess
        else do
            putStrLn "FAILED: One or more test checks did not pass."
            exitFailure
