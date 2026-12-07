#!/usr/bin/env bash
# Agreement of the threaded C reduction with the reference machine (WG-6306).  Every program built
# from this repository runs only through the sandbox driver, memory-capped (8 GiB by default).
#
#   scripts/paragree.sh run [DIR]     cases + reference answers, build the C harness, run it, compare
#                                     (default DIR out/paragree)
#
# The reference is `Noema.run` on `Noema.Parallel.reduceFn` (proved to compute the fixed tree by
# `reduceFn_float_eval`).  The C side is `codegen/runtime/noema_par.c`, which spreads the same tree
# over 1, 2, 3 and 8 threads.  The C compiler is the pinned MinGW gcc tool object, run by
# `noema-gpuagree gcc` (the same gcc object `scripts/gpuagree.sh` uses).
set -u
cd "$(dirname "$0")/.." || exit 2
WW=$(pwd -W)
mkdir -p out
TC="${NOEMA_LEAN_TOOLCHAIN:-$(cygpath -m "$HOME")/.elan/toolchains/leanprover--lean4---v4.36.0}"
DEMO=".lake/build/bin/noema-sandbox-demo.exe"
PAR="$WW/.lake/build/bin/noema-paragree.exe"
GCCEXE="$WW/.lake/build/bin/noema-gpuagree.exe"
MEM=8589934592
CFLAGS="-O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11 -w -DNOEMA_PAR_MAIN -D__USE_MINGW_ANSI_STDIO=1"

tool() { # the Lean tool of this repository, in the sandbox
  timeout 1700 "$DEMO" "$PAR" \
    --grant-r "$WW" --grant-r "$TC" --grant-w "$WW/out" \
    --env "PATH=$TC/bin;C:/Windows/System32;C:/Windows" --env "LEAN_SYSROOT=$TC" \
    --mem $MEM --cpu 1600000 --wall 1650000 -- "$@"
}

case "${1:-}" in
  run)
    D="${2:-out/paragree}"
    DW="$WW/$D"
    lake build noemaparagree noemagpuagree noemasandboxdemo 2>&1 | tail -1
    tool cases "$DW" || exit 1
    PATH="$(cygpath -u "$TC/bin"):$PATH" "$GCCEXE" gcc "$WW/codegen/runtime/noema_par.c" "$DW/par.exe" $CFLAGS || exit 1
    timeout 900 "$DEMO" "$DW/par.exe" --stdin "$DW/cases.txt" --mem $MEM --cpu 600000 --wall 600000 -- > "$DW/par.raw" 2> "$DW/par.err"
    grep '^EXIT ' "$DW/par.raw"
    grep -v '^EXIT ' "$DW/par.raw" > "$DW/par.out"
    tool compare "$DW/ref.out" "$DW/par.out" ;;
  *) echo "usage: scripts/paragree.sh run [DIR]"; exit 2 ;;
esac
