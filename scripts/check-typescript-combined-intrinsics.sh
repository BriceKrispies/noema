#!/usr/bin/env bash
# WG-7337. Challenge interference across the combined native operations.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?pass a new output directory}"
fixture=plugins/typescript/adversarial/combined-intrinsics
export PROJECT="$fixture" CASES="$fixture/cases.tsv" NODEREC="$fixture/node.tsv"
bash scripts/ts-coverage.sh "$out"
test ! -s "$out/tsc.txt"
diff -u <(tr -d '\r' < "$NODEREC") "$out/web.node.fresh.tsv"
grep -Fx 'AGREE 8 of 8 cases; disagreements 0' "$out/agree.txt"
census="$out/js-census.txt"
if grep -E '^(UNTYPED |ENTRY-BLOCKED [0-9]+ src/(composed|regexp)\.ts$)' "$census"; then exit 1; fi
grep -Fx 'TRANSLATED src/composed.ts:composed' "$census"
for f in replace test globalMatch split search substitute changed; do
  grep -Fx "TRANSLATED src/regexp.ts:$f" "$census"
done

# Independently probe the uninstrumented emit in an isolated process.
# Array.from retains its refusal. The forged type must agree without a host response.
dest=$(cygpath -m "$(realpath "$out/webdist")")
cat > "$out/webdist/control.mjs" <<'JS'
import * as a from "./barrel.js";
import * as b from "./reflected.js";
import * as rx from "./regexp.js";
import {forged} from "./forged.js";
const original = Array.from;
function checkArray(api, before, after) {
  if (api.read() !== before) throw Error("wrong initial Array.from");
  try {
    api.replace();
    if (api.read() !== after) throw Error("missed indirect Array.from replacement");
  } finally { Array.from = original; }
}
checkArray(a, 3, 42);
checkArray(b, 5, 73);
if (forged() !== false) throw Error("a type assertion changed the intrinsic");
const exec = RegExp.prototype.exec;
if (!rx.test() || rx.globalMatch() || rx.split() !== 2 || rx.search() !== 0 || rx.substitute() !== "b")
  throw Error("wrong initial matcher");
try {
  rx.replace();
  if (rx.test() || !rx.globalMatch() || rx.split() !== 1 || rx.search() !== -1 || rx.substitute() !== "a")
    throw Error("a method ignored the patched matcher");
} finally { RegExp.prototype.exec = exec; }
JS
.lake/build/bin/noema-sandbox-demo.exe 'C:\Program Files\nodejs\node.exe' \
  --grant-r "$dest" --mem 4000000000 --cpu 30000 --wall 45000 -- \
  --preserve-symlinks --preserve-symlinks-main "$dest/control.mjs" > "$out/control.log"
grep -q '^EXIT 0 timedOut=false mem=false cpu=false ' "$out/control.log"
# No ambient request can supply Object via a forged declaration.
grep -E '^(TRANSLATED|HOST-RELATIVE) src/forged.ts:forged$' "$census"
if grep -E '^DISPATCH [0-9]+ external src/forged.ts:forged$' "$census"; then exit 1; fi
for key in reader.ts:read reflected.ts:read; do
  grep -F "REFUSED src/$key js.refused." "$census"
done
echo 'Verified cross-feature identity, live RegExp dispatch and intrinsic identity controls'
