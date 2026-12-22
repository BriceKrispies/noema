#!/usr/bin/env bash
# WG-7327. Use the standard unit planner, the checked exporter, and an
# independent fresh ESM image with package scopes and an explicit import map.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$1"
mkdir "$out"
project=plugins/typescript/adversarial/runtime-units
win() { cygpath -w "$(realpath "$1")"; }
src=$(win "$project")
dest=$(win "$out")
tools=$(win plugins/typescript/export)
node_sbx() {
  .lake/build/bin/noema-sandbox-demo.exe 'C:\Program Files\nodejs\node.exe' \
    --grant-r "$src" --grant-r "$tools" --grant-r "$TSLIB" --grant-w "$dest" \
    --grant-r "$(win runtime/telemetry)" --grant-r "$(win runtime/compute)" --grant-r "$(win runtime/inputs)" \
    --mem 4000000000 --cpu 120000 --wall 120000 -- --preserve-symlinks --preserve-symlinks-main "$@" | tee "$out/node-result.txt"
  grep -q '^EXIT 0 timedOut=false mem=false cpu=false ' "$out/node-result.txt"
}
native() {
  bash plugins/syntax/scripts/sandboxed.sh noema-ts --ro "$out" --rw "$out" --ro "$project" -- "$@" | tr -d '\r'
}
git -C "$project" ls-files > "$out/tracked.txt"
node_sbx "$src\reference.cjs" "$TSLIB" "$dest\fresh"
exporter=("$tools\tsexport.cjs" --tslib "$TSLIB" --project "$src\tsconfig.json")
node_sbx "${exporter[@]}" --repo "$src" --tracked "$dest\tracked.txt" --units-out "$dest\units.tsv"
.lake/build/bin/noema.exe units plan "$dest\units.tsv" "$dest\plan.json" > "$out/plan.txt"
units=$(python -c "import sys,json; print(','.join(map(str,range(len(json.load(open(sys.argv[1]))['units'])))))" "$out/plan.json")
node_sbx "${exporter[@]}" --plan "$dest\plan.json" --unit "$units" --out-dir "$dest" --runtime-links --esm-import-map image-map.json --validate-reuse
node_sbx "$tools\link.cjs" "$dest" "$src" image-map.json
node_sbx "$src\challenge.cjs" "$dest"
id=$(python - "$out" <<'PY'
import json,sys
from pathlib import Path
out=Path(sys.argv[1])
p=json.loads((out/'runtime-links.json').read_text())
[consumer]=[row['index'] for row in p['admissions'] if any(r['file']=='src/client/live.ts' for r in row['edges'])]
print(consumer)
PY
)
view="$dest\candidate-$id.tsx1"
native roundtrip "$view" | tee "$out/roundtrip.log"
native census-both "$view" "$src" "$dest\linked.tsv" --validate-reuse > "$out/checked.log"
native js-agree "$view" "$src" "$src\cases.tsv" "$dest\fresh\node.tsv" | tee "$out/agree.log"
native js-observe "$view" "$src" "$src\refusals.tsv" > "$out/negative.jsonl"
python - "$out" "$project" <<'PY'
from pathlib import Path
import json,sys
out,project=map(Path,sys.argv[1:])
for name in ('negative.jsonl','agree.log','checked.log','roundtrip.log'):
    assert 'EXIT 0 timedOut=false mem=false cpu=false' in (out/name).read_text()
report=(out/'checked.log').read_text()
assert 'UNTYPED ' not in report and 'JS-CENSUS-OK ' in report
linked={s.split(' ',2)[2] for s in report.splitlines() if s.startswith('ENTRY-BLOCKED ')}
rows=[json.loads(l) for l in (out/'negative.jsonl').read_text().splitlines() if l.startswith('{')]
expected=[l.split('\t') for l in (project/'refusals.tsv').read_text().splitlines()]
assert [[r['id'],r['key']] for r in rows]==expected and len(rows)==5
for r in rows:
    assert r['key'].split(':')[0] in linked and 'module-evaluation-refused' in r['outcome'],r
print("Verified independent link failures",len(rows))
PY
