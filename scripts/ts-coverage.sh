#!/usr/bin/env bash
# One round of the TypeScript coverage loop (corpus/web, or PROJECT): the scoreboard of what the ingestor still refuses.
#   TSLIB=<dir of the pinned typescript lib> scripts/ts-coverage.sh OUT [--record|--locked-realm]
# OUT must not exist. Steps, every program under the sandbox (8 GB cap, wall limit):
#   1. the checker export of the project (plugins/typescript/export/tsexport.cjs)
#   2. the TypeScript census (noema-ts census): node kinds by class, refusals by the layer-3 name
#   3. the JavaScript layer-3 census (noema-ts js-census): functions translated / refused, refusals by name, and the
#      evidence classes (exact, host-relative, refused, WG-6643)
#   4. the host boundary (noema-ts host-boundary): the host globals and host-module bindings the declarations give, from
#      which the driver generates its recording stub host (WG-6643)
#   5. agreement: tsc build of the project, Node on its CASES (fresh), then js-agree of
#      the translated definitions against that fresh Node output. --record copies the fresh Node output over the
#      recorded web.node.tsv (after cases were added); without it a difference from the recording is reported.
# Another project (an adversarial program, WG-6617): PROJECT=<dir with tsconfig.json, sources under src/>,
# CASES=<its cases .tsv>, NODEREC=<its recorded Node answers .tsv> (created by --record). Defaults: corpus/web and
# plugins/typescript/agreement/web.{cases,node}.tsv.
# Needs: lake build noemats noemasandboxdemo.
set -euo pipefail
cd "$(dirname "$0")/.."
[ $# -ge 1 ] && [ ! -e "$1" ] || { echo "usage: $0 OUT (not existing) [--record]" >&2; exit 2; }
OUT="$1"; RECORD="${2:-}"
: "${TSLIB:?set TSLIB to the directory holding the pinned typescript.js (plugins/typescript/pins.json)}"
mkdir -p "$OUT"
: > "$OUT/node.stderr"
FAILED=""
PROJECT="${PROJECT:-corpus/web}"
CASES="${CASES:-plugins/typescript/agreement/web.cases.tsv}"
REC="${NODEREC:-plugins/typescript/agreement/web.node.tsv}"
PROOT="$(dirname "$PROJECT")"
W="$(pwd -W)"; WO="$(cygpath -m "$(cd "$OUT" && pwd)")"
NODE='C:\Program Files\nodejs\node.exe'
S=plugins/syntax/scripts/sandboxed.sh
win() { cygpath -w "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
# Node's stderr goes to OUT/node.stderr, never into a recorded answer file (WG-6641)
# The oracle environment (WG-6651, D19): TZ=UTC and no inherited variables (the launcher's minimal environment: only
# LOCALAPPDATA and SystemRoot besides TZ). Intl is refused by name (`js.refused.locale`, TypeScriptPlugin.JsCensus).
ORACLE_ENV="TZ=UTC"
node_sbx() { .lake/build/bin/noema-sandbox-demo.exe "$NODE" --env "$ORACLE_ENV" "$@" 2>>"$OUT/node.stderr" | tr -d '\r' | { grep -v '^EXIT' || true; }; }
quiet() { tr -d '\r' | { grep -v '^EXIT' || true; }; }

WP="$(cygpath -m "$(cd "$PROJECT" && pwd)")"
node_sbx --grant-r "$(win "$PROJECT")" --grant-r "$(win plugins/typescript/export)" --grant-r "$(win runtime/telemetry)" --grant-r "$(win runtime/compute)" --grant-r "$(win runtime/inputs)" --grant-r "$TSLIB" --grant-w "$(win "$OUT")"   --mem 8000000000 --cpu 600000 --wall 300000 -- --preserve-symlinks --preserve-symlinks-main "$(win plugins/typescript/export/tsexport.cjs)"   --tslib "$TSLIB" --project "$(win "$PROJECT/tsconfig.json")" --out "$(win "$OUT/web.tsx1")" > "$OUT/export.txt"
bash $S noema-ts --ro "$OUT" --ro "$PROJECT" -- census "$WO/web.tsx1" "$WP" | quiet > "$OUT/census.txt"
bash $S noema-ts --ro "$OUT" --ro "$PROJECT" --rw "$OUT" -- js-census "$WO/web.tsx1" "$WP" "$WO/up.tsv" | quiet > "$OUT/js-census.txt"
bash $S noema-ts --ro "$OUT" --ro "$PROJECT" --rw "$OUT" -- host-boundary "$WO/web.tsx1" "$WP" "$WO/host-boundary.txt" | quiet > "$OUT/host-boundary.log"

mkdir -p "$OUT/webdist"
node_sbx --grant-r "$(win "$PROJECT")" --grant-r "$TSLIB" --grant-w "$(win "$OUT")" --mem 8000000000 --cpu 600000 --wall 300000 -- \
  --preserve-symlinks --preserve-symlinks-main "$TSLIB\\tsc.js" -p "$(win "$PROJECT/tsconfig.json")" --outDir "$(win "$OUT/webdist")" > "$OUT/tsc.txt" || true
echo '{"type":"module"}' > "$OUT/webdist/package.json"
# the instrumented copy (WG-6640): module-internal functions and classes exported, the import map resolved; in OUT only
node_sbx --grant-r "$(win "$OUT")" --grant-r "$(win plugins/typescript/agreement)" --grant-r "$WP" --grant-w "$(win "$OUT")" --mem 8000000000 --cpu 600000 --wall 300000 -- \
  --preserve-symlinks --preserve-symlinks-main "$(win plugins/typescript/agreement/driver.mjs)" instrument "$(win "$OUT/webdist")" "$(win "$OUT/webdist-inst")" "$(win "$PROJECT")" "$(win "$OUT/host-boundary.txt")" > "$OUT/instrument.txt"
call_err_before=$(wc -c < "$OUT/node.stderr")
node_sbx --grant-r "$(win "$OUT")" --grant-r "$(win plugins/typescript/agreement)" --grant-r "$(win "$(dirname "$CASES")")" --grant-r "$WP" --grant-w "$(win "$OUT")" --mem 8000000000 --cpu 600000 --wall 300000 -- \
  --disable-warning=MODULE_TYPELESS_PACKAGE_JSON --preserve-symlinks --preserve-symlinks-main "$(win plugins/typescript/agreement/driver.mjs)" call "$(win "$OUT/webdist-inst")" "$(win "$CASES")" "$(win "$OUT/host-boundary.txt")" > "$OUT/web.node.fresh.tsv"
if [ "$RECORD" = --locked-realm ]; then
  # Require the ordinary, unmodified Node oracle AND a separate process
  # enforcing the contract, with identical observations including effects.
  node_sbx --grant-r "$(win "$OUT")" --grant-r "$(win plugins/typescript/agreement)" --grant-r "$(win "$(dirname "$CASES")")" --grant-r "$WP" --grant-w "$(win "$OUT")" --mem 8000000000 --cpu 600000 --wall 300000 -- \
  --disable-warning=MODULE_TYPELESS_PACKAGE_JSON --preserve-symlinks --preserve-symlinks-main "$(win plugins/typescript/agreement/driver.mjs)" call "$(win "$OUT/webdist-inst")" "$(win "$CASES")" "$(win "$OUT/host-boundary.txt")" --locked-realm > "$OUT/locked.node.tsv"
  diff -u "$OUT/web.node.fresh.tsv" "$OUT/locked.node.tsv"
fi
# the recorded answers must be answer lines only: any stderr from the answer run fails this run
if [ "$(wc -c < "$OUT/node.stderr")" != "$call_err_before" ]; then
  echo "node wrote to stderr during the agreement call; see $OUT/node.stderr" >&2; FAILED=1
fi
if [ -f "$REC" ] && diff -q <(tr -d '\r' < "$REC") "$OUT/web.node.fresh.tsv" > /dev/null; then nodecmp="node fresh = recorded"; else nodecmp="node fresh DIFFERS from recorded (run with --record after adding cases)"; fi
if [ "$RECORD" = --locked-realm ]; then
  # Keep js-census strict. Only this separate execution consumes witnesses.
  # Derive expected logs independently from the ordinary Node observations.
  python - "$CASES" "$OUT" <<'PY'
from pathlib import Path
import sys
cases, out = map(Path, sys.argv[1:])
witness = "str:" + "noema.locked-intrinsics.v1".encode("utf-16-be").hex()
request = "[intrinsic,str:," + witness + "]"
ordinary = iter((out/"web.node.fresh.tsv").read_text(encoding="utf8").splitlines())
with (out/"guarded.tsv").open("w", encoding="utf8") as f, (out/"guarded.expected").open("w", encoding="utf8") as g:
    negative = None
    for line in cases.read_text(encoding="utf8").splitlines():
        fields = line.split("\t")
        row = next(ordinary).split("\t")
        if fields[0] != row[0]: raise ValueError("case order")
        if not fields[1].startswith("lib:"):
            for j in range(2, len(fields)):
                if fields[j].startswith("host:"):
                    fields[j] = "host:" + witness + "|" + fields[j][5:]
                    break
            else:
                fields.append("host:" + witness)
            row[2:] = [request + (";" + row[2] if len(row) == 3 else "")]
            if negative is None:
                negative = fields[:2]
        print(*fields, sep="\t", file=f)
        print(*row, sep="\t", file=g)
if next(ordinary,None) is not None or negative is None: raise ValueError("missing module evidence")
(out/"wrong.tsv").write_text("\t".join(negative+["host:undef"])+"\n",encoding="utf8")
(out/"wrong.expected").write_text(negative[0]+"\tfail:js.refused.intrinsic-provider\t"+request+"\n",encoding="utf8")
PY
  for proof in wrong guarded; do
    bash $S noema-ts --ro "$OUT" --ro "$PROJECT" -- js-agree "$WO/web.tsx1" "$WP" \
      "$WO/$proof.tsv" "$WO/$proof.expected" --locked-realm | quiet > "$OUT/$proof.txt"
  done
  grep -Fx "AGREE 1 of 1 cases; disagreements 0" "$OUT/wrong.txt"
  cp "$OUT/guarded.txt" "$OUT/agree.txt"
  grep '^CONDITIONAL ' "$OUT/agree.txt"
else
bash $S noema-ts --ro "$OUT" --ro "$PROJECT" --ro "$(dirname "$CASES")" -- js-agree "$WO/web.tsx1" "$WP" \
  "$(cygpath -m "$(cd "$(dirname "$CASES")" && pwd)")/$(basename "$CASES")" "$WO/web.node.fresh.tsv" | quiet > "$OUT/agree.txt"

fi
# js-agree is also a reporting command. Require one complete positive
# comparison per requested entry even when the command exits successfully.
case_count=$(awk 'NF && $1 !~ /^#/ {n++} END {print n+0}' "$CASES")
if [ "$case_count" -eq 0 ] || [ "$(tail -1 "$OUT/agree.txt")" != "AGREE $case_count of $case_count cases; disagreements 0" ] ||
   grep -q '^DISAGREE ' "$OUT/agree.txt"; then
  echo "incomplete or disagreeing native observations; see $OUT/agree.txt" >&2
  FAILED=1
fi

if [ "$RECORD" = --record ] && [ -z "$FAILED" ] && [ ! -s "$OUT/tsc.txt" ]; then
  cp "$OUT/web.node.fresh.tsv" "$REC"
  nodecmp="node fresh = recorded"
fi
ts_ref=$(grep -c '^REFUSED' "$OUT/census.txt" || true)
ts_kinds=$(awk '$1=="KIND" && $NF ~ /^refused=[1-9]/ {n++} END {print n+0}' "$OUT/census.txt")
ts_tr=$(awk '$1=="CLASS" && $2=="translated" {print $3}' "$OUT/census.txt")
js_head=$(grep '^CENSUS' "$OUT/js-census.txt" | sed 's/.* functions=/functions=/')
js_names=$(grep -c '^NAME ' "$OUT/js-census.txt" || true)
{
  echo "SCOREBOARD $(git rev-parse --short HEAD) $PROJECT"
  echo "  export: $(tail -1 "$OUT/export.txt"); tsc: $(grep -c 'error TS' "$OUT/tsc.txt" || true) errors"
  echo "  ts census: translated nodes $ts_tr, refused nodes $ts_ref, kinds with a refused node $ts_kinds"
  echo "  js census: $js_head, distinct refusal names (NAME) $js_names, STOP names $(grep -c '^STOP ' "$OUT/js-census.txt" || true)"
  echo "  evidence: $(grep '^EVIDENCE' "$OUT/js-census.txt" | sed 's/^EVIDENCE //'); host boundary: $(grep -c . "$OUT/host-boundary.txt" || true) entries"
  echo "  agreement: $(tail -1 "$OUT/agree.txt")"
  echo "  $nodecmp"
  echo "  node environment: $ORACLE_ENV (sandbox minimal environment: no inherited variables); Intl refused by name"
  echo "  node stderr: $(wc -l < "$OUT/node.stderr" | tr -d ' ') line(s) in $OUT/node.stderr"
} | tee "$OUT/scoreboard.txt"
[ -z "$FAILED" ] || exit 1
