#!/usr/bin/env bash
# The nyn effects agreement run (WG-6308): nyn's executor (C:/dev/rho/executors/effect) and the Noema
# part, built by the pinned gcc, run the same scripted cases sandboxed; stdout, stderr, exit code and
# the final file tree must agree.  A coordinator check, not a suite test (two gcc builds, minutes).
#
#   scripts/fxagree.sh          regenerate out/fx/fx.1.c from the definitions, then run every case
#   scripts/fxagree.sh --table  print the reference operation table and arena schemas
set -u
cd "$(dirname "$0")/.." || exit 2
WW=$(pwd -W)
TC="${NOEMA_LEAN_TOOLCHAIN:-$(cygpath -m "$HOME")/.elan/toolchains/leanprover--lean4---v4.36.0}"
mkdir -p out/fx
if [ "${1:-}" != "--table" ]; then
  ./.lake/build/bin/noema-sandbox-demo.exe "$WW/.lake/build/bin/noema-fxemit.exe" \
    --grant-r "$WW" --grant-r "$TC" --grant-w "$WW/out" \
    --env "PATH=$TC/bin;C:/Windows/System32;C:/Windows" --env "LEAN_SYSROOT=$TC" \
    --env "LEAN_PATH=$WW/.lake/build/lib/lean" \
    --mem 8589934592 --cpu 800000 --wall 850000 -- emit "$WW/out/fx/fx.1.c" || exit 1
fi
PATH="$(cygpath -u "$TC/bin"):$PATH" ./.lake/build/bin/noema-fxagree.exe "$@"
