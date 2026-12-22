#!/usr/bin/env bash
# WG-7336. Compare identity, method effects and abrupt completions with fresh emit.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?pass a new output directory}"
fixture=plugins/typescript/adversarial/weak-collections
export PROJECT="$fixture" CASES="$fixture/cases.tsv" NODEREC="$fixture/node.tsv"
bash scripts/ts-coverage.sh "$out"
test ! -s "$out/tsc.txt"
diff -u <(tr -d '\r' < "$NODEREC") "$out/web.node.fresh.tsv"
if grep -E '^(UNTYPED |ENTRY-BLOCKED |HOST-RELATIVE )' "$out/js-census.txt"; then
  echo 'Expected typechecked, native weak collection operations' >&2
  exit 1
fi
grep -F 'REFUSED src/weak.ts:fromEntries js.refused.weak-collection-source at ' "$out/js-census.txt"
dir=$(cygpath -m "$(realpath "$out")")
src=$(cygpath -m "$(realpath "$fixture")")
bash plugins/syntax/scripts/sandboxed.sh noema-ts --ro "$out" --ro "$fixture" -- \
  js-observe "$dir/web.tsx1" "$src" "$src/misuse.tsv" > "$out/misuse.jsonl"
python - "$out/misuse.jsonl" <<'PY'
import json,sys
from pathlib import Path
lines=Path(sys.argv[1]).read_text().splitlines()
rows=[json.loads(s) for s in lines if s.startswith('{')]
if not any(s.startswith('EXIT 0 timedOut=false mem=false cpu=false ') for s in lines) or [
        (r['id'],r['outcome']) for r in rows] != [('brand','fail:js.refused.collection-dispatch')]:
    raise SystemExit(f'Weak receiver brand check failed: {lines}')
PY
echo 'Verified weak collection identity, key guards, source refusal and dynamic dispatch'
