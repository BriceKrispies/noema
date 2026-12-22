#!/usr/bin/env bash
# WG-7335. Check fresh RegExp result objects and reject mutable or custom dispatch.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?pass a new output directory}"
mkdir "$out"
fixture=plugins/typescript/adversarial/regexp-results
export PROJECT="$fixture" CASES="$fixture/cases.tsv" NODEREC="$fixture/node.tsv"
bash scripts/ts-coverage.sh "$out/standard"
test ! -s "$out/standard/tsc.txt"
diff -u <(tr -d '\r' < "$NODEREC") "$out/standard/web.node.fresh.tsv"
grep -F 'AGREE 17 of 17 cases; disagreements 0' "$out/standard/agree.txt"
census="$out/standard/js-census.txt"
if grep -E '^(UNTYPED |ENTRY-BLOCKED |HOST-RELATIVE )' "$census"; then
  echo "Expected a fully native entry and typechecked definitions" >&2
  exit 1
fi
grep -F 'REFUSED src/results.ts:named js.refused.regexp-named-result ' "$census"
grep -F 'REFUSED src/results.ts:insensitive js.refused.regexp-flag-i ' "$census"
grep -F 'REFUSED src/results.ts:escapes js.refused.' "$census"
grep -F 'REFUSED src/results.ts:impostor js.refused.' "$census"

# A separate project so the deliberate replacement cannot spoil the positive control.
export PROJECT="$out/changed-src"
mkdir -p "$PROJECT/src"
cp "$fixture/tsconfig.json" "$PROJECT/"
cat > "$PROJECT/src/changed.ts" <<'TS'
export function sentinel() { return 1; }
export function read(s: string) { return /a/.exec(s); }
export function match(s: string) { return s.match(/a/); }
export function patch() {
  const previous = RegExp.prototype.exec;
  RegExp.prototype.exec = () => null;
  const changed = read("a") === null && match("a") === null;
  RegExp.prototype.exec = previous;
  return changed;
}
TS
export CASES="$PROJECT/sentinel.tsv" NODEREC="$PROJECT/node.tsv"
printf 'sentinel\tsrc/changed.ts:sentinel\n' > "$CASES"
printf 'sentinel\tnum:3ff0000000000000\n' > "$NODEREC"
printf 'patch\tsrc/changed.ts:patch\n' > "$PROJECT/patch.tsv"
bash scripts/ts-coverage.sh "$out/changed"
test ! -s "$out/changed/tsc.txt"
for f in read match; do
  grep -F "REFUSED src/changed.ts:$f js.refused.regexp-prototype " "$out/changed/js-census.txt"
done
dest=$(cygpath -m "$(realpath "$out/changed")")
src=$(cygpath -m "$(realpath "$PROJECT")")
tools=$(cygpath -m "$(realpath plugins/typescript/agreement)")
.lake/build/bin/noema-sandbox-demo.exe 'C:\Program Files\nodejs\node.exe' \
  --grant-r "$tools" --grant-r "$src" --grant-r "$dest" --mem 8000000000 --cpu 30000 --wall 45000 -- \
  --preserve-symlinks --preserve-symlinks-main "$tools/driver.mjs" call "$dest/webdist-inst" \
  "$src/patch.tsv" "$dest/host-boundary.txt" > "$out/changed-oracle.log"
grep -q '^EXIT 0 timedOut=false mem=false cpu=false ' "$out/changed-oracle.log"
diff -u <(printf 'patch\tbool:1\n') <(tr -d '\r' < "$out/changed-oracle.log" | grep -v '^EXIT')
echo 'Verified fresh regexp results, unsupported patterns and altered dispatch'
