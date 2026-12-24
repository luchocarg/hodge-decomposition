FROM haskell:9.4 AS builder

WORKDIR /workspace

# Cache Hackage index and package dependencies first
COPY Engine.cabal cabal.project ./
RUN cabal update && cabal build --only-dependencies all --enable-tests

# Copy full repository and compile library, executables, and test suite
COPY . .
RUN cabal build all --enable-tests

CMD ["cabal", "test", "Engine-test", "--test-show-details=direct"]
