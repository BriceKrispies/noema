#!/usr/bin/env bash
# The bootstrap stages of the MIR -> C emitter through the C backend (WG-6274).  Every program built
# from this repository runs only through the sandbox driver, memory-capped (8 GiB by default).
#
#   scripts/cstage.sh emit DIR               stage 1: C text and encoded mirror of the emitter and the backend
#   scripts/cstage.sh build TEXT EXE         runtime + TEXT compiled with the backend's flags
#   scripts/cstage.sh run EXE IN OUT [MS]    EXE with IN on standard input; OUT gets the program's
#                                            standard output, OUT.err its error output (with the
#                                            collector's statistics) and OUT.exit the sandbox verdict
#   scripts/cstage.sh unwrap OUT TEXT        the string a program's outcome line holds
#
# The gcc flags are those of `NoemaTests.CBackend.gccArgs` (the optimisation flags and the stack
# reservation); change both together.
set -u
cd "$(dirname "$0")/.." || exit 2
WW=$(pwd -W)
TC="${NOEMA_LEAN_TOOLCHAIN:-C:/Users/user/.elan/toolchains/leanprover--lean4---v4.36.0}"
GCC="C:/ProgramData/mingw64/mingw64/bin/gcc.exe"
DEMO=".lake/build/bin/noema-sandbox-demo.exe"
MEM=8589934592
STACK=1073741824

tool() { # a Lean tool of this repository, in the sandbox
  timeout 900 "$DEMO" "$WW/.lake/build/bin/noema-cstage.exe" \
    --grant-r "$WW" --grant-r "$TC" --grant-w "$WW/out" \
    --env "PATH=$TC/bin;C:/Windows/System32;C:/Windows" --env "LEAN_SYSROOT=$TC" \
    --env "LEAN_PATH=$WW/.lake/build/lib/lean" \
    --mem $MEM --cpu 800000 --wall 850000 -- "$@"
}

case "${1:-}" in
  emit) tool emit "$WW/$2" ;;
  build)
    cat codegen/runtime/noema_rt.c > "$3.c" && echo >> "$3.c" && cat "$2" >> "$3.c"
    "$GCC" -O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11 -w -o "$3" "$3.c" -Wl,--stack,$STACK ;;
  run)
    MS="${5:-1200000}"
    OUTD="$(cd "$(dirname "$4")" && pwd -W)"
    # the program writes its standard output to OUT itself (`--out`): the sandbox driver keeps only
    # the first 16 MiB of what a program prints
    timeout $((MS / 1000 + 60)) "$DEMO" "$(cd "$(dirname "$2")" && pwd -W)/$(basename "$2")" \
      --stdin "$3" --env NOEMA_RT_STATS=1 --grant-w "$OUTD" --mem $MEM --cpu "$MS" --wall "$MS" -- \
      --out "$OUTD/$(basename "$4")" > "$4.exit" 2> "$4.err"
    cat "$4.exit" "$4.err" ;;
  unwrap) tool unwrap "$WW/$2" "$WW/$3" ;;
  *) echo "usage: scripts/cstage.sh emit|build|run|unwrap ..."; exit 2 ;;
esac
