IMAGE ?= hodge-engine:dev
TYPST_IMAGE ?= ghcr.io/typst/typst:latest
WORKDIR ?= /workspace

.PHONY: docker-build build test bench wasm-smoke-test cli shell docs worktrees help

help:
	@echo "Targets:"
	@echo "  make docker-build   Build the reproducible Haskell 9.4 Docker image"
	@echo "  make build          Build library, executables, and tests in Docker (mounts current worktree)"
	@echo "  make test           Run Engine-test suite in Docker (mounts current worktree)"
	@echo "  make bench          Run lightweight PCG vs. Jacobi benchmark in Docker"
	@echo "  make wasm-smoke-test Run Node/WASI smoke test against compiled Engine.wasm"
	@echo "  make cli            Run hodge-cli in Docker"
	@echo "  make shell          Open an interactive bash shell inside the Haskell Docker container"
	@echo "  make docs           Compile docs/typst/main.typ to docs/typst/hodge-engine-spec.pdf via Docker"
	@echo "  make worktrees      List active git worktrees"

docker-build:
	docker build --target builder -t $(IMAGE) .

build:
	docker run --rm -v "$(CURDIR):$(WORKDIR)" -w $(WORKDIR) $(IMAGE) \
		cabal build all --enable-tests

test:
	docker run --rm -v "$(CURDIR):$(WORKDIR)" -w $(WORKDIR) $(IMAGE) \
		cabal test Engine-test --test-show-details=direct

bench:
	docker run --rm -v "$(CURDIR):$(WORKDIR)" -w $(WORKDIR) $(IMAGE) \
		cabal bench hodge-bench

wasm-smoke-test:
	node scripts/wasm-smoke-test.mjs Engine.wasm

cli:
	docker run --rm -i -v "$(CURDIR):$(WORKDIR)" -w $(WORKDIR) $(IMAGE) \
		cabal run -v0 hodge-cli

shell:
	docker run --rm -it -v "$(CURDIR):$(WORKDIR)" -w $(WORKDIR) $(IMAGE) bash

docs:
	docker run --rm -u "$(shell id -u):$(shell id -g)" -v "$(CURDIR):$(WORKDIR)" -w $(WORKDIR) $(TYPST_IMAGE) \
		compile docs/typst/main.typ docs/typst/hodge-engine-spec.pdf

worktrees:
	git worktree list
