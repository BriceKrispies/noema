#!/usr/bin/env bash
# Builds the device smoke from the current sources and prints the per-kind command times of N runs (default 3), the
# machine stubbed: the Noema logic and glue only (WG-6448).  scripts/devtime.sh [TRACE_DIR [COMMANDS [RUNS]]]
set -u
cd "$(dirname "$0")/.." || exit 2
WW=$(pwd -W)
TC="${NOEMA_LEAN_TOOLCHAIN:-$(cygpath -m "$HOME")/.elan/toolchains/leanprover--lean4---v4.36.0}"
TRACE="${1:-C:/dev/nyn-consolidate/golden1/trace}"
python scripts/devtrace.py "$TRACE" out/devtrace/script.bin "${2:-17100}" keep "${START:-0}" > /dev/null || exit 1
NOEMA_EMIT_FAST=1 NOEMA_EMIT_NAMES="$WW/out/devtrace/names.txt" lake exe noemafxdevemit smoke "$WW" out/devtrace/smoke.c > /dev/null || exit 1
PATH="$(cygpath -u "$TC/bin"):$PATH" ./.lake/build/bin/noema-fxdev.exe gcc "$WW/out/devtrace/smoke.c" "$WW/out/devtrace/smoke.exe" \
  -O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11 -w -Wl,--stack,1073741824 -luser32 -lgdi32 ${GCC_EXTRA:-} || exit 1
for r in $(seq 1 "${3:-3}"); do
  timeout 900 ./.lake/build/bin/noema-sandbox-demo.exe "$WW/out/devtrace/smoke.exe" \
    --grant-r "C:/dev/nyn-consolidate/stack2/build/spv" --grant-r "$WW/out/devtrace" \
    --mem 8000000000 --cpu 600000 --wall 600000 -- "$WW/out/devtrace/script.bin" ${SMOKE_ARGS:-} 2>&1 \
    | grep -a "^kind 2[78]\|^kind 3[78]" | sed 's/ commands, / /;s/, [0-9]* payload bytes//' | tr '\n' ' '
  echo
done
