#!/usr/bin/env bash
# The bootstrap stages of the MIR -> C emitter through the C backend (WG-6274).  Every program built
# from this repository runs only through the sandbox driver, memory-capped (8 GiB by default).
#
#   scripts/cstage.sh emit DIR               stage 1: C text and encoded mirror of the emitter and the backend
#   scripts/cstage.sh build TEXT EXE         runtime + TEXT compiled with the backend's flags, by the pinned gcc tool object
#   scripts/cstage.sh run EXE IN OUT [MS]    EXE with IN on standard input; OUT gets the program's
#                                            standard output, OUT.err its error output (with the
#                                            collector's statistics) and OUT.exit the sandbox verdict
#   scripts/cstage.sh unwrap OUT TEXT        the string a program's outcome line holds
#   scripts/cstage.sh valley-hex OUT         the valley's MIR value object as one line of hex (WG-6285)
#   scripts/cstage.sh fixpoint DIR [HEX]     the bootstrap fixpoint: emit, build and run the stages, compare hashes
#
# The C compiler is the pinned MinGW gcc tool object (`NoemaTests.PinnedGcc`, run by
# `noema-cstage build`); its flags are `NoemaTests.CBackend.cflags` and `ldflags` (the optimisation
# flags and the stack reservation), which the tool object carries.
set -u
cd "$(dirname "$0")/.." || exit 2
SELF="$(pwd)/scripts/cstage.sh"
WW=$(pwd -W)
mkdir -p out # the sandbox grants out/ (write) and needs it to exist
TC="${NOEMA_LEAN_TOOLCHAIN:-$(cygpath -m "$HOME")/.elan/toolchains/leanprover--lean4---v4.36.0}"
DEMO=".lake/build/bin/noema-sandbox-demo.exe"
MEM=8589934592

tool() { # a Lean tool of this repository, in the sandbox
  timeout 900 "$DEMO" "$WW/.lake/build/bin/noema-cstage.exe" \
    --grant-r "$WW" --grant-r "$TC" --grant-w "$WW/out" \
    --env "PATH=$TC/bin;C:/Windows/System32;C:/Windows" --env "LEAN_SYSROOT=$TC" \
    --env "LEAN_PATH=$WW/.lake/build/lib/lean" \
    --mem $MEM --cpu 800000 --wall 1600000 -- "$@"
}

case "${1:-}" in
  emit) tool emit "$WW/$2" ;;
  build)
    # the host process only broker the pinned gcc: gcc itself runs in the sandbox (WG-6285)
    cat codegen/runtime/noema_rt.c > "$3.c" && echo >> "$3.c" && cat codegen/runtime/noema_win.c >> "$3.c" && echo >> "$3.c" && cat codegen/runtime/noema_fx_file.c >> "$3.c" && echo >> "$3.c" && cat codegen/runtime/noema_appc.c >> "$3.c" && echo >> "$3.c" && cat codegen/runtime/noema_broker.c >> "$3.c" && echo >> "$3.c" && cat "$2" >> "$3.c" &&
    PATH="$(cygpath -u "$TC/bin"):$PATH" ./.lake/build/bin/noema-cstage.exe build "$3.c" "$3" ;;
  valley-hex)
    # the valley's MIR value object as one line of hex: the input of the staged emitters (WG-6285)
    PATH="$(cygpath -u "$TC/bin"):$PATH" ./.lake/build/bin/noema-cemit-probe.exe --valley-hex "$2" ;;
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
  fixpoint)
    # scripts/cstage.sh fixpoint DIR [VALLEY_HEX]: stage 1 is the backend on the reference machine,
    # stage 2 the backend compiled by stage 1 and run natively, stage 3 the backend compiled by
    # stage 2.  The C text of the emitter and of the backend must be the same at every stage; with
    # VALLEY_HEX the emitters of stages 1 and 2 are run on the whole valley and must print the same C.
    D="$2"; VALLEY="${3:-}"
    sha() { sha256sum "$1" | cut -c1-64; }
    fail=0
    "$SELF" emit "$D" > /dev/null || exit 1
    "$SELF" build "$D/backend.1.c" "$D/backend1.exe" || exit 1
    for p in emitter backend; do
      "$SELF" run "$D/backend1.exe" "$D/$p.in" "$D/$p.2.raw" > /dev/null && "$SELF" unwrap "$D/$p.2.raw" "$D/$p.2.c" > /dev/null || exit 1
    done
    "$SELF" build "$D/backend.2.c" "$D/backend2.exe" || exit 1
    for p in emitter backend; do
      "$SELF" run "$D/backend2.exe" "$D/$p.in" "$D/$p.3.raw" > /dev/null && "$SELF" unwrap "$D/$p.3.raw" "$D/$p.3.c" > /dev/null || exit 1
    done
    for p in emitter backend; do
      a=$(sha "$D/$p.1.c"); b=$(sha "$D/$p.2.c"); c=$(sha "$D/$p.3.c")
      echo "$p: stage1 $a"; echo "$p: stage2 $b"; echo "$p: stage3 $c"
      [ "$a" = "$b" ] && [ "$b" = "$c" ] || { echo "$p: STAGES DIFFER"; fail=1; }
    done
    if [ -n "$VALLEY" ]; then
      for s in 1 2; do
        "$SELF" build "$D/emitter.$s.c" "$D/emitter$s.exe" || exit 1
        "$SELF" run "$D/emitter$s.exe" "$VALLEY" "$D/valley$s.raw" 1500000 > /dev/null && "$SELF" unwrap "$D/valley$s.raw" "$D/valley.s$s.c" > /dev/null || exit 1
        echo "valley from the stage-$s emitter: $(sha "$D/valley.s$s.c")"
      done
      [ "$(sha "$D/valley.s1.c")" = "$(sha "$D/valley.s2.c")" ] || { echo "VALLEY DIFFERS"; fail=1; }
    fi
    exit $fail ;;
  *) echo "usage: scripts/cstage.sh emit|build|run|unwrap ..."; exit 2 ;;
esac
