{-# LANGUAGE ForeignFunctionInterface #-}
{-# LANGUAGE StrictData #-}

module Main where

import Foreign.C.String (CString)
import qualified Hodge.IO.Ffi as Ffi

-- | Exported WASI/C symbol for three-term combinatorial Hodge decomposition.
foreign export ccall "run_decomposition" run_decomposition :: CString -> IO CString

-- | Exported WASI/C symbol for HodgeRank statistical pairwise ranking.
foreign export ccall "run_hodgerank" run_hodgerank :: CString -> IO CString

-- | Releases a UTF-8 C string previously returned by 'run_decomposition' or 'run_hodgerank'.
foreign export ccall "free_haskell_string" free_haskell_string :: CString -> IO ()

run_decomposition :: CString -> IO CString
run_decomposition = Ffi.runDecompositionCString

run_hodgerank :: CString -> IO CString
run_hodgerank = Ffi.runHodgeRankCString

free_haskell_string :: CString -> IO ()
free_haskell_string = Ffi.freeHaskellString

main :: IO ()
main = return ()
