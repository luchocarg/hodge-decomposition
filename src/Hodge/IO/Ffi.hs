{-# LANGUAGE StrictData #-}

-- | UTF-8 C-string FFI marshalling boundary shared by the WASI reactor
-- entry point ('app/wasm/Main.hs') and native C-ABI smoke tests.
module Hodge.IO.Ffi
    ( runDecompositionCString
    , runHodgeRankCString
    , freeHaskellString
    ) where

import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy as BSL
import Data.Word (Word8)
import Foreign.C.String (CString)
import Foreign.Marshal.Alloc (free, mallocBytes)
import Foreign.Marshal.Utils (copyBytes)
import Foreign.Ptr (nullPtr)
import Foreign.Storable (pokeByteOff)
import qualified Hodge.IO.Api as Api

-- | Marshals a NUL-terminated UTF-8 JSON request into 'Api.runDecompositionJson'
-- and allocates a NUL-terminated UTF-8 response buffer (free via 'freeHaskellString').
runDecompositionCString :: CString -> IO CString
runDecompositionCString = invokeUtf8Handler Api.runDecompositionJson

-- | Marshals a NUL-terminated UTF-8 JSON request into 'Api.runHodgeRankJson'
-- and allocates a NUL-terminated UTF-8 response buffer (free via 'freeHaskellString').
runHodgeRankCString :: CString -> IO CString
runHodgeRankCString = invokeUtf8Handler Api.runHodgeRankJson

-- | Frees a C string previously allocated by 'runDecompositionCString' or
-- 'runHodgeRankCString'. Safely ignores 'nullPtr'.
freeHaskellString :: CString -> IO ()
freeHaskellString ptr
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
