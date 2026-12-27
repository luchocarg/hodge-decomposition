module Hodge.IO.TextParserSpec (tests) where

import Test.QuickCheck
import Hodge.IO.TextParser (parseGraphText)
import Data.Either (isLeft)

prop_parseValidString :: Bool
prop_parseValidString =
    let input = "1 -> 2 : 10.0\n2 -> 3 : 5.5"
    in case parseGraphText input of
        Right edges -> length edges == 2
        Left _ -> False

prop_parseWhitespace :: Bool
prop_parseWhitespace =
    let input = "  1   ->  2 :   20   "
    in case parseGraphText input of
        Right [(u, v, f)] -> u == 1 && v == 2 && f == 20.0
        _ -> False

prop_parseInvalidInput :: Bool
prop_parseInvalidInput =
    let input = "That's not a graph"
    in isLeft (parseGraphText input)

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.IO.TextParser] Verifying Syntax..."

    putStrLn "  Basic Parsing"
    r1 <- isSuccess <$> quickCheckResult prop_parseValidString

    putStrLn "  Whitespace Tolerance"
    r2 <- isSuccess <$> quickCheckResult prop_parseWhitespace

    putStrLn "  Invalid Input Rejection"
    r3 <- isSuccess <$> quickCheckResult prop_parseInvalidInput

    return $ and [r1, r2, r3]
