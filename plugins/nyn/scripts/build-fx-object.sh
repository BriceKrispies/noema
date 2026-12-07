#!/usr/bin/env bash
# Builds Noema's own file and write executor for the nyn programs as one linkable object, `noema_fx.o` (WG-6470): the
# slot nyn's `nyn_effects` object fills.  Every program runs under the sandbox driver, memory-capped.
#
#   plugins/nyn/scripts/build-fx-object.sh [OUTDIR]        (default out/fx-object)
#
# 1. noema-fxemit emit: the C text of the Noema definitions (NynPlugin.Fx.defs, file family 4, write family 6, the delivery of
#    finished reads) compiled by the Noema C backend;
# 2. one translation unit: `#define NRT_LIBRARY 1`, `#define NOEMA_TEL 1` with the telemetry (codegen/runtime/noema_tel.c, WG-6472) first, the Noema runtime (codegen/runtime/noema_rt.c), the OS shim of the file kinds
#    (noema_fx_file.c), the emitted C, the window entries of an executable with no window (noema_win_none.c), the nyn ABI headers (plugins/nyn/runtime/abi, the layout of nyn's command and event
#    records, copied so the build reads nothing of nyn), and the glue (plugins/nyn/runtime/noema_fx_nyn.c);
# 3. the pinned MinGW gcc as a sandboxed tool object compiles it with -c (noema-fxdev gcc).
set -eu
cd "$(dirname "$0")/../../.."
WW=$(pwd -W)
OUT="${1:-out/fx-object}"
mkdir -p "$OUT"
TC="${NOEMA_LEAN_TOOLCHAIN:-$(cygpath -m "$HOME")/.elan/toolchains/leanprover--lean4---v4.36.0}"
DEMO=./.lake/build/bin/noema-sandbox-demo.exe
"$DEMO" "$WW/.lake/build/bin/noema-fxemit.exe" --grant-r "$WW" --grant-r "$TC" --grant-w "$WW/$OUT" \
  --env "PATH=$TC/bin;C:/Windows/System32;C:/Windows" --env "LEAN_SYSROOT=$TC" --env "LEAN_PATH=$WW/.lake/build/lib/lean" \
  --mem 8589934592 --cpu 800000 --wall 850000 -- emit "$WW/$OUT/fx.1.c"
ABI=plugins/nyn/runtime/abi
strip() { grep -v '^#include "nyn_[a-z_]*\.h"' "$1"; }
{
  printf '#define NRT_LIBRARY 1\n#define NOEMA_TEL 1\n'
  cat codegen/runtime/noema_tel.c; echo
  cat codegen/runtime/noema_rt.c; echo
  cat codegen/runtime/noema_fx_file.c; echo
  cat "$OUT/fx.1.c"; echo
  cat plugins/nyn/runtime/noema_win_none.c; echo
  strip $ABI/nyn_trace.h; echo
  strip $ABI/nyn_effects.h; echo
  strip $ABI/nyn_runtime.h; echo
  strip plugins/nyn/runtime/noema_fx_nyn.c; echo
  cat plugins/nyn/runtime/noema_nyn_rt.c
} > "$OUT/noema_fx.c"
PATH="$(cygpath -u "$TC/bin"):$PATH" ./.lake/build/bin/noema-fxdev.exe gcc "$WW/$OUT/noema_fx.c" "$WW/$OUT/noema_fx.o" \
  -c -O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11 -w
sha256sum "$OUT/noema_fx.o"
