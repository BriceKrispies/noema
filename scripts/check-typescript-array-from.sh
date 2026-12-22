#!/usr/bin/env bash
# WG-7338. Compare intrinsic iterable consumption with fresh emit.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?pass a new output directory}"
fixture=plugins/typescript/adversarial/array-from
export PROJECT="$fixture" CASES="$fixture/cases.tsv" NODEREC="$fixture/node.tsv"
bash scripts/ts-coverage.sh "$out"
test ! -s "$out/tsc.txt"
diff -u <(tr -d '\r' < "$NODEREC") "$out/web.node.fresh.tsv"
if grep -E '^(UNTYPED |ENTRY-BLOCKED [0-9]+ src/from.ts$|HOST-RELATIVE )' "$out/js-census.txt"; then
  echo 'Expected typechecked, native iterable operations' >&2
  exit 1
fi
grep -F 'REFUSED src/from.ts:mapped js.refused.array-from-arguments at ' "$out/js-census.txt"
grep -F 'REFUSED src/from.ts:arrayLike js.refused.array-from-source at ' "$out/js-census.txt"
grep -F 'REFUSED src/replaced.ts:copy js.refused.array-from-intrinsic at ' "$out/js-census.txt"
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
        (r['id'],r['outcome']) for r in rows] != [('forged','fail:js.refused.pattern-iterator'), ('ownIterator','fail:js.refused.pattern-iterator'), ('swappedPrototype','fail:js.refused.pattern-iterator')]:
    raise SystemExit(f'Iterable receiver check failed: {lines}')
PY
dest=$(cygpath -m "$(realpath "$out/webdist")")
cat > "$out/webdist/control.mjs" <<'JS'
import {replace,copy} from "./replaced.js";
import {forged,ownIterator,swappedPrototype,mapped,arrayLike} from "./from.js";
if (copy() !== 1 || replace() !== 99 || copy() !== 1 ||
    forged() !== 8 || ownIterator() !== 9 || swappedPrototype() !== 8 || mapped()[0] !== 2 || arrayLike().join("") !== "ab")
  throw Error("unexpected reference behavior");
JS
.lake/build/bin/noema-sandbox-demo.exe 'C:\Program Files\nodejs\node.exe' \
  --grant-r "$dest" --mem 4000000000 --cpu 30000 --wall 45000 -- \
  --preserve-symlinks --preserve-symlinks-main "$dest/control.mjs" > "$out/control.log"
grep -q '^EXIT 0 timedOut=false mem=false cpu=false ' "$out/control.log"
echo 'Verified fresh Array.from results, insertion order, Unicode and iterator controls'
