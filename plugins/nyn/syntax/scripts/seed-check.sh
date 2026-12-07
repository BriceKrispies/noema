#!/usr/bin/env bash
# The seed checker (WG-6480).  Expands a seed with a decoder under the sandbox (network off, 8 GB cap, wall limit, read
# grant on the seed only, write grant on a fresh output directory; decoys stand at the old paths and are not granted),
# then, with the honest tools: commits the expansion to a store and compares the snapshot id, compares the files
# by `git hash-object` with the reference tree, and charges the decoder: xz of the diff of the decoder sources
# against the pinned commit.  Prints one line per check and the seed size with the charge.
#
# seed-check.sh LABEL DECODER-EXE "DECODER ARGS (after the exe; {SEED} {OUT} are substituted)" SEEDFILE REFTREE REFSNAPSHOT PIN WALLMS [DIFFPATHS]
set -u
cd "$(dirname "$0")/../../../.."
label="$1"; dec="$2"; dargs="$3"; seed="$4"; ref="$5"; refsnap="$6"; pin="$7"; wall="$8"; diffpaths="${9:-plugins/nyn/syntax/NynSyntax plugins/nyn/syntax/NynSyntaxMain.lean}"
W="$(pwd -W)"
out="$W/out/check/$label"; mkdir -p "$out/files" "$out/store"
sd="$(dirname "$seed")"; sf="$W/${seed#$W/}"; [ -f "$seed" ] && sf="$(cd "$sd" && pwd -W)/$(basename "$seed")"
args="${dargs//\{SEED\}/$sf}"; args="${args//\{OUT\}/$out/files}"
echo "== $label"
t0=$(date +%s)
NOEMA_WALL_MS="$wall" plugins/nyn/syntax/scripts/sbx-exe.sh "$dec" --ro "$sd" ${EXTRA_RO:+--ro "$EXTRA_RO"} --rw "$out/files" -- $args > "$out/decode.log" 2>&1
code=$?
t1=$(date +%s)
tail -2 "$out/decode.log" | sed 's/^/  decoder: /'
echo "  decoder exit $code, wall $((t1 - t0)) s"
n=$(find "$out/files" -type f | wc -l)
echo "  files written: $n"
if [ "$n" -gt 0 ]; then
  NOEMA_WALL_MS=1800000 plugins/nyn/syntax/scripts/sbx-exe.sh .lake/build/bin/noema-nyn-syntax.exe --ro "$out/files" --rw "$out/store" -- commit --base "$out/files" --db "$out/store/s.db" > "$out/commit.log" 2>&1
  snap=$(grep "^snapshot " "$out/commit.log" | cut -d' ' -f2)
  [ "$snap" = "$refsnap" ] && echo "  snapshot id: $snap  == reference" || echo "  snapshot id: ${snap:-none}  DIFFERS from reference $refsnap"
  # git hash-object of every reference file, on both trees
  cp "${LIST:-out/lists/files.txt}" "$out/list.txt"
  (cd "$ref" && xargs git hash-object < "$out/list.txt") > "$out/ref.hashes" 2>/dev/null
  (cd "$out/files" && xargs git hash-object < "$out/list.txt") > "$out/out.hashes" 2>/dev/null
  tot=$(wc -l < "$out/ref.hashes"); same=$(paste -d' ' "$out/ref.hashes" "$out/out.hashes" | awk '$1==$2' | wc -l)
  echo "  git hash-object: $same of $tot reference files identical"
fi
# the decoder charge
git add -N plugins/nyn/syntax 2>/dev/null
git diff "$pin" -- $diffpaths > "$out/decoder.diff"
sz=$(stat -c %s "$out/decoder.diff")
XB='C:\Program Files\Git\mingw64\bin'
cp "$out/decoder.diff" "$out/files.diff.copy"
.lake/build/bin/noema-sandbox-demo.exe "$XB\xz.exe" --stage "$XB\liblzma-5.dll" --stage "$XB\libgcc_s_seh-1.dll" --stage "$XB\libwinpthread-1.dll" \
  --grant-w "$out" --mem 8000000000 --cpu 1200000 --wall 1200000 -- -9e -k -f "$out/decoder.diff" > /dev/null 2>&1
xzsz=$(stat -c %s "$out/decoder.diff.xz" 2>/dev/null || echo 0)
echo "  decoder diff vs $pin: $sz bytes, xz $xzsz bytes"
echo "  seed $(stat -c %s "$seed" 2>/dev/null || echo 0) bytes + decoder charge $xzsz = $(( $(stat -c %s "$seed" 2>/dev/null || echo 0) + xzsz )) bytes"
