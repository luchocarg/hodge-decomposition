# Contributing

Thank you for contributing to `hodge-decomposition`!

## Repository Layout

- `src/Hodge.hs` and `src/Hodge/**`: Pure Haskell library (`Domain`, `Math`, `Rank`, `Graph`, `IO`).
- `app/wasm/Main.hs`: WebAssembly FFI entry point (`exe:Engine`, enabled via `-fwasm`).
- `app/cli/Main.hs`: Native command-line entry point (`exe:hodge-cli`).
- `test/`: Property-based and deterministic test suite mirroring `src/`.
- `docs/typst/`: Technical specification written in Typst (compiled to PDF in CI and Docker).
- `examples/`: Sample JSON and text inputs for testing and demonstrations.

## Development Workflow with Docker

You do not need a local GHC installation to build or test the project:

```sh
make docker-build   # Build the Haskell 9.4 image once (caches Cabal dependencies)
make build          # Compile library, executables, and tests
make test           # Run Engine-test suite
make bench          # Run lightweight PCG vs. Jacobi benchmark
make shell          # Interactive shell inside the Haskell container
make docs           # Compile docs/typst/main.typ to docs/typst/hodge-engine-spec.pdf
```

## Git Worktree Workflow

For parallel feature development, create isolated sibling worktrees under `../hodge-worktrees/`:

```sh
git worktree add -b feat/<feature-name> ../hodge-worktrees/<feature-name> main
git worktree list
# Inside any worktree, build and test directly using the shared Docker image:
make test
```

Remove merged worktrees once integrated into `main` (`git worktree remove ../hodge-worktrees/<feature-name>`).

## Package Configuration

Keep `package.yaml` and `Engine.cabal` synchronized whenever adding modules or dependencies. Keep WASM linker flags strictly under `flag(wasm)` so native builds and tests stay unaffected.
