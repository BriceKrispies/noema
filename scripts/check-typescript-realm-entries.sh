#!/usr/bin/env bash
# WG-7334. One checked program, independent entry closures and a shared leaf.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?pass a new output directory}"
export PROJECT=plugins/typescript/adversarial/realm-entries
export CASES="$PROJECT/cases.tsv"
export NODEREC="$PROJECT/node.tsv"
bash scripts/ts-coverage.sh "$out"
test ! -s "$out/tsc.txt"
diff -u <(tr -d '\r' < "$NODEREC") "$out/web.node.fresh.tsv"
census="$out/js-census.txt"
for name in folded lower own; do grep -Fx "TRANSLATED src/safe.ts:$name" "$census"; done
for key in sibling.ts:lower sibling.ts:captured#cell cycle.ts:lower dynamic.ts:lower; do
  grep -F "REFUSED src/$key js.refused.string-prototype " "$census"
done
for key in sibling.ts:own escape.ts:own; do
  grep -Fx "TRANSLATED src/$key" "$census"
  grep -E "^DISPATCH [0-9]+ realm-binding src/$key$" "$census"
done
if grep -Eq '^(UNTYPED |ENTRY-BLOCKED [0-9]+ src/safe.ts$)' "$census"; then exit 1; fi

# The emitted sibling must actually observe the writer's change. Use a
# separate process so the patched intrinsics cannot affect another case.
dest=$(cygpath -m "$(realpath "$out/webdist")")
cat > "$out/webdist/control.mjs" <<'JS'
import {lower, own, captured, restore} from './entry.js';
import {lower as cycle} from './cycle.js';
try {
  if (lower("A") !== "patched" || cycle("A") !== "patched" || captured !== "patched" || own()) {
    throw Error("missing observable mutation");
  }
} finally { restore(); }
if (lower("A") !== "a" || !own() || captured !== "patched") throw Error("wrong restoration or initialization order");
JS
.lake/build/bin/noema-sandbox-demo.exe 'C:\Program Files\nodejs\node.exe' \
  --grant-r "$dest" --mem 4000000000 --cpu 30000 --wall 45000 -- \
  --preserve-symlinks --preserve-symlinks-main "$dest/control.mjs" > "$out/realm-oracle.log"
grep -q '^EXIT 0 timedOut=false mem=false cpu=false ' "$out/realm-oracle.log"
echo 'Verified independent entries, shared leaves, cycles, initializer order, dynamic loads and host escapes'
