#!/usr/bin/env bash
# The C# parity gate (NM-33): one command that checks every capability of docs/design/csharp-parity.md against its
# expected rows and fails on any drift.
#
#   scripts/csharp-parity.sh [OUT] [--exports DIR] [--head-depot FILE] [--no-impact]
#
# OUT (default out/csharp-parity, replaced) is a folder below the repository.
#   1. the scenario files are valid, and every dotnet scenario has an oracle covering each expected fact
#      (corpus/tools/check_scenarios.py)
#   2. the fixture store (scripts/csharp-fixture-store.sh, committed derive) and `derive --check`: every rule fixture
#   3. load health: `noema-csharp check` of both exports, with no unloaded project, load problem or diagnostic
#   4. the scenario oracles: each query of corpus/scenarios/dotnet-*.json gives its frozen rows on that store
#   5. change impact on two stores (scripts/csharp-impact.sh) against rules/common/impact.expected
#   6. the capability checklist (scripts/csharp-parity.json): implemented, partial with its named gaps, or missing
# Without --exports, step 2 runs the sandboxed exports, the model oracle and the agreement cases (run-export.py) on
# the pinned SDK; with it, DIR holds export.nsem, export-depot.nsem and export-model.tsv of an earlier run.
# --head-depot FILE reuses a head Depot export for step 5; --no-impact skips step 5 (reported, and the gate fails).
set -uo pipefail
cd "$(dirname "$0")/.."
OUT=out/csharp-parity
case "${1:-}" in --*|"") ;; *) OUT="$1"; shift ;; esac
EXPORTS=(); HEAD=(); IMPACT=1
while [ $# -gt 0 ]; do
  case "$1" in
    --exports) EXPORTS=(--exports "$2"); shift 2 ;;
    --head-depot) HEAD=(--head-depot "$2"); shift 2 ;;
    --no-impact) IMPACT=0; shift ;;
    *) echo "usage: $0 [OUT] [--exports DIR] [--head-depot FILE] [--no-impact]" >&2; exit 2 ;;
  esac
done
case "$OUT" in out/*) ;; *) echo "csharp-parity: OUT must be below out/" >&2; exit 2 ;; esac
rm -rf "$OUT"; mkdir -p "$OUT"
S=plugins/syntax/scripts/sandboxed.sh
PY="${PYTHON:-uv run --no-project python}"
FAIL=()
step() { echo; echo "==== $1"; }

step "1. scenarios"
$PY corpus/tools/check_scenarios.py > "$OUT/scenarios.txt" 2>&1 || FAIL+=("scenarios")
tail -1 "$OUT/scenarios.txt"

step "2. fixture store and rule fixtures"
if ! bash scripts/csharp-fixture-store.sh "$OUT/store" "${EXPORTS[@]}" > "$OUT/store.log" 2>&1; then
  tail -20 "$OUT/store.log"; echo "csharp-parity: the fixture store did not build" >&2; exit 1
fi
DB="$OUT/store/q/quarry.db"; DBD="$(cd "$OUT/store/q" && pwd)"; DBW="$(cygpath -w "$DBD/quarry.db")"
q() { bash "$S" noema-query --rw "$DBD" --ro rules --ro "$OUT" -- --db "$DBW" --repo quarry "$@" 2>&1 | { grep -v '^EXIT' || true; }; }
q derive --rules "$(cygpath -w "$PWD/rules")" --check > "$OUT/derive-check.txt"
grep -cE '^ok ' "$OUT/derive-check.txt" | sed 's/$/ rule files ok/'
if grep -qE '^(DRIFT|MISSING)' "$OUT/derive-check.txt" || ! grep -q '^ok ' "$OUT/derive-check.txt"; then
  grep -A8 -E '^(DRIFT|MISSING)' "$OUT/derive-check.txt" | head -60; FAIL+=("rule fixtures")
fi

step "3. load health"
for f in export.nsem export-depot.nsem; do
  bash "$S" noema-csharp --ro "$OUT/store/cs" -- check "$(cygpath -w "$(cd "$OUT/store/cs" && pwd)/$f")" > "$OUT/check-$f.txt" 2>&1
  bad="$(grep -P '^(unloaded|loadproblem|loaddiag)\t[1-9]|^(unloaded|loadproblem|loaddiag) |newer-compiler|^census: inconsistent' "$OUT/check-$f.txt" || true)"
  if [ -n "$bad" ] || ! grep -q '^round trip: identical' "$OUT/check-$f.txt"; then echo "$f: $bad"; FAIL+=("load health $f"); else echo "$f: loads clean"; fi
done

step "4. scenario oracles"
$PY corpus/tools/check_scenarios.py --emit-oracle "$OUT/oracle.dl"
q datalog "$(cygpath -w "$(cd "$OUT" && pwd)/oracle.dl")" > "$OUT/oracle.out"
$PY corpus/tools/check_scenarios.py --check-oracle "$OUT/oracle.out" "$OUT/oracle.dl" || FAIL+=("scenario oracles")

step "5. change impact"
if [ "$IMPACT" = 1 ]; then
  bash scripts/csharp-impact.sh "$OUT/impact" --base-db "$DB" --exports "$OUT/store/cs" "${HEAD[@]}" || FAIL+=("change impact")
else
  echo "skipped (--no-impact)"; FAIL+=("change impact (skipped)")
fi

step "6. capability checklist"
$PY corpus/tools/check_scenarios.py --checklist scripts/csharp-parity.json || FAIL+=("checklist")
if [ ${#EXPORTS[@]} -gt 0 ]; then
  echo "exports and agreement cases: taken from ${EXPORTS[1]} (run without --exports to re-run them on the pinned SDK)"
else
  echo "exports and agreement cases: run by run-export.py in step 2"
fi

echo
if [ ${#FAIL[@]} -gt 0 ]; then
  echo "C# parity gate: FAILED (${FAIL[*]})"; exit 1
fi
echo "C# parity gate: passed"
