#!/usr/bin/env bash
# Compare actual ESM helper imports with Noema's provider checks and reflection
# requests. The TypeScript oracle generates its isolated package inside OUT.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${TSLIB:?set TSLIB to the pinned TypeScript lib directory}"
out="${1:?pass a new output directory}"
mkdir "$out"
project=plugins/typescript/adversarial/helpers
win() { cygpath -m "$(realpath "$1")"; }
root=$(win "$project")
dir=$(win "$out")
node_sbx() {
  .lake/build/bin/noema-sandbox-demo.exe 'C:\Program Files\nodejs\node.exe' --env TZ=UTC \
    --grant-r "$root" --grant-r "$TSLIB" --grant-w "$dir" \
    --grant-r "$(win plugins/typescript/export)" --grant-r "$(win runtime/telemetry)" \
    --grant-r "$(win runtime/compute)" --grant-r "$(win runtime/inputs)" \
    --mem 8000000000 --cpu 590000 --wall 300000 -- \
    --preserve-symlinks --preserve-symlinks-main "$@" | tr -d '\r'
}
node_sbx "$(win plugins/typescript/export/tsexport.cjs)" --tslib "$TSLIB" \
  --project "$root/tsconfig.json" --out "$dir/helpers.tsx1" > "$out/export.log"
node_sbx "$root/oracle.cjs" "$TSLIB" "$dir" > "$out/oracle.log"
NOEMA_WALL_MS=590000 bash plugins/syntax/scripts/sandboxed.sh noema-ts --ro "$project" --ro "$out" -- \
  js-observe "$dir/helpers.tsx1" "$root" "$dir/cases.tsv" | tr -d '\r' > "$out/observed.jsonl"
python - "$out" <<'PY'
import json, sys
from pathlib import Path
out = Path(sys.argv[1])
for file in ('export.log', 'oracle.log', 'observed.jsonl'):
    lines = (out/file).read_text(encoding='utf8').splitlines()
    if not any(s.startswith('EXIT 0 timedOut=false mem=false cpu=false ') for s in lines):
        raise SystemExit(f'Sandbox failure in {file}')
observed = [json.loads(line) for line in lines if line.startswith('{')]
expected = json.loads((out/'expected.json').read_text(encoding='utf8'))
if len(expected) != 8 or observed != expected:
    raise SystemExit(f'Imported helper disagreement\nexpected={expected}\nactual={observed}')
print('Imported helper agreement passed for four entries and four provider controls')
PY
