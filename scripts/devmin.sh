#!/usr/bin/env bash
# The minimum per command kind over N runs (default 7) of the already built out/devtrace/smoke.exe: the noise of a shared
# machine only ever adds time.  scripts/devmin.sh [RUNS]
cd "$(dirname "$0")/.." || exit 2
WW=$(pwd -W)
for r in $(seq 1 "${1:-7}"); do
  ./.lake/build/bin/noema-sandbox-demo.exe "$WW/out/devtrace/smoke.exe" --grant-r "C:/dev/nyn-consolidate/stack2/build/spv" \
    --grant-r "$WW/out/devtrace" --mem 8000000000 --wall 600000 -- "$WW/out/devtrace/script.bin" 2>&1 | grep -a "^kind "
done | sed 's/ commands, /|/;s/ s, .*//' | awk -F'[|]' '{k=$1; t=$2+0; if(!(k in m)||t<m[k])m[k]=t} END{for(k in m)printf "%s min %.3f\n",k,m[k]}' | sort
