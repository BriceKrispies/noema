#!/usr/bin/env bash
# Agreement of the Noema GPU decoders with nyn's C (WG-6309, G1).  Every program built from this
# repository runs only through the sandbox driver, memory-capped (8 GiB by default).
#
#   scripts/gpuagree.sh run [DIR]      cases, emit, bundle, build both, run both, compare (default DIR out/gpuagree)
#
# The C compiler is the pinned MinGW gcc tool object (`noema-gpuagree gcc`), whose gcc runs in the
# sandbox.  The reference is nyn's own executor (read-only, NYN_DIR, default C:/dev/rho) compiled
# with the harness `plugins/nyn/harness/gpu_ref.c`.
set -u
cd "$(dirname "$0")/.." || exit 2
WW=$(pwd -W)
mkdir -p out
TC="${NOEMA_LEAN_TOOLCHAIN:-C:/Users/user/.elan/toolchains/leanprover--lean4---v4.36.0}"
NYN="${NYN_DIR:-C:/dev/rho}"
DEMO=".lake/build/bin/noema-sandbox-demo.exe"
EXE="$WW/.lake/build/bin/noema-gpuagree.exe"
MEM=8589934592
RTFLAGS="-O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11 -w -Wl,--stack,1073741824 -luser32 -lgdi32 -Wl,-u,StretchDIBits"
REFFLAGS="-O1 -std=gnu11 -w -DNYN_DEV_TRACE -ffunction-sections -Wl,--gc-sections -Wl,--stack,268435456 -luser32 -lgdi32"

tool() { # the Lean tool of this repository, in the sandbox
  timeout 900 "$DEMO" "$EXE" \
    --grant-r "$WW" --grant-r "$TC" --grant-r "$NYN" --grant-w "$WW/out" \
    --env "PATH=$TC/bin;C:/Windows/System32;C:/Windows" --env "LEAN_SYSROOT=$TC" \
    --env "LEAN_PATH=$WW/.lake/build/lib/lean" \
    --mem $MEM --cpu 800000 --wall 850000 -- "$@"
}
build() { # SRC EXE FLAGS...: the pinned gcc tool object (gcc runs in the sandbox)
  local src="$1" exe="$2"; shift 2
  PATH="$(cygpath -u "$TC/bin"):$PATH" "$EXE" gcc "$src" "$exe" "$@"
}
runexe() { # EXE STDIN OUT [MS]
  local ms="${4:-600000}"
  timeout $((ms / 1000 + 60)) "$DEMO" "$1" --stdin "$2" --mem $MEM --cpu "$ms" --wall "$ms" -- > "$3.raw" 2> "$3.err"
  grep -v '^EXIT ' "$3.raw" > "$3"
  grep '^EXIT ' "$3.raw"
}

case "${1:-}" in
  run)
    D="${2:-out/gpuagree}"
    DW="$WW/$D"
    tool cases "$DW" ${GPUAGREE_STRIDE:-40} || exit 1
    tool emit "$DW" "$WW" || exit 1
    tool bundle "$DW/ref.c" "$NYN" "$WW" || exit 1
    build "$DW/noema.c" "$DW/noema.exe" $RTFLAGS || exit 1
    build "$DW/ref.c" "$DW/ref.exe" $REFFLAGS || exit 1
    runexe "$DW/ref.exe" "$DW/cases.txt" "$DW/ref.out" || exit 1
    timeout 900 "$DEMO" "$DW/noema.exe" --stdin "$DW/noema.in" --grant-w "$DW" --mem $MEM --cpu 600000 --wall 600000 -- --out "$DW/noema.raw" > "$DW/noema.run" 2>&1
    grep '^EXIT ' "$DW/noema.run"
    tool unwrap "$DW/noema.raw" "$DW/noema.out" || exit 1
    tool compare "$DW/noema.out" "$DW/ref.out" ;;
  agree) D="${2:-out/gpuagree}"; DW="$WW/$D"
    timeout 1700 "$DEMO" "$DW/noema.exe" --stdin "$DW/noema.in" --grant-w "$DW" --mem $MEM --cpu 1600000 --wall 1650000 -- --out "$DW/noema.raw" > "$DW/noema.run" 2>&1
    grep "^EXIT " "$DW/noema.run"
    tool unwrap "$DW/noema.raw" "$DW/noema.out" && tool compare "$DW/noema.out" "$DW/ref.out" ;;
  ref) D="${2:-out/gpuagree}"; DW="$WW/$D"; tool bundle "$DW/ref.c" "$NYN" "$WW" && build "$DW/ref.c" "$DW/ref.exe" $REFFLAGS ;;
  chunks) D="${2:-out/gpuagree}"; DW="$WW/$D"; N="${3:-3000}"; TOTAL=$(grep -c . "$DW/ref.out"); : > "$DW/noema.out"
    for ((lo = 0; lo < TOTAL; lo += N)); do
      hi=$((lo + N)); tool cases "$DW/c" 1 $lo $hi > /dev/null || exit 1
      timeout 1700 "$DEMO" "$DW/noema.exe" --stdin "$DW/c/noema.in" --grant-w "$DW/c" --mem $MEM --cpu 1600000 --wall 1650000 -- --out "$DW/c/noema.raw" > "$DW/c/noema.run" 2>&1
      grep "^EXIT " "$DW/c/noema.run" | tr '
' ' '
      tool unwrap "$DW/c/noema.raw" "$DW/c/noema.out" || exit 1
      cat "$DW/c/noema.out" >> "$DW/noema.out"; echo "[$lo,$hi)"
    done
    tool compare "$DW/noema.out" "$DW/ref.out" ;;
  nbuild) D="${2:-out/gpuagree}"; DW="$WW/$D"; build "$DW/noema.c" "$DW/noema.exe" $RTFLAGS ;;
  shim) build "$WW/codegen/runtime/noema_fx_vk.c" "$WW/out/noema_fx_vk.o" -c -Wall -Wextra -Werror ;;
  emit) D="${2:-out/gpuagree}"; tool emit "$WW/$D" "$WW" ;;
  *) echo "usage: scripts/gpuagree.sh run [DIR]"; exit 2 ;;
esac
