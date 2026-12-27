{-# LANGUAGE OverloadedStrings #-}

module Main where

import qualified Data.ByteString.Lazy as BSL
import qualified Data.ByteString.Lazy.Char8 as BSLC
import qualified Data.Text.Encoding as TE
import qualified Data.Text as T
import qualified Hodge.Domain.Types as Dom
import qualified Hodge.IO.Api as Api
import System.Environment (getArgs)
import System.Exit (exitFailure, exitSuccess)
import System.IO (hPutStrLn, stderr)
import Text.Read (readMaybe)

data CliCommand
    = CmdDecompose !Bool !Dom.SolverConfig !(Maybe FilePath)
    | CmdRank !(Maybe FilePath)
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
            putStrLn "hodge-cli 0.2.0.0"
            exitSuccess
        Right (CmdDecompose useText cfg mPath) -> do
            inputBytes <- readInput mPath
            let (ok, outputBytes) =
                    if useText
                        then
                            let textStr = T.unpack (TE.decodeUtf8With (\_ _ -> Just '\xFFFD') (BSL.toStrict inputBytes))
                            in Api.handleDecompositionText cfg textStr
                        else Api.handleDecompositionJson inputBytes
            BSLC.putStrLn outputBytes
            if ok then exitSuccess else exitFailure
        Right (CmdRank mPath) -> do
            inputBytes <- readInput mPath
            let (ok, outputBytes) = Api.handleHodgeRankJson inputBytes
            BSLC.putStrLn outputBytes
            if ok then exitSuccess else exitFailure

readInput :: Maybe FilePath -> IO BSL.ByteString
readInput Nothing     = BSL.getContents
readInput (Just path) = BSL.readFile path

parseArgs :: [String] -> Either String CliCommand
parseArgs []              = Right CmdHelp
parseArgs ["-h"]          = Right CmdHelp
parseArgs ["--help"]      = Right CmdHelp
parseArgs ["--version"]   = Right CmdVersion
parseArgs ("decompose":rest) = parseDecomposeArgs False Dom.defaultSolverConfig Nothing rest
parseArgs ("rank":rest)      = parseRankArgs Nothing rest
parseArgs (unknown:_)        = Left ("Unknown command: " ++ unknown)

parseDecomposeArgs :: Bool -> Dom.SolverConfig -> Maybe FilePath -> [String] -> Either String CliCommand
parseDecomposeArgs useText cfg mPath [] = Right (CmdDecompose useText cfg mPath)
parseDecomposeArgs _ _ _ ("-h":_) = Right CmdHelp
parseDecomposeArgs _ _ _ ("--help":_) = Right CmdHelp
parseDecomposeArgs _ cfg mPath ("--text":rest) =
    parseDecomposeArgs True cfg mPath rest
parseDecomposeArgs useText cfg mPath ("--tolerance":valStr:rest) =
    case readMaybe valStr of
        Just tol -> parseDecomposeArgs useText (cfg { Dom.solverTolerance = tol }) mPath rest
        Nothing  -> Left ("Invalid --tolerance value: " ++ valStr)
parseDecomposeArgs _ _ _ ["--tolerance"] =
    Left "Missing value for --tolerance"
parseDecomposeArgs useText cfg mPath ("--max-iterations":valStr:rest) =
    case readMaybe valStr of
        Just n  -> parseDecomposeArgs useText (cfg { Dom.solverMaxIterations = Just n }) mPath rest
        Nothing -> Left ("Invalid --max-iterations value: " ++ valStr)
parseDecomposeArgs _ _ _ ["--max-iterations"] =
    Left "Missing value for --max-iterations"
parseDecomposeArgs _ _ _ (flag@('-':_):_) =
    Left ("Unknown option for decompose: " ++ flag)
parseDecomposeArgs useText cfg Nothing (path:rest) =
    parseDecomposeArgs useText cfg (Just path) rest
parseDecomposeArgs _ _ (Just _) (extra:_) =
    Left ("Unexpected extra argument: " ++ extra)

parseRankArgs :: Maybe FilePath -> [String] -> Either String CliCommand
parseRankArgs mPath [] = Right (CmdRank mPath)
parseRankArgs _ ("-h":_) = Right CmdHelp
parseRankArgs _ ("--help":_) = Right CmdHelp
parseRankArgs _ (flag@('-':_):_) =
    Left ("Unknown option for rank: " ++ flag)
parseRankArgs Nothing (path:rest) =
    parseRankArgs (Just path) rest
parseRankArgs (Just _) (extra:_) =
    Left ("Unexpected extra argument: " ++ extra)

usageText :: String
usageText = unlines
    [ "hodge-cli 0.2.0.0 — Combinatorial Hodge Decomposition & HodgeRank CLI"
    , ""
    , "Usage:"
    , "  hodge-cli decompose [--text] [--tolerance NUM] [--max-iterations INT] [FILE]"
    , "  hodge-cli rank [FILE]"
    , "  hodge-cli --help | --version"
    , ""
    , "Examples:"
    , "  hodge-cli decompose examples/condorcet_triangle.json"
    , "  hodge-cli decompose < examples/harmonic_4cycle.json"
    , "  hodge-cli decompose --text < examples/sample.graph"
    , "  hodge-cli rank examples/hodgerank_tournament.json"
    ]
