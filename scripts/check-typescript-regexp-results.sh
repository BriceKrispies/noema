#!/usr/bin/env bash
# WG-7335, WG-7341. Check result objects, mutable dispatch and unsupported patterns.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?pass a new output directory}"
mkdir "$out"
fixture=plugins/typescript/adversarial/regexp-results
export PROJECT="$fixture" CASES="$fixture/cases.tsv" NODEREC="$fixture/node.tsv"
bash scripts/ts-coverage.sh "$out/standard"
test ! -s "$out/standard/tsc.txt"
diff -u <(tr -d '\r' < "$NODEREC") "$out/standard/web.node.fresh.tsv"
grep -Fx 'AGREE 19 of 19 cases; disagreements 0' "$out/standard/agree.txt"
census="$out/standard/js-census.txt"
if grep -E '^(UNTYPED |ENTRY-BLOCKED |HOST-RELATIVE )' "$census"; then
  echo "Expected a fully native entry and typechecked definitions" >&2
  exit 1
fi
grep -F 'REFUSED src/results.ts:named js.refused.regexp-named-result ' "$census"
grep -F 'REFUSED src/results.ts:insensitive js.refused.regexp-flag-i ' "$census"
for f in escapes escapedState impostor; do
  grep -Fx "TRANSLATED src/results.ts:$f" "$census"
done

# Verify the callback trace as well as the results. The last invocation must
# observe the original receiver. Restore even if the callback throws.
export PROJECT="$out/changed-src"
mkdir -p "$PROJECT/src"
cp "$fixture/tsconfig.json" "$PROJECT/"
cat > "$PROJECT/src/changed.ts" <<'TS'
export function sentinel() { return 1; }
export function read(s: string) { return /a/.exec(s); }
export function match(s: string) { return s.match(/a/); }
export function patch() {
  const previous = RegExp.prototype.exec;
  const state = {trace: ""};
  const last = /a/g;
  let changed = false;
  try {
    RegExp.prototype.exec = function(this: RegExp, input: string) {
      state.trace = state.trace + input;
      if (this === last) this.lastIndex = 7;
      return null;
    };
    changed = read("a") === null && match("ba") === null && last.exec("aa") === null &&
      state.trace === "abaaa" && last.lastIndex === 7;
  } finally {
    RegExp.prototype.exec = previous;
  }
  return changed && read("a") !== null && match("ba") !== null;
}
TS
export CASES="$PROJECT/cases.tsv" NODEREC="$PROJECT/node.tsv"
printf 'sentinel\tsrc/changed.ts:sentinel\n' > "$CASES"
printf 'patch\tsrc/changed.ts:patch\n' > "$PROJECT/patch.tsv"
cat "$PROJECT/patch.tsv" >> "$CASES"
printf 'sentinel\tnum:3ff0000000000000\npatch\tbool:1\n' > "$NODEREC"
bash scripts/ts-coverage.sh "$out/changed"
test ! -s "$out/changed/tsc.txt"
diff -u <(tr -d '\r' < "$NODEREC") "$out/changed/web.node.fresh.tsv"
grep -Fx 'AGREE 2 of 2 cases; disagreements 0' "$out/changed/agree.txt"
if grep -E '^(UNTYPED |ENTRY-BLOCKED |HOST-RELATIVE |REFUSED )' "$out/changed/js-census.txt"; then exit 1; fi
for f in read match patch; do
  grep -Fx "TRANSLATED src/changed.ts:$f" "$out/changed/js-census.txt"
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
