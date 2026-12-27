{-# LANGUAGE StrictData #-}

module Hodge.IO.TextParser
    ( TextEdge
    , parseGraphText
    ) where

import Text.Parsec
import Text.Parsec.Language (emptyDef)
import Text.Parsec.String (Parser)
import qualified Text.Parsec.Token as Token

graphLangDef :: Token.LanguageDef ()
graphLangDef = emptyDef
    { Token.commentLine = "#"
    }

lexer :: Token.TokenParser ()
lexer = Token.makeTokenParser graphLangDef

integer :: Parser Integer
integer = Token.integer lexer

natural :: Parser Integer
natural = Token.natural lexer

symbol :: String -> Parser String
symbol = Token.symbol lexer

whiteSpace :: Parser ()
whiteSpace = Token.whiteSpace lexer

-- | Parses a signed floating-point or integer literal (e.g., @-15.0@, @10.5@, @4@).
signedDouble :: Parser Double
signedDouble = do
    sgn <- option 1.0 ((symbol "-" >> return (-1.0)) <|> (symbol "+" >> return 1.0))
    num <- try (Token.float lexer) <|> (fromIntegral <$> natural)
    return (sgn * num)

-- | Parsed text edge: @(from, to, flow, weight)@ where weight defaults to @1.0@.
type TextEdge = (Int, Int, Double, Double)

edgeParser :: Parser TextEdge
edgeParser = do
    u <- integer
    _ <- symbol "->"
    v <- integer
    _ <- symbol ":"
    f <- signedDouble
    w <- option 1.0 (symbol "@" >> signedDouble)
    return (fromIntegral u, fromIntegral v, f, w)

graphParser :: Parser [TextEdge]
graphParser = do
    whiteSpace
    edges <- many edgeParser
    eof
    return edges

-- | Parses graph edges using the @0.2.0.0@ text grammar:
-- @u -> v : flow [@ weight]@ (with optional @#@ line comments).
parseGraphText :: String -> Either ParseError [TextEdge]
parseGraphText = parse graphParser ""
