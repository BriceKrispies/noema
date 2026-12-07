#!/usr/bin/env bash
# Byte comparison of the SPIR-V modules Noema generates for the valley against nyn's own (WG-6487).
#
#   NOEMA_KHIR_DUMP=path/to/k.nkhr scripts/spirv-compare.sh [REFDIR] [OUTDIR]
#
# REFDIR is nyn's published directory (no default; or set NOEMA_SPV_REF: the 170 modules
# and manifest.json that the golden turn serves as -Spv). It is only read. OUTDIR (default out/spirv-gen)
# receives Noema's modules and manifest.json, the directory the renders load.
#
# Steps, each through the sandbox driver with a memory cap of 8 GiB and a wall limit:
#   khir      decode nyn's kernel HIR dump (NOEMA_KHIR_DUMP, required) and require identical re-encoding
#   gen       lower every published kernel with the Noema emitter into OUTDIR
#   manifest  derive manifest.json from the modules in OUTDIR (spv_dir.py's derivation)
#   table     compare every module of REFDIR with OUTDIR (one line per module, then the counts)
#
# Exit status 0 only when every published module and manifest.json are byte-equal to nyn's.
# Builds only noemaspirv and noemasandboxdemo (two Lake targets; this script runs no test suite).
set -u
cd "$(dirname "$0")/.." || exit 2
WW=$(pwd -W)
REF="${1:-${NOEMA_SPV_REF:?give the reference SPIR-V directory (nyn stack2/build/spv) or set NOEMA_SPV_REF}}"
OUT="${2:-out/spirv-gen}"
DUMP="${NOEMA_KHIR_DUMP:-}"
if [ -z "$DUMP" ] || [ ! -f "$DUMP" ]; then
  echo "set NOEMA_KHIR_DUMP to nyn's kernel HIR dump (k.nkhr); it is not in this worktree" >&2
  exit 2
fi
DEMO="$WW/.lake/build/bin/noema-sandbox-demo.exe"
SPIRV="$WW/.lake/build/bin/noema-spirv.exe"
MEM=8000000000
mkdir -p out "$OUT" || exit 2
OUTW=$(cygpath -m "$(cd "$OUT" && pwd)")
DUMPW=$(cygpath -m "$(cd "$(dirname "$DUMP")" && pwd)")/$(basename "$DUMP")
REFW=$(cygpath -m "$REF")
[ -d "$REFW" ] || { echo "no reference directory $REFW" >&2; exit 2; }

lake build noemaspirv noemasandboxdemo || exit 2

run() { # one sandboxed step: run NAME ARGS...; the program's status is the sandbox's "EXIT <code>" line
  local name=$1; shift
  local log="out/spirv-$name.log"
  echo "== $name"
  "$DEMO" "$SPIRV" "$@" 2>&1 | tee "$log"
  local rc
  rc=$(sed -n 's/^EXIT \(-\{0,1\}[0-9][0-9]*\) .*/\1/p' "$log" | tail -1)
  [ "$rc" = "0" ] || { echo "step $name failed with status ${rc:-none}"; return 1; }
  return 0
}

run khir --grant-r "$(dirname "$DUMPW")" --mem $MEM --wall 600000 -- khir "$DUMPW" || exit 1
run gen --grant-r "$(dirname "$DUMPW")" --grant-w "$OUTW" --mem $MEM --cpu 1500000 --wall 1500000 -- \
  gen "$DUMPW" "$OUTW" || exit 1
run manifest --grant-r "$OUTW" --grant-w "$OUTW" --mem $MEM --cpu 1500000 --wall 1500000 -- manifest "$OUTW" || exit 1
run table --grant-r "$REFW" --grant-r "$OUTW" --mem 4000000000 --cpu 600000 --wall 300000 -- table "$REFW" "$OUTW"
