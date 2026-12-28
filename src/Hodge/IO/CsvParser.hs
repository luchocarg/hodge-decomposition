{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE StrictData #-}

-- | Delimited CSV/TSV parser supporting human-readable string labels
-- (@from,to,score[,weight]@ or @from,to,flow[,weight]@) with deterministic
-- bijective mapping to 1-based 'Dom.NodeIdentifier's.
module Hodge.IO.CsvParser
    ( LabeledEdgeRow(..)
    , LabeledDataset(..)
    , parseDelimitedTable
    , toLabeledGraph
    , toLabeledComparisons
    , idToLabelIntMap
    ) where

import Data.Char (isAlpha, isDigit, isSpace)
import Data.List (foldl')
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as T
import qualified Hodge.Domain.Types as Dom
import qualified Hodge.Domain.Validation as Val
import Text.Read (readMaybe)

-- | A single parsed CSV/TSV row with string endpoint labels.
data LabeledEdgeRow = LabeledEdgeRow
    { rowFrom   :: !Text
    , rowTo     :: !Text
    , rowValue  :: !Double
    , rowWeight :: !Double
    } deriving (Show, Eq)

-- | Parsed delimited dataset with deterministic sorted bijective label mapping
-- (unique labels sorted ascending map to 'Dom.NodeIdentifier' @1..n@).
data LabeledDataset = LabeledDataset
    { datasetIdToLabel :: !(Map.Map Dom.NodeIdentifier Text)
    , datasetLabelToId :: !(Map.Map Text Dom.NodeIdentifier)
    , datasetRows      :: ![LabeledEdgeRow]
    } deriving (Show, Eq)

-- | Parses a CSV or TSV table into a 'LabeledDataset'.
--
-- * If @mDelim@ is 'Nothing', auto-detects @'\\t'@ vs @','@ from the first
--   non-empty, non-comment line.
-- * Blank lines and @#@ comment lines are ignored.
-- * An optional header row (e.g. @from,to,score,weight@) is detected and skipped.
-- * Supports 3 columns (@from,to,value@, default @weight = 1.0@) or 4 columns
--   (@from,to,value,weight@), including RFC-4180 double-quoted fields.
parseDelimitedTable :: Maybe Char -> Text -> Either Text LabeledDataset
parseDelimitedTable mDelim rawText =
    let rawLines = zip [1 :: Int ..] (T.lines (T.replace "\r" "" rawText))
        meaningful =
            [ (lineNo, stripped)
            | (lineNo, ln) <- rawLines
            , let stripped = T.strip ln
            , not (T.null stripped)
            , not ("#" `T.isPrefixOf` stripped)
            ]
    in case meaningful of
        [] -> Right (LabeledDataset Map.empty Map.empty [])
        ((_, firstLine) : _) -> do
            let delim = maybe (detectDelimiter firstLine) id mDelim
            parsedFields <- mapM (\(lnNo, ln) -> do
                fs <- splitCsvLine delim lnNo ln
                return (lnNo, fs)
                ) meaningful
            let dataRows = case parsedFields of
                    ((_, fs) : rest) | isHeaderRow fs -> rest
                    other                             -> other
            rows <- mapM parseRow dataRows
            let uniqueLabels = Set.toAscList $ foldl'
                    (\acc r -> Set.insert (rowFrom r) (Set.insert (rowTo r) acc))
                    Set.empty
                    rows
                idToLbl = Map.fromList (zip (map Dom.NodeIdentifier [1 ..]) uniqueLabels)
                lblToId = Map.fromList (zip uniqueLabels (map Dom.NodeIdentifier [1 ..]))
            Right LabeledDataset
                { datasetIdToLabel = idToLbl
                , datasetLabelToId = lblToId
                , datasetRows      = rows
                }

-- | Builds and validates a 'Dom.ComputationalGraph' from a 'LabeledDataset'.
toLabeledGraph :: LabeledDataset -> Either Dom.ValidationError Dom.ComputationalGraph
toLabeledGraph ds =
    let nodes = Map.keys (datasetIdToLabel ds)
        lblToId = datasetLabelToId ds
        edges =
            [ Dom.InternalEdge
                { Dom.edgeIdentifier  = Dom.EdgeIdentifier eid
                , Dom.sourceNode      = lblToId Map.! rowFrom r
                , Dom.destinationNode = lblToId Map.! rowTo r
                , Dom.currentFlow     = rowValue r
                , Dom.edgeWeight      = rowWeight r
                }
            | (eid, r) <- zip [1 :: Int ..] (datasetRows ds)
            ]
    in Val.validateGraphInput nodes edges

-- | Converts a 'LabeledDataset' into declared item IDs and pairwise comparisons
-- ready for 'Hodge.Rank.HodgeRank.computeHodgeRankWithConfig'.
toLabeledComparisons :: LabeledDataset -> ([Dom.NodeIdentifier], [Dom.PairwiseComparison])
toLabeledComparisons ds =
    let items = Map.keys (datasetIdToLabel ds)
        lblToId = datasetLabelToId ds
        comps =
            [ Dom.PairwiseComparison
                { Dom.comparisonFrom   = lblToId Map.! rowFrom r
                , Dom.comparisonTo     = lblToId Map.! rowTo r
                , Dom.comparisonScore  = rowValue r
                , Dom.comparisonWeight = rowWeight r
                }
            | r <- datasetRows ds
            ]
    in (items, comps)

-- | Extracts the integer-keyed label map for JSON @"labels"@ serialization.
idToLabelIntMap :: LabeledDataset -> Map.Map Int Text
idToLabelIntMap ds =
    Map.mapKeys (\(Dom.NodeIdentifier i) -> i) (datasetIdToLabel ds)

-- ============================================================================
-- Internal Parsing Helpers
-- ============================================================================

detectDelimiter :: Text -> Char
detectDelimiter line =
    if hasUnquotedTab False (T.unpack line) then '\t' else ','
  where
    hasUnquotedTab _ [] = False
    hasUnquotedTab inQ ('"' : cs) = hasUnquotedTab (not inQ) cs
    hasUnquotedTab False ('\t' : _) = True
    hasUnquotedTab inQ (_ : cs) = hasUnquotedTab inQ cs

-- | RFC-4180 single-line field splitter supporting @"..."@ and @""@ escapes.
splitCsvLine :: Char -> Int -> Text -> Either Text [Text]
splitCsvLine delim lineNo line = go (T.unpack line) []
  where
    go [] acc = Right (reverse acc)
    go cs acc = do
        (field, rest) <- parseField cs
        case rest of
            [] -> Right (reverse (field : acc))
            (c : cs')
                | c == delim ->
                    if null cs'
                        then Right (reverse ("" : field : acc))
                        else go cs' (field : acc)
                | otherwise ->
                    Left $ "Line " <> T.pack (show lineNo)
                        <> ": unexpected character after quoted field."

    parseField cs =
        let trimmed = dropWhile (\c -> c /= delim && isSpace c) cs
        in case trimmed of
            ('"' : rest) -> parseQuoted rest []
            _            ->
                let (raw, rest) = break (== delim) cs
                in Right (T.strip (T.pack raw), rest)

    parseQuoted [] _ =
        Left $ "Line " <> T.pack (show lineNo) <> ": unterminated quoted field."
    parseQuoted ('"' : '"' : rest) acc = parseQuoted rest ('"' : acc)
    parseQuoted ('"' : rest) acc =
        let afterQuote = dropWhile (\c -> c /= delim && isSpace c) rest
        in Right (T.pack (reverse acc), afterQuote)
    parseQuoted (c : rest) acc = parseQuoted rest (c : acc)

-- | Detects standard header rows (e.g. @from,to,score,weight@ or @team_a,team_b,margin@).
-- Requires the 3rd column to be a recognized alphabetic header token so malformed
-- data rows like @Japan,Spain,not_a_number@ still produce parse errors.
isHeaderRow :: [Text] -> Bool
isHeaderRow fields = case fields of
    [f1, f2, f3]     -> isHeaderToken f1 && isHeaderToken f2 && isValueHeader f3
    [f1, f2, f3, f4] -> isHeaderToken f1 && isHeaderToken f2 && isValueHeader f3 && isHeaderToken f4
    _                -> False
  where
    isHeaderToken t =
        let s = T.toLower (T.strip t)
        in not (T.null s) && T.all (\c -> isAlpha c || c == '_' || c == '-' || c == ' ') s

    isValueHeader t =
        T.toLower (T.strip t) `elem`
            [ "score", "flow", "margin", "diff", "difference", "value"
            , "points", "goal_diff", "goaldiff", "goals", "rating", "y"
            ]

parseRow :: (Int, [Text]) -> Either Text LabeledEdgeRow
parseRow (lineNo, fields) = case fields of
    [uRaw, vRaw, valRaw] ->
        buildRow lineNo uRaw vRaw valRaw Nothing
    [uRaw, vRaw, valRaw, wRaw] ->
        buildRow lineNo uRaw vRaw valRaw (Just wRaw)
    _ ->
        Left $ "Line " <> T.pack (show lineNo)
            <> ": expected 3 or 4 columns (from,to,value[,weight]), got "
            <> T.pack (show (length fields)) <> "."

buildRow :: Int -> Text -> Text -> Text -> Maybe Text -> Either Text LabeledEdgeRow
buildRow lineNo uRaw vRaw valRaw mWRaw = do
    let u = T.strip uRaw
        v = T.strip vRaw
    if T.null u || T.null v
        then Left $ "Line " <> T.pack (show lineNo) <> ": source and target labels must be non-empty."
        else do
            val <- parseDoubleField lineNo "value/score" valRaw
            w <- case mWRaw of
                Nothing -> Right 1.0
                Just wRaw
                    | T.null (T.strip wRaw) -> Right 1.0
                    | otherwise             -> parseDoubleField lineNo "weight" wRaw
            Right LabeledEdgeRow
                { rowFrom   = u
                , rowTo     = v
                , rowValue  = val
                , rowWeight = w
                }

parseDoubleField :: Int -> Text -> Text -> Either Text Double
parseDoubleField lineNo colName raw =
    let trimmed = T.strip raw
    in case parseStrictFiniteDouble (T.unpack trimmed) of
        Just d  -> Right d
        Nothing ->
            Left $ "Line " <> T.pack (show lineNo)
                <> ": invalid numeric " <> colName <> " '" <> trimmed <> "'."

-- | Parses finite decimal or scientific notation numbers matching JS SDK parity:
-- @^[+-]?(?:\\d+(?:\\.\\d+)?|\\.\\d+)(?:[eE][+-]?\\d+)?$@ with @-0.0@ normalized to @0.0@.
parseStrictFiniteDouble :: String -> Maybe Double
parseStrictFiniteDouble str = do
    normalized <- normalizeDecimal str
    d <- readMaybe normalized :: Maybe Double
    if isNaN d || isInfinite d
        then Nothing
        else Just (if d == 0 then 0.0 else d)

normalizeDecimal :: String -> Maybe String
normalizeDecimal str =
    let (signPrefix, rest0) = case str of
            ('-' : cs) -> ("-", cs)
            ('+' : cs) -> ("", cs)
            cs         -> ("", cs)
        (intPart, rest1) = span isDigit rest0
        (fracPart, rest2) = case rest1 of
            ('.' : cs) ->
                let (digits, afterFrac) = span isDigit cs
                in (Just digits, afterFrac)
            _ -> (Nothing, rest1)
        mantissaOk = case (null intPart, fracPart) of
            (False, Nothing)     -> True
            (False, Just digits) -> not (null digits)
            (True,  Just digits) -> not (null digits)
            (True,  Nothing)     -> False
    in if not mantissaOk
        then Nothing
        else
            let normalizedInt = if null intPart then "0" else intPart
                normalizedFrac = maybe "" ('.' :) fracPart
            in case rest2 of
                [] -> Just (signPrefix ++ normalizedInt ++ normalizedFrac)
                (e : expRest) | e == 'e' || e == 'E' ->
                    let (expSign, expDigits) = case expRest of
                            ('+' : ds) -> ("+", ds)
                            ('-' : ds) -> ("-", ds)
                            ds         -> ("", ds)
                    in if not (null expDigits) && all isDigit expDigits
                        then Just (signPrefix ++ normalizedInt ++ normalizedFrac ++ ('e' : expSign ++ expDigits))
                        else Nothing
                _ -> Nothing
