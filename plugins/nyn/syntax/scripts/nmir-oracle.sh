#!/usr/bin/env bash
# Exports the NMIR of nyn programs with nyn's compiler as the oracle (WG-6480), under a Job Object memory cap and
# wall limit (plugins/nyn/tools/joblaunch.c; the compiler cannot run in the sandbox, see plugins/nyn/BAKE.md).
# Usage: nmir-oracle.sh TREE OUTDIR JOBLAUNCH NYN TOOL...   (TREE: a nyn distribution tree; OUTDIR: a fresh directory)
set -u
tree="$1"; out="$2"; jl="$3"; nyn="$4"; shift 4
for t in "$@"; do
  mkdir -p "$out/$t"
  ( cd "$tree" && "$jl" 8000000000 900000 "$nyn" build "$tree/tools/$t" -o "$out/$t/$t.exe" --emit-nmir "$out/$t/$t.nmir" > "$out/$t/log.txt" 2>&1 )
  echo "$t exit=$? $(sha256sum "$out/$t/$t.nmir" 2>/dev/null | cut -d' ' -f1)"
done
