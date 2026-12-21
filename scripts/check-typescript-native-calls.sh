#!/usr/bin/env bash
# One checked program deliberately contains working and refused call targets,
# multiple module entries, cycles, and a separate importer with a refused effect.
# Compare each positive entry against a fresh TypeScript emit and Node module graph.
set -euo pipefail
cd "$(dirname "$0")/.."
root="${1:?pass a new output directory}"
mkdir "$root"
check_mode() {
  local mode="$1" out="$root/$1"
  export PROJECT=plugins/typescript/adversarial/native-calls
  if [ "$mode" = legacy ]; then PROJECT="$PROJECT/legacy"; fi
  export CASES="$PROJECT/cases.tsv"
  export NODEREC="$PROJECT/node.tsv"
  bash scripts/ts-coverage.sh "$out"
  winpath() { cygpath -m "$(realpath "$1")"; }
  dir=$(winpath "$out")
  src=$(winpath "$PROJECT")
  sbx() {
    bash plugins/syntax/scripts/sandboxed.sh noema-ts --ro "$out" --rw "$out" --ro "$PROJECT" -- "$@" | tr -d '\r'
  }
  sbx js-observe "$dir/web.tsx1" "$src" "$src/refusals.tsv" > "$out/negative.jsonl"
  sbx js-census "$dir/web.tsx1" "$src" "$dir/validated.tsv" --validate-reuse > "$out/validated.log"
  cmp "$out/up.tsv" "$out/validated.tsv"
  python - "$out" "$PROJECT" <<'PY'
import json, sys
from pathlib import Path
out, project = map(Path, sys.argv[1:])
def lines(path):
    return path.read_text(encoding='utf8').splitlines()
cases = [row.split('\t')[0] for row in lines(project/'cases.tsv')]
oracle = [row.split('\t')[0] for row in lines(out/'web.node.fresh.tsv')]
if lines(out/'web.node.fresh.tsv') != lines(project/'node.tsv'):
    raise SystemExit('TypeScript execution differs from the recorded observations')
if not cases or len(set(cases)) != len(cases) or cases != oracle:
    raise SystemExit('Incomplete TypeScript observations')
for report in ('validated.log', 'negative.jsonl'):
    if not any(s.startswith('EXIT 0 timedOut=false mem=false cpu=false ') for s in lines(out/report)):
        raise SystemExit(f'Sandbox failure in {report}')
if (lines(out/'tsc.txt') or any(s.startswith('UNTYPED ') for s in lines(out/'js-census.txt'))
        or not any(s.startswith('JS-CENSUS-OK ') for s in lines(out/'validated.log'))):
    raise SystemExit('Compiler or native validation failed')
observed = [json.loads(s) for s in lines(out/'negative.jsonl') if s.startswith('{')]
expected = [s.split('\t') for s in lines(project/'refusals.tsv')]
if [(r['id'],r['key']) for r in observed] != [tuple(row) for row in expected]:
    raise SystemExit('Missing refusal controls')
reasons = {'direct': 'callee-refused', 'dynamic': 'callee-refused', 'replacement': 'decorator-result',
           'poison': 'module-evaluation-refused', 'metadata': 'class-initializer'}
for row in observed:
    reason = 'js.refused.' + reasons[row['id']]
    if row.get('refusal') != reason and row['outcome'] != 'fail:' + reason:
        raise SystemExit(f'Expected {reason}, got {row}')
if project.name == 'legacy' and not any('#dec js.refused.decorator-metadata at ' in s for s in lines(out/'validated.log')):
    raise SystemExit('Missing metadata boundary')
summary = f'AGREE {len(cases)} of {len(cases)} cases; disagreements 0'
if summary not in lines(out/'agree.txt'):
    raise SystemExit((out/'agree.txt').read_text(encoding='utf8'))
print(summary, 'and',len(expected),'named refusals')
PY
}
check_mode standard
check_mode legacy
