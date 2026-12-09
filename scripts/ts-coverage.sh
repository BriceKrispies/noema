#!/usr/bin/env bash
# One round of the TypeScript coverage loop on corpus/web: the scoreboard of what the ingestor still refuses.
#   TSLIB=<dir of the pinned typescript lib> scripts/ts-coverage.sh OUT [--record]
# OUT must not exist. Steps, every program under the sandbox (8 GB cap, wall limit):
#   1. the checker export of corpus/web (plugins/typescript/scripts/export-web.sh)
#   2. the TypeScript census (noema-ts census): node kinds by class, refusals by name
#   3. the JavaScript layer-3 census (noema-ts js-census): functions translated / refused, refusals by name
#   4. agreement: tsc build of corpus/web, Node on plugins/typescript/agreement/web.cases.tsv (fresh), then js-agree of
#      the translated definitions against that fresh Node output. --record copies the fresh Node output over the
#      recorded web.node.tsv (after cases were added); without it a difference from the recording is reported.
# Needs: lake build noemats noemasandboxdemo.
set -euo pipefail
cd "$(dirname "$0")/.."
[ $# -ge 1 ] && [ ! -e "$1" ] || { echo "usage: $0 OUT (not existing) [--record]" >&2; exit 2; }
OUT="$1"; RECORD="${2:-}"
: "${TSLIB:?set TSLIB to the directory holding the pinned typescript.js (plugins/typescript/pins.json)}"
mkdir -p "$OUT"
W="$(pwd -W)"; WO="$(cygpath -m "$(cd "$OUT" && pwd)")"
NODE='C:\Program Files\nodejs\node.exe'
S=plugins/syntax/scripts/sandboxed.sh
win() { cygpath -w "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
node_sbx() { .lake/build/bin/noema-sandbox-demo.exe "$NODE" "$@" 2>&1 | tr -d '\r' | { grep -v '^EXIT' || true; }; }
quiet() { tr -d '\r' | { grep -v '^EXIT' || true; }; }

bash plugins/typescript/scripts/export-web.sh "$OUT/web.tsx1" | quiet > "$OUT/export.txt"
bash $S noema-ts --ro "$OUT" --ro corpus -- census "$WO/web.tsx1" | quiet > "$OUT/census.txt"
bash $S noema-ts --ro "$OUT" --ro corpus --rw "$OUT" -- js-census "$WO/web.tsx1" "$W/corpus/web" "$WO/up.tsv" | quiet > "$OUT/js-census.txt"

mkdir -p "$OUT/webdist"
node_sbx --grant-r "$(win corpus)" --grant-r "$TSLIB" --grant-w "$(win "$OUT")" --mem 8000000000 --cpu 600000 --wall 300000 -- \
  --preserve-symlinks --preserve-symlinks-main "$TSLIB\\tsc.js" -p "$(win corpus/web/tsconfig.json)" --outDir "$(win "$OUT/webdist")" > /dev/null || true
echo '{"type":"module"}' > "$OUT/webdist/package.json"
node_sbx --grant-r "$(win "$OUT")" --grant-r "$(win plugins/typescript/agreement)" --grant-w "$(win "$OUT")" --env TZ=UTC --mem 8000000000 --cpu 600000 --wall 300000 -- \
  --preserve-symlinks --preserve-symlinks-main "$(win plugins/typescript/agreement/driver.mjs)" call "$(win "$OUT/webdist")" "$(win plugins/typescript/agreement/web.cases.tsv)" > "$OUT/web.node.fresh.tsv"
REC=plugins/typescript/agreement/web.node.tsv
if [ "$RECORD" = --record ]; then cp "$OUT/web.node.fresh.tsv" "$REC"; fi
if diff -q <(tr -d '\r' < "$REC") "$OUT/web.node.fresh.tsv" > /dev/null; then nodecmp="node fresh = recorded"; else nodecmp="node fresh DIFFERS from recorded (run with --record after adding cases)"; fi
bash $S noema-ts --ro "$OUT" --ro corpus/web --ro plugins/typescript/agreement -- js-agree "$WO/web.tsx1" "$W/corpus/web" \
  "$W/plugins/typescript/agreement/web.cases.tsv" "$WO/web.node.fresh.tsv" | quiet > "$OUT/agree.txt"

ts_ref=$(grep -c '^REFUSED' "$OUT/census.txt" || true)
ts_kinds=$(grep -c '^KIND .* refused ' "$OUT/census.txt" || true)
ts_mod=$(awk '$1=="KIND" && $4=="module" {s+=$3} END {print s+0}' "$OUT/census.txt")
js_head=$(grep '^CENSUS' "$OUT/js-census.txt" | sed 's/.* functions=/functions=/')
js_names=$(grep -c '^NAME ' "$OUT/js-census.txt" || true)
{
  echo "SCOREBOARD $(git rev-parse --short HEAD)"
  echo "  ts census: refused nodes $ts_ref, refused kinds $ts_kinds, module-class nodes $ts_mod"
  echo "  js census: $js_head, distinct refusal names (NAME) $js_names, STOP names $(grep -c '^STOP ' "$OUT/js-census.txt" || true)"
  echo "  agreement: $(tail -1 "$OUT/agree.txt")"
  echo "  $nodecmp"
} | tee "$OUT/scoreboard.txt"
