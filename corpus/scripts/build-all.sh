#!/usr/bin/env bash
# Builds every part of Quarry offline. Run from anywhere; works on the corpus root.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

step() { printf '\n==== %s\n' "$*"; }

step "cargo build (workspace, offline)"
cargo build --offline

step "fee crate for wasm32-unknown-unknown (release)"
cargo build --offline --release -p quarry-fees --target wasm32-unknown-unknown

step "copy fee wasm to web/wasm"
mkdir -p web/wasm
cp target/wasm32-unknown-unknown/release/quarry_fees.wasm web/wasm/quarry_fees.wasm

step "dotnet build"
dotnet build dotnet/Quarry.sln

step "tsc (frontend)"
tsc -p web/tsconfig.json

printf '\n==== build complete\n'
