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

data DecomposeFormat
    = DecompJson
    | DecompText
    | DecompCsv
    | DecompTsv
    deriving (Show, Eq)

data RankFormat
    = RankJson
    | RankCsv
    | RankTsv
    deriving (Show, Eq)

data CliCommand
    = CmdDecompose !DecomposeFormat !Dom.SolverConfig !(Maybe FilePath)
    | CmdRank !RankFormat !Dom.SolverConfig !(Maybe FilePath)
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
            putStrLn "hodge-cli 0.2.2.0"
            exitSuccess
        Right (CmdDecompose fmt cfg mPath) -> do
            inputBytes <- readInput mPath
            let (ok, outputBytes) = case fmt of
                    DecompJson -> Api.handleDecompositionJson inputBytes
                    DecompText -> Api.handleDecompositionText cfg (T.unpack (decodeUtf8Lenient inputBytes))
                    DecompCsv  -> Api.handleDecompositionCsv cfg (Just ',') (decodeUtf8Lenient inputBytes)
                    DecompTsv  -> Api.handleDecompositionCsv cfg (Just '\t') (decodeUtf8Lenient inputBytes)
            BSLC.putStrLn outputBytes
            if ok then exitSuccess else exitFailure
        Right (CmdRank fmt cfg mPath) -> do
            inputBytes <- readInput mPath
            let (ok, outputBytes) = case fmt of
                    RankJson -> Api.handleHodgeRankJson inputBytes
                    RankCsv  -> Api.handleHodgeRankCsv cfg (Just ',') (decodeUtf8Lenient inputBytes)
                    RankTsv  -> Api.handleHodgeRankCsv cfg (Just '\t') (decodeUtf8Lenient inputBytes)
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
parseArgs ("decompose":rest) =
    parseCommandArgs "decompose" parseDecomposeFlag CmdDecompose DecompJson Dom.defaultSolverConfig Nothing rest
parseArgs ("rank":rest)      =
    parseCommandArgs "rank" parseRankFlag CmdRank RankJson Dom.defaultSolverConfig Nothing rest
parseArgs (unknown:_)        = Left ("Unknown command: " ++ unknown)

parseDecomposeFlag :: String -> Maybe DecomposeFormat
parseDecomposeFlag "--text" = Just DecompText
parseDecomposeFlag "--csv"  = Just DecompCsv
parseDecomposeFlag "--tsv"  = Just DecompTsv
parseDecomposeFlag _        = Nothing

parseRankFlag :: String -> Maybe RankFormat
parseRankFlag "--csv" = Just RankCsv
parseRankFlag "--tsv" = Just RankTsv
parseRankFlag _       = Nothing

parseCommandArgs :: String
                 -> (String -> Maybe fmt)
                 -> (fmt -> Dom.SolverConfig -> Maybe FilePath -> CliCommand)
                 -> fmt
                 -> Dom.SolverConfig
                 -> Maybe FilePath
                 -> [String]
                 -> Either String CliCommand
parseCommandArgs _ _ mkCmd fmt cfg mPath [] =
    Right (mkCmd fmt cfg mPath)
parseCommandArgs _ _ _ _ _ _ ("-h":_) = Right CmdHelp
parseCommandArgs _ _ _ _ _ _ ("--help":_) = Right CmdHelp
parseCommandArgs cmd parseFmt mkCmd fmt cfg mPath ("--tolerance":valStr:rest) =
    case readMaybe valStr of
        Just tol -> parseCommandArgs cmd parseFmt mkCmd fmt (cfg { Dom.solverTolerance = tol }) mPath rest
        Nothing  -> Left ("Invalid --tolerance value: " ++ valStr)
parseCommandArgs _ _ _ _ _ _ ["--tolerance"] =
    Left "Missing value for --tolerance"
parseCommandArgs cmd parseFmt mkCmd fmt cfg mPath ("--max-iterations":valStr:rest) =
    case readMaybe valStr of
        Just n  -> parseCommandArgs cmd parseFmt mkCmd fmt (cfg { Dom.solverMaxIterations = Just n }) mPath rest
        Nothing -> Left ("Invalid --max-iterations value: " ++ valStr)
parseCommandArgs _ _ _ _ _ _ ["--max-iterations"] =
    Left "Missing value for --max-iterations"
parseCommandArgs cmd parseFmt mkCmd _ cfg mPath (flag@('-':_):rest) =
    case parseFmt flag of
        Just fmt' -> parseCommandArgs cmd parseFmt mkCmd fmt' cfg mPath rest
        Nothing   -> Left ("Unknown option for " ++ cmd ++ ": " ++ flag)
parseCommandArgs cmd parseFmt mkCmd fmt cfg Nothing (path:rest) =
    parseCommandArgs cmd parseFmt mkCmd fmt cfg (Just path) rest
parseCommandArgs _ _ _ _ _ (Just _) (extra:_) =
    Left ("Unexpected extra argument: " ++ extra)

usageText :: String
usageText = unlines
    [ "hodge-cli 0.2.2.0 — Combinatorial Hodge Decomposition & HodgeRank CLI"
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
