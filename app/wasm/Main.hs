{-# LANGUAGE ForeignFunctionInterface #-}
{-# LANGUAGE StrictData #-}

module Main where

import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy as BSL
import Data.Word (Word8)
import Foreign.C.String (CString)
import Foreign.Marshal.Alloc (free, mallocBytes)
import Foreign.Marshal.Utils (copyBytes)
import Foreign.Ptr (nullPtr)
import Foreign.Storable (pokeByteOff)
import qualified Hodge.IO.Api as Api

-- | Exported WASI/C symbol for three-term combinatorial Hodge decomposition.
-- Expects a NUL-terminated UTF-8 JSON request string; returns a newly allocated
-- NUL-terminated UTF-8 JSON response envelope (must be freed with 'free_haskell_string').
foreign export ccall "run_decomposition" run_decomposition :: CString -> IO CString

-- | Exported WASI/C symbol for HodgeRank statistical pairwise ranking.
-- Expects a NUL-terminated UTF-8 JSON request string; returns a newly allocated
-- NUL-terminated UTF-8 JSON response envelope (must be freed with 'free_haskell_string').
foreign export ccall "run_hodgerank" run_hodgerank :: CString -> IO CString

-- | Releases a UTF-8 C string previously returned by 'run_decomposition' or 'run_hodgerank'.
foreign export ccall "free_haskell_string" free_haskell_string :: CString -> IO ()

run_decomposition :: CString -> IO CString
run_decomposition = invokeUtf8Handler Api.runDecompositionJson

run_hodgerank :: CString -> IO CString
run_hodgerank = invokeUtf8Handler Api.runHodgeRankJson

free_haskell_string :: CString -> IO ()
free_haskell_string ptr
    | ptr == nullPtr = return ()
    | otherwise      = free ptr

invokeUtf8Handler :: (BSL.ByteString -> BSL.ByteString) -> CString -> IO CString
invokeUtf8Handler handler inputPtr = do
    inputStrict <- if inputPtr == nullPtr
                   then return BS.empty
                   else BS.packCString inputPtr
    let outputLazy = handler (BSL.fromStrict inputStrict)
    newUtf8CString outputLazy

newUtf8CString :: BSL.ByteString -> IO CString
newUtf8CString lazyBytes = do
    let strictBytes = BSL.toStrict lazyBytes
    BS.useAsCStringLen strictBytes $ \(srcPtr, len) -> do
        dstPtr <- mallocBytes (len + 1)
        copyBytes dstPtr srcPtr len
        pokeByteOff dstPtr len (0 :: Word8)
        return dstPtr

main :: IO ()
main = return ()
