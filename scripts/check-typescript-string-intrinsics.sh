#!/usr/bin/env bash
# WG-7332. Require fresh compiler/Node observations and native agreement.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$1"
mkdir "$out"
fixture=plugins/typescript/adversarial/string-intrinsics
node plugins/typescript/agreement/unicode-case.mjs
export PROJECT="$fixture" CASES="$fixture/cases.tsv" NODEREC="$fixture/node.tsv"
bash scripts/ts-coverage.sh "$out/standard"
dir=$(cygpath -m "$(realpath "$out/standard")")
src=$(cygpath -m "$(realpath "$fixture")")
test ! -s "$out/standard/tsc.txt"
diff -u <(tr -d '\r' < "$NODEREC") "$out/standard/web.node.fresh.tsv"
grep -q '^REFUSED src/strings.ts:impostor js.refused.method-to-lower-case ' "$out/standard/js-census.txt"
bash plugins/syntax/scripts/sandboxed.sh noema-ts --ro "$out/standard" --ro "$fixture" -- \
  js-observe "$dir/web.tsx1" "$src" "$src/misuse.tsv" > "$out/misuse.jsonl"
python - "$out/misuse.jsonl" <<'PY'
import json,sys
from pathlib import Path
lines = Path(sys.argv[1]).read_text().splitlines()
rows = [json.loads(s) for s in lines if s.startswith("{")]
if (not any(s.startswith("EXIT 0 timedOut=false mem=false cpu=false ") for s in lines)
        or [r["id"] for r in rows] != ["number","record","coercion"]
        or any(r["outcome"] != "fail:js.refused.shape-mismatch" for r in rows)):
    raise SystemExit(f"Invalid primitive tag checks: {lines}")
PY

# Check each way of obtaining the prototype independently.
# Mutation must affect actual JS and must prevent the intrinsic translation.
for kind in ambient reflective dynamic; do
  export PROJECT="$out/$kind-src"
  mkdir -p "$PROJECT/src"
  cp "$fixture/tsconfig.json" "$PROJECT/"
  if [ "$kind" = ambient ]; then
    cp "$fixture/override.ts" "$PROJECT/src/override.ts"
  elif [ "$kind" = reflective ]; then
    sed 's/const prototype = String.prototype;/const prototype = Object.getPrototypeOf("" as unknown as number);/' \
      "$fixture/override.ts" > "$PROJECT/src/override.ts"
  else
    sed -e 's/const prototype = String.prototype;/const k: any = "__proto__"; const prototype = ("" as any)[k]; const m: any = "toLowerCase";/' \
      -e 's/prototype\.toLowerCase/prototype[m]/g' "$fixture/override.ts" > "$PROJECT/src/override.ts"
  fi
  export CASES="$PROJECT/sentinel.tsv" NODEREC="$PROJECT/node.tsv"
  printf 'sentinel\tsrc/override.ts:sentinel\n' > "$CASES"
  printf 'sentinel\tnum:3ff0000000000000\n' > "$NODEREC"
  printf 'patch\tsrc/override.ts:patch\n' > "$PROJECT/patch.tsv"
  bash scripts/ts-coverage.sh "$out/$kind"
  test ! -s "$out/$kind/tsc.txt"
  grep -q '^REFUSED src/override.ts:read js.refused.string-prototype ' "$out/$kind/js-census.txt"
  dest=$(cygpath -m "$(realpath "$out/$kind")")
  cases=$(cygpath -m "$(realpath "$PROJECT/patch.tsv")")
  tools=$(cygpath -m "$(realpath plugins/typescript/agreement)")
  .lake/build/bin/noema-sandbox-demo.exe 'C:\Program Files\nodejs\node.exe' \
    --grant-r "$tools" --grant-r "${cases%/*}" --grant-r "$dest" --mem 8000000000 --cpu 30000 --wall 45000 -- \
    --preserve-symlinks --preserve-symlinks-main "$tools/driver.mjs" call "$dest/webdist-inst" \
    "$cases" "$dest/host-boundary.txt" > "$out/$kind-oracle.log"
  grep -q '^EXIT 0 timedOut=false mem=false cpu=false ' "$out/$kind-oracle.log"
  diff -u <(printf 'patch\tstr:006f0076006500720072006900640065\n') \
    <(tr -d '\r' < "$out/$kind-oracle.log" | grep -v '^EXIT')
done
echo 'Verified string primitive dispatch, guarded receivers and three prototype mutation paths'
