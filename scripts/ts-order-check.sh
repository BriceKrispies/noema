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
PROJECT="$(cd "$1" && pwd)"; OUT="$(cd "$2" && pwd)"; UNITS="$3"; WORK="${4:-$OUT/order-check}"
ROOT="$(git -C "$PROJECT" rev-parse --show-toplevel)"
NODE='C:\\Program Files\\nodejs\\node.exe'
w() { cygpath -w "$1"; }
TSL="$TSLIB"
[ -f "$OUT/toolchain-u${UNITS%%,*}.json" ] && TSL="$(sed -n 's/.*"tslib": *"\(.*\)",\?$/\1/p' "$OUT/toolchain-u${UNITS%%,*}.json" | sed 's/\\\\/\\/g')"
for v in plan reverse all; do
  mkdir -p "$WORK/$v"; cp "$OUT"/plan.json "$OUT"/toolchain-u*.json "$WORK/$v/"; cp "$OUT"/export-*.tsx1.retry.tsv "$WORK/$v/" 2>/dev/null || true
  flag=""; [ "$v" = reverse ] && flag="--check-reverse"; [ "$v" = all ] && flag="--check-all"
  NOEMA_WALL_MS=1800000 NOEMA_LAUNCHER_TELEMETRY="" .lake/build/bin/noema-sandbox-demo.exe 'C:\Program Files\nodejs\node.exe' \
    --grant-tree-r "$(w "$ROOT")" --grant-r "$(w "$PWD/plugins/typescript/export")" --grant-r "$TSL" --grant-w "$(w "$WORK/$v")" \
    --mem 6000000000 --cpu 1800000 --wall 1800000 -- --preserve-symlinks --preserve-symlinks-main \
    "$(w "$PWD/plugins/typescript/export/tsexport.cjs")" --tslib "$TSL" --project "$(w "$PROJECT/tsconfig.json")" \
    --plan "$(w "$WORK/$v/plan.json")" --unit "$UNITS" --out-dir "$(w "$WORK/$v")" --toolchain-dir "$(w "$WORK/$v")" $flag | tr -d '\r' | grep -a EXIT
done
bad=0
for f in "$WORK/plan"/export-*.tsx1 "$WORK/plan"/export-*.tsx1.refused.tsv "$WORK/plan"/export-*.tsx1.retry.tsv; do
  [ -e "$f" ] || continue; b="$(basename "$f")"
  for v in reverse all; do cmp -s "$f" "$WORK/$v/$b" || { echo "DIFFERS ($v): $b"; bad=1; }; done
done
[ "$bad" = 0 ] && echo "order check: identical under all three check orders" || { echo "order check FAILED"; exit 1; }
