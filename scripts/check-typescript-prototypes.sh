#!/usr/bin/env bash
# WG-7331. Compare native object identities with freshly emitted TypeScript.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?pass a new output directory}"
export PROJECT=plugins/typescript/adversarial/prototypes
export CASES="$PROJECT/cases.tsv"
export NODEREC="$PROJECT/node.tsv"
bash scripts/ts-coverage.sh "$out"
test ! -s "$out/tsc.txt"
diff -u <(tr -d '\r' < "$NODEREC") "$out/web.node.fresh.tsv"
if grep -E '^(UNTYPED |ENTRY-BLOCKED |HOST-RELATIVE )' "$out/js-census.txt" ; then
  echo "Expected an entirely native, typechecked module" >&2
  exit 1
fi
grep -F 'REFUSED src/prototypes.ts:descriptorMap js.refused.property-descriptors at ' "$out/js-census.txt"
echo "Verified fresh identities, live prototype chains, primitive rejection and descriptor refusal"
