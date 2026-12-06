#!/usr/bin/env bash
# Export MIR blobs and census for rho crates. Usage: export.sh <out-dir> <package>...
# Builds nothing but metadata (cargo check, release profile = the shipped profile).
# Reads a copy of rho's sources at work/rho-src (see README in FORMAT.md section 9).
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
out="$1"; shift
export CARGO_BUILD_JOBS=2
export CARGO_BUILD_RUSTC_WRAPPER=
export CARGO_TARGET_DIR="$here/work/target-$(basename "$out")"
export NOEMA_MIR_OUT="$out"
export RUSTC_WORKSPACE_WRAPPER="$here/target/release/noema-mir-export.exe"
export NOEMA_WORKSPACE_CRATES="${NOEMA_WORKSPACE_CRATES:-}"
rm -rf "$CARGO_TARGET_DIR" "$out"; mkdir -p "$out"
cd "$here/work/rho-src"
args=(); for p in "$@"; do if [ "$p" = "--workspace" ]; then args+=(--workspace); else args+=(-p "$p"); fi; done
timeout 600 cargo +nightly-2026-04-16 check --release --offline "${args[@]}"
