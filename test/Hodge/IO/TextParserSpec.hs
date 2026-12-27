module Hodge.IO.TextParserSpec (tests) where

import Data.Either (isLeft)
import Test.QuickCheck
import Hodge.IO.TextParser (parseGraphText)

prop_parseValidString :: Bool
prop_parseValidString =
    let input = "1 -> 2 : 10.0\n2 -> 3 : 5.5\n3 -> 1 : -15.0"
    in case parseGraphText input of
        Right [(1, 2, 10.0, 1.0), (2, 3, 5.5, 1.0), (3, 1, -15.0, 1.0)] -> True
        _ -> False

prop_parseWhitespaceAndWeights :: Bool
prop_parseWhitespaceAndWeights =
    let input = "# sample weighted graph\n  1   ->  2 :   -20.5  @  2.5 \n 2 -> 3 : 4 @ 3 "
    in case parseGraphText input of
        Right [(1, 2, -20.5, 2.5), (2, 3, 4.0, 3.0)] -> True
        _ -> False

prop_parseInvalidInput :: Bool
prop_parseInvalidInput =
    let input = "That's not a graph"
    in isLeft (parseGraphText input)

tests :: IO Bool
tests = do
    putStrLn "\n[Hodge.IO.TextParser] Verifying Syntax..."

    putStrLn "  Basic Parsing (including negative decimal flows)"
    r1 <- isSuccess <$> quickCheckResult prop_parseValidString

    putStrLn "  Whitespace, Comments, and Optional @ Weight"
    r2 <- isSuccess <$> quickCheckResult prop_parseWhitespaceAndWeights

    putStrLn "  Invalid Input Rejection"
    r3 <- isSuccess <$> quickCheckResult prop_parseInvalidInput

    return $ and [r1, r2, r3]
