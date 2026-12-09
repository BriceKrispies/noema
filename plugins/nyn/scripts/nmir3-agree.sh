#!/usr/bin/env bash
# Agreement of NMIR's layer-3 meaning with NMIR execution (WG-6646), for one program:
#   plugins/nyn/scripts/nmir3-agree.sh NAME FILE.nmir OUTDIR
# writes the module's C and a harness (noema-nmir3 agree-prep), compiles them with the pinned gcc and the build's
# flags under a memory cap (joblaunch), runs the cases under the sandbox (a case that hangs is reported and the run
# resumes after it), then compares with the layer-3 runs (noema-nmir3 agree-compare).  OUTDIR must be fresh.
# Needs: lake build noemanmir3 noemasandboxdemo; JOBLAUNCH (a joblaunch.exe built from plugins/nyn/tools/joblaunch.c).
set -euo pipefail
cd "$(dirname "$0")/../../.."
name="$1"; nmir="$2"; out="$3"
mkdir -p "$out"
gcc="${NYN_GCC:-C:/ProgramData/mingw64/mingw64/bin/gcc.exe}"
jl="${JOBLAUNCH:?set JOBLAUNCH to a joblaunch.exe}"
w() { cygpath -w "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
nw="$(w "$nmir")"; ow="$(w "$out")"
scripts/rustmir-sandboxed.sh noema-nmir3 --ro "$(dirname "$nmir")" --rw "$out" -- agree-prep "$name=$nw" --dir "$ow"
scripts/rustmir-sandboxed.sh noema-nmir3 --ro "$(dirname "$nmir")" --rw "$out" -- agree-cases "$name=$nw" --dir "$ow"
flags="-O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -fno-math-errno -std=gnu11"
( cd "$out"
  "$jl" 8000000000 1800000 "$gcc" $flags -w -c module.c -o module.o > gcc-module.log 2>&1
  "$jl" 8000000000 600000 "$gcc" $flags -w -c harness.c -o harness.o > gcc-harness.log 2>&1
  "$jl" 8000000000 600000 "$gcc" module.o harness.o -o agree.exe -Wl,--stack,268435456 -lm > gcc-link.log 2>&1 )
: > "$out/actual.txt"
from=0
for round in $(seq 1 50); do
  .lake/build/bin/noema-sandbox-demo.exe "$ow\\agree.exe" --grant-r "$ow" --mem 8000000000 --cpu 1800000 \
    --wall 1800000 -- "$ow\\cases.txt" "$from" > "$out/run-$round.txt" 2> "$out/run-$round.err" || true
  cat "$out/run-$round.txt" >> "$out/actual.txt"
  hang="$(grep -E '^[0-9]+ H$' "$out/run-$round.txt" | tail -1 | cut -d' ' -f1 || true)"
  if [ -z "$hang" ]; then break; fi
  from=$((hang + 1))
done
# a case whose hashes differ is rerun printing its bytes, and compared byte by byte where layer 3 determines them
scripts/rustmir-sandboxed.sh noema-nmir3 --ro "$(dirname "$nmir")" --rw "$out" -- agree-compare "$name=$nw" --dir "$ow" \
  > "$out/compare-1.txt" 2>&1 || true
if [ -s "$out/recheck-ids.txt" ]; then
  awk 'NR==FNR { want[$1] = 1; next } ($1 in want)' "$out/recheck-ids.txt" "$out/cases.txt" > "$out/cases-recheck.txt"
  .lake/build/bin/noema-sandbox-demo.exe "$ow\\agree.exe" --grant-r "$ow" --mem 8000000000 --cpu 1800000 \
    --wall 1800000 -- "$ow\\cases-recheck.txt" 0 x > "$out/recheck.txt" 2> "$out/recheck.err" || true
  scripts/rustmir-sandboxed.sh noema-nmir3 --ro "$(dirname "$nmir")" --rw "$out" -- agree-compare "$name=$nw" --dir "$ow" \
    --recheck "$ow\\recheck.txt"
else
  cat "$out/compare-1.txt"
fi
