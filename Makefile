IMAGE ?= hodge-engine:dev
NODE_IMAGE ?= node:20
TYPST_IMAGE ?= ghcr.io/typst/typst:latest
WORKDIR ?= /workspace

.PHONY: docker-build build test cli-test bench check-sync csv-parity-test sdk-typecheck wasm-smoke-test cli shell docs worktrees help

help:
	@echo "Targets:"
	@echo "  make docker-build   Build the reproducible Haskell 9.4 Docker image"
	@echo "  make build          Build library, executables, and tests in Docker (mounts current worktree)"
	@echo "  make test           Run Engine-test suite in Docker (mounts current worktree)"
	@echo "  make cli-test       Run end-to-end tests against the compiled hodge-cli binary"
	@echo "  make bench          Run lightweight PCG vs. Jacobi benchmark in Docker"
	@echo "  make check-sync     Verify package.yaml and Engine.cabal synchronization"
	@echo "  make csv-parity-test Run shared CSV/TSV parity fixtures against sdk/csv-parser.js (Node)"
	@echo "  make sdk-typecheck  Validate sdk/hodge-wasm.d.ts and JS SDK via tsc --noEmit"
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

cli-test:
	docker run --rm -v "$(CURDIR):$(WORKDIR)" -w $(WORKDIR) $(IMAGE) \
		cabal build exe:hodge-cli
	@BIN=$$(docker run --rm -v "$(CURDIR):$(WORKDIR)" -w $(WORKDIR) $(IMAGE) cabal list-bin exe:hodge-cli | sed 's|^$(WORKDIR)/||'); \
	if docker run --rm -v "$(CURDIR):$(WORKDIR)" -w $(WORKDIR) $(IMAGE) command -v python3 >/dev/null 2>&1; then \
		docker run --rm -v "$(CURDIR):$(WORKDIR)" -w $(WORKDIR) $(IMAGE) python3 scripts/cli-test.py "$(WORKDIR)/$$BIN"; \
	else \
		python3 scripts/cli-test.py docker run --rm -i -v "$(CURDIR):$(WORKDIR)" -w $(WORKDIR) $(IMAGE) "$(WORKDIR)/$$BIN"; \
	fi

bench:
	docker run --rm -v "$(CURDIR):$(WORKDIR)" -w $(WORKDIR) $(IMAGE) \
		cabal bench hodge-bench

check-sync:
	python3 scripts/check-cabal-sync.py

csv-parity-test:
	@if command -v node >/dev/null 2>&1; then \
		node scripts/csv-parity-test.mjs; \
	else \
		docker run --rm -v "$(CURDIR):$(WORKDIR)" -w $(WORKDIR) $(NODE_IMAGE) node scripts/csv-parity-test.mjs; \
	fi

sdk-typecheck:
	@if command -v npx >/dev/null 2>&1; then \
		npx --yes -p typescript@5.7 tsc --noEmit -p sdk/tsconfig.json; \
	else \
		docker run --rm -v "$(CURDIR):$(WORKDIR)" -w $(WORKDIR) $(NODE_IMAGE) npx --yes -p typescript@5.7 tsc --noEmit -p sdk/tsconfig.json; \
	fi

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
