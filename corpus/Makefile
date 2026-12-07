# Quarry: build, seed and check targets. Run from the corpus root.
# Recipes are indented with tabs (the Makefile syntax requires it).

SHELL := bash
.PHONY: all build seed smoke test bench wasm-table scenarios

all: build

build:
	bash scripts/build-all.sh

seed:
	python tools/seed.py "out/seed-$$(date +%Y%m%d-%H%M%S)/quarry.db"

smoke:
	bash scripts/smoke.sh

test:
	bash scripts/test.sh

bench:
	bash scripts/bench.sh

wasm-table:
	node tools/wasm_fee_table.mjs

scenarios:
	python tools/check_scenarios.py
