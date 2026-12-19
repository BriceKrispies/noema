#!/usr/bin/env bash
# The export must not depend on the order in which the checker has checked the files (WG-6772): export units of a finished
# ts-ingest output folder three times, with the files checked in plan order, in reverse order and with every file the program
# loads checked (the pipeline before the build-unit model), and require every export, refusal and retry file to be identical.
#   TSLIB=<dir of typescript lib> scripts/ts-order-check.sh PROJECT OUT UNITS [WORK]
# PROJECT is the directory ts-ingest ran on, OUT its output folder (plan.json, toolchain-u*.json, and the retry lists of the
# units before UNITS), UNITS a comma list of plan units. Each variant runs under the sandbox launcher with a 6 GB cap.
set -euo pipefail
cd "$(dirname "$0")/.."
[ $# -ge 3 ] || { echo "usage: $0 PROJECT OUT UNITS [WORK]" >&2; exit 2; }
: "${TSLIB:?set TSLIB}"
ROOT="$(git -C "$1" rev-parse --show-toplevel)"; PFX="$(git -C "$1" rev-parse --show-prefix)"; PFX="${PFX%/}"
PROJECT="$ROOT${PFX:+/$PFX}"; OUT="$(cd "$2" && pwd)"; UNITS="$3"; WORK="${4:-$OUT/order-check}"
NODE='C:\\Program Files\\nodejs\\node.exe'
w() { cygpath -w "$1"; }
TSL="$TSLIB"
[ -f "$OUT/toolchain-u${UNITS%%,*}.json" ] && TSL="$(sed -n 's/.*"tslib": *"\(.*\)",\?$/\1/p' "$OUT/toolchain-u${UNITS%%,*}.json" | sed 's/\\\\/\\/g')"
for v in plan reverse all; do
  mkdir -p "$WORK/$v"; cp "$OUT"/plan.json "$OUT"/toolchain-u*.json "$WORK/$v/"; cp "$OUT"/export-*.tsx1.retry.tsv "$WORK/$v/" 2>/dev/null || true
  flag=""; [ "$v" = reverse ] && flag="--check-reverse"; [ "$v" = all ] && flag="--check-all"
  NOEMA_WALL_MS=1800000 NOEMA_LAUNCHER_TELEMETRY="" .lake/build/bin/noema-sandbox-demo.exe 'C:\Program Files\nodejs\node.exe' \
    --grant-tree-r "$(w "$ROOT")" --grant-r "$(w "$PWD/plugins/typescript/export")" --grant-r "$(w "$PWD/runtime/telemetry")" --grant-r "$(w "$PWD/runtime/compute")" --grant-r "$(w "$PWD/runtime/inputs")" --grant-r "$TSL" --grant-w "$(w "$WORK/$v")" \
    --mem 6000000000 --cpu 1800000 --wall 1800000 -- --preserve-symlinks --preserve-symlinks-main \
    "$(w "$PWD/plugins/typescript/export/tsexport.cjs")" --tslib "$TSL" --project "$(w "$PROJECT/tsconfig.json")" \
    --plan "$(w "$WORK/$v/plan.json")" --unit "$UNITS" --out-dir "$(w "$WORK/$v")" --toolchain-dir "$(w "$WORK/$v")" $flag | tr -d '\r' | tee "$WORK/$v.log" | grep -a EXIT
  grep -aq "^EXIT 0 " "$WORK/$v.log" || { echo "variant $v failed (see $WORK/$v.log)"; exit 1; }
done
# The symbols, flags, nodes, diagnostics, refusals and retry lists must not depend on the order of the checks: a difference
# in any of them fails. The printed text of a type (the TYPE rows) still can: TypeScript fixes the property order of a
# normalised object-literal type when it first meets it, which depends on what was checked first. That is reported, not failed
# (design note, "The export does not depend on check order"; the canonical printed text is its own task).
bad=0
for f in "$WORK/plan"/export-*.tsx1 "$WORK/plan"/export-*.tsx1.refused.tsv "$WORK/plan"/export-*.tsx1.retry.tsv; do
  [ -e "$f" ] || continue; b="$(basename "$f")"
  for v in reverse all; do
    if [[ "$b" == *.tsx1 ]]; then
      cmp -s <(grep -av '^TYPE ' "$f") <(grep -av '^TYPE ' "$WORK/$v/$b") || { echo "DIFFERS ($v): $b (not only TYPE rows)"; bad=1; }
      cmp -s <(grep -a '^TYPE ' "$f") <(grep -a '^TYPE ' "$WORK/$v/$b") || echo "note ($v): $b differs in TYPE rows only: $(diff <(grep -a '^TYPE ' "$f") <(grep -a '^TYPE ' "$WORK/$v/$b") | grep -c '^<') type(s) print their properties in another order"
    else
      cmp -s "$f" "$WORK/$v/$b" || { echo "DIFFERS ($v): $b"; bad=1; }
    fi
  done
done
[ "$bad" = 0 ] && echo "order check: identical under all three check orders, apart from the printed type text noted above" || { echo "order check FAILED"; exit 1; }
