{-# LANGUAGE OverloadedStrings #-}

module Main where

import qualified Data.ByteString.Lazy as BSL
import qualified Data.ByteString.Lazy.Char8 as BSLC
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import qualified Hodge.Domain.Types as Dom
import qualified Hodge.IO.Api as Api
import System.Environment (getArgs)
import System.Exit (exitFailure, exitSuccess)
import System.IO (hPutStrLn, stderr)
import Text.Read (readMaybe)

data InputFormat
    = FormatJson
    | FormatText
    | FormatCsv
    | FormatTsv
    deriving (Show, Eq)

data CliCommand
    = CmdDecompose !InputFormat !Dom.SolverConfig !(Maybe FilePath)
    | CmdRank !InputFormat !Dom.SolverConfig !(Maybe FilePath)
    | CmdHelp
    | CmdVersion
    deriving (Show, Eq)

main :: IO ()
main = do
    args <- getArgs
    case parseArgs args of
        Left errMsg -> do
            hPutStrLn stderr ("Error: " ++ errMsg)
            hPutStrLn stderr usageText
            exitFailure
        Right CmdHelp -> do
            putStrLn usageText
            exitSuccess
        Right CmdVersion -> do
            putStrLn "hodge-cli 0.2.1.0"
            exitSuccess
        Right (CmdDecompose fmt cfg mPath) -> do
            inputBytes <- readInput mPath
            let (ok, outputBytes) = case fmt of
                    FormatJson -> Api.handleDecompositionJson inputBytes
                    FormatText -> Api.handleDecompositionText cfg (T.unpack (decodeUtf8Lenient inputBytes))
                    FormatCsv  -> Api.handleDecompositionCsv cfg (Just ',') (decodeUtf8Lenient inputBytes)
                    FormatTsv  -> Api.handleDecompositionCsv cfg (Just '\t') (decodeUtf8Lenient inputBytes)
            BSLC.putStrLn outputBytes
            if ok then exitSuccess else exitFailure
        Right (CmdRank fmt cfg mPath) -> do
            inputBytes <- readInput mPath
            let (ok, outputBytes) = case fmt of
                    FormatJson -> Api.handleHodgeRankJson inputBytes
                    FormatCsv  -> Api.handleHodgeRankCsv cfg (Just ',') (decodeUtf8Lenient inputBytes)
                    FormatTsv  -> Api.handleHodgeRankCsv cfg (Just '\t') (decodeUtf8Lenient inputBytes)
                    FormatText -> Api.handleHodgeRankCsv cfg Nothing (decodeUtf8Lenient inputBytes)
            BSLC.putStrLn outputBytes
            if ok then exitSuccess else exitFailure

decodeUtf8Lenient :: BSL.ByteString -> T.Text
decodeUtf8Lenient = TE.decodeUtf8With (\_ _ -> Just '\xFFFD') . BSL.toStrict

readInput :: Maybe FilePath -> IO BSL.ByteString
readInput Nothing     = BSL.getContents
readInput (Just path) = BSL.readFile path

parseArgs :: [String] -> Either String CliCommand
parseArgs []                 = Right CmdHelp
parseArgs ["-h"]             = Right CmdHelp
parseArgs ["--help"]         = Right CmdHelp
parseArgs ["--version"]      = Right CmdVersion
parseArgs ("decompose":rest) = parseDecomposeArgs FormatJson Dom.defaultSolverConfig Nothing rest
parseArgs ("rank":rest)      = parseRankArgs FormatJson Dom.defaultSolverConfig Nothing rest
parseArgs (unknown:_)        = Left ("Unknown command: " ++ unknown)

parseDecomposeArgs :: InputFormat -> Dom.SolverConfig -> Maybe FilePath -> [String] -> Either String CliCommand
parseDecomposeArgs fmt cfg mPath [] = Right (CmdDecompose fmt cfg mPath)
parseDecomposeArgs _ _ _ ("-h":_) = Right CmdHelp
parseDecomposeArgs _ _ _ ("--help":_) = Right CmdHelp
parseDecomposeArgs _ cfg mPath ("--text":rest) =
    parseDecomposeArgs FormatText cfg mPath rest
parseDecomposeArgs _ cfg mPath ("--csv":rest) =
    parseDecomposeArgs FormatCsv cfg mPath rest
parseDecomposeArgs _ cfg mPath ("--tsv":rest) =
    parseDecomposeArgs FormatTsv cfg mPath rest
parseDecomposeArgs fmt cfg mPath ("--tolerance":valStr:rest) =
    case readMaybe valStr of
        Just tol -> parseDecomposeArgs fmt (cfg { Dom.solverTolerance = tol }) mPath rest
        Nothing  -> Left ("Invalid --tolerance value: " ++ valStr)
parseDecomposeArgs _ _ _ ["--tolerance"] =
    Left "Missing value for --tolerance"
parseDecomposeArgs fmt cfg mPath ("--max-iterations":valStr:rest) =
    case readMaybe valStr of
        Just n  -> parseDecomposeArgs fmt (cfg { Dom.solverMaxIterations = Just n }) mPath rest
        Nothing -> Left ("Invalid --max-iterations value: " ++ valStr)
parseDecomposeArgs _ _ _ ["--max-iterations"] =
    Left "Missing value for --max-iterations"
parseDecomposeArgs _ _ _ (flag@('-':_):_) =
    Left ("Unknown option for decompose: " ++ flag)
parseDecomposeArgs fmt cfg Nothing (path:rest) =
    parseDecomposeArgs fmt cfg (Just path) rest
parseDecomposeArgs _ _ (Just _) (extra:_) =
    Left ("Unexpected extra argument: " ++ extra)

parseRankArgs :: InputFormat -> Dom.SolverConfig -> Maybe FilePath -> [String] -> Either String CliCommand
parseRankArgs fmt cfg mPath [] = Right (CmdRank fmt cfg mPath)
parseRankArgs _ _ _ ("-h":_) = Right CmdHelp
parseRankArgs _ _ _ ("--help":_) = Right CmdHelp
parseRankArgs _ cfg mPath ("--csv":rest) =
    parseRankArgs FormatCsv cfg mPath rest
parseRankArgs _ cfg mPath ("--tsv":rest) =
    parseRankArgs FormatTsv cfg mPath rest
parseRankArgs fmt cfg mPath ("--tolerance":valStr:rest) =
    case readMaybe valStr of
        Just tol -> parseRankArgs fmt (cfg { Dom.solverTolerance = tol }) mPath rest
        Nothing  -> Left ("Invalid --tolerance value: " ++ valStr)
parseRankArgs _ _ _ ["--tolerance"] =
    Left "Missing value for --tolerance"
parseRankArgs fmt cfg mPath ("--max-iterations":valStr:rest) =
    case readMaybe valStr of
        Just n  -> parseRankArgs fmt (cfg { Dom.solverMaxIterations = Just n }) mPath rest
        Nothing -> Left ("Invalid --max-iterations value: " ++ valStr)
parseRankArgs _ _ _ ["--max-iterations"] =
    Left "Missing value for --max-iterations"
parseRankArgs _ _ _ (flag@('-':_):_) =
    Left ("Unknown option for rank: " ++ flag)
parseRankArgs fmt cfg Nothing (path:rest) =
    parseRankArgs fmt cfg (Just path) rest
parseRankArgs _ _ (Just _) (extra:_) =
    Left ("Unexpected extra argument: " ++ extra)

usageText :: String
usageText = unlines
    [ "hodge-cli 0.2.1.0 — Combinatorial Hodge Decomposition & HodgeRank CLI"
    , ""
    , "Usage:"
    , "  hodge-cli decompose [--text | --csv | --tsv] [--tolerance NUM] [--max-iterations INT] [FILE]"
    , "  hodge-cli rank [--csv | --tsv] [--tolerance NUM] [--max-iterations INT] [FILE]"
    , "  hodge-cli --help | --version"
    , ""
    , "Examples:"
    , "  hodge-cli decompose examples/condorcet_triangle.json"
    , "  hodge-cli decompose --text < examples/sample.graph"
    , "  hodge-cli rank examples/hodgerank_tournament.json"
    , "  hodge-cli rank --csv examples/wc2022_group_e.csv"
    , "  hodge-cli rank --tsv < matches.tsv"
    ]
