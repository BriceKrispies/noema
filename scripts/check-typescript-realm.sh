#!/usr/bin/env bash
# WG-7330. Require both fresh emit and native evaluation, including the
# entire request trace and the effects of an abrupt global binding read.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?pass a new output directory}"
export PROJECT=plugins/typescript/adversarial/realm
export CASES="$PROJECT/cases.tsv"
export NODEREC="$PROJECT/node.tsv"
bash scripts/ts-coverage.sh "$out"
diff -u <(tr -d '\r' < "$NODEREC") "$out/web.node.fresh.tsv"
test ! -s "$out/tsc.txt"
! grep -qE '^(UNTYPED |ENTRY-BLOCKED )' "$out/js-census.txt" || exit 1
grep -Fx 'TRANSLATED src/own.ts:own' "$out/js-census.txt"
grep -Fx 'HOST-RELATIVE src/reads.ts:same' "$out/js-census.txt"
grep -Fx 'HOST-RELATIVE src/capture.ts:snapshot#cell' "$out/js-census.txt"
grep -Fx 'TRANSLATED src/bindings.ts:shadow' "$out/js-census.txt"
grep -F 'REFUSED src/bindings.ts:library js.refused.free-identifier ' "$out/js-census.txt"
for name in bracket write catchSet invoke changed; do
  grep -Fx "HOST-RELATIVE src/bindings.ts:$name" "$out/js-census.txt"
done
if grep -F 'GLOBAL var 0054007900700065004f006e006c0079' "$out/host-boundary.txt"; then exit 1; fi
