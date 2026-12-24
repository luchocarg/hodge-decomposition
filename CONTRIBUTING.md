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
make shell          # Interactive shell inside the Haskell container
make docs           # Compile docs/typst/main.typ to PDF (when on docs/typst-spec or after merge)
```

## Git Worktree Workflow

Feature tracks are developed in parallel sibling worktrees under `../hodge-worktrees/`:

| Worktree | Branch | Focus |
| --- | --- | --- |
| `../hodge-worktrees/typst-spec` | `docs/typst-spec` | Technical specification in English Typst |
| `../hodge-worktrees/pcg-solver` | `feat/pcg-solver` | Validation, PCG solver, weighted $L_0$, disconnected components |
| `../hodge-worktrees/hodge-3term-rank` | `feat/hodge-3term-rank` | 2-simplices, $L_2$ curl solve, 3-term Hodge & HodgeRank |
| `../hodge-worktrees/api-v2-cli` | `feat/api-v2-cli` | Simplified JSON API `0.2.0.0`, WASM exports, `hodge-cli` |

Useful commands:

```sh
git worktree list
# Inside any worktree, build and test directly using the shared Docker image:
make test
```

## Package Configuration

Keep `package.yaml` and `Engine.cabal` synchronized whenever adding modules or dependencies. Keep WASM linker flags strictly under `flag(wasm)` so native builds and tests stay unaffected.
