#!/usr/bin/env bash
# xz -9e and PPMd (7-Zip, order 16, 1 GiB) sizes of the given files, each run under the sandbox (WG-6480):
# network off, 8 GB cap, wall limit, write grant on the output directory only.  Usage: baselines.sh OUTDIR FILE...
set -u
cd "$(dirname "$0")/../../../.."
out="$1"; shift
mkdir -p "$out"
W="$(pwd -W)"
DEMO=".lake/build/bin/noema-sandbox-demo.exe"
XB='C:\Program Files\Git\mingw64\bin'
SZ="${NOEMA_7ZIP_DIR:-$(cygpath -w "$HOME")\scoop\apps\7zip\current}"
for f in "$@"; do
  b=$(basename "$f")
  cp "$f" "$out/$b"
  fw="$W/out/$(basename "$out")/$b"
  $DEMO "$XB\xz.exe" --stage "$XB\liblzma-5.dll" --stage "$XB\libgcc_s_seh-1.dll" --stage "$XB\libwinpthread-1.dll" \
    --grant-w "$out" --mem 8000000000 --cpu 1200000 --wall 1200000 -- -9e -k -f "$out/$b" > /dev/null 2>&1
  $DEMO "$SZ\7z.exe" --stage "$SZ\7z.dll" --grant-w "$out" --mem 8000000000 --cpu 1200000 --wall 1200000 \
    -- a -t7z -m0=PPMd:mem=1g:o=16 -mx=9 -mmt=1 -y "$out/$b.ppmd.7z" "$out/$b" > /dev/null 2>&1
  echo "$b raw=$(stat -c %s "$out/$b") xz=$(stat -c %s "$out/$b.xz") ppmd7z=$(stat -c %s "$out/$b.ppmd.7z")"
done
