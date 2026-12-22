#!/usr/bin/env bash
# WG-7330. Each escape gets a separate project, so one guard cannot mask
# a missing guard on another path. Execute the emitted JS in a fresh realm.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?pass a new output directory}"
fixture=plugins/typescript/adversarial/realm
mkdir "$out"
for mode in alias nested shorthand prototype indirect; do
  export PROJECT="$out/$mode-src"
  mkdir -p "$PROJECT/src"
  cp "$fixture/tsconfig.json" "$PROJECT/"
  case "$mode" in
    alias) expr='g.Object';;
    nested) expr='g.globalThis.Object';;
    shorthand) expr='({Object}).Object';;
    prototype) expr='Object.prototype.constructor as ObjectConstructor';;
    indirect) expr='({}).constructor as ObjectConstructor';;
  esac
  sed "s/const ctor = g.Object;/const ctor = $expr;/" "$fixture/replace.ts" > "$PROJECT/src/check.ts"
  export CASES="$PROJECT/sentinel.tsv" NODEREC="$PROJECT/node.tsv"
  printf 'sentinel\tsrc/check.ts:sentinel\n' > "$CASES"
  printf 'sentinel\tnum:3ff0000000000000\n' > "$NODEREC"
  bash scripts/ts-coverage.sh "$out/$mode"
  test ! -s "$out/$mode/tsc.txt"
  dest=$(cygpath -m "$(realpath "$out/$mode/webdist")")
  printf '%s\n' 'import {read,replace} from "./check.js"; if(read()!==true||replace()!==false||read()!==true) throw Error("unexpected intrinsic binding");' > "$out/$mode/webdist/control.mjs"
  .lake/build/bin/noema-sandbox-demo.exe 'C:\Program Files\nodejs\node.exe' \
    --grant-r "$dest" --mem 4000000000 --cpu 30000 --wall 45000 -- \
    --preserve-symlinks --preserve-symlinks-main "$dest/control.mjs" > "$out/$mode-oracle.log"
  grep -q '^EXIT 0 timedOut=false mem=false cpu=false ' "$out/$mode-oracle.log"
  grep -q '^REFUSED src/check.ts:read js.refused.object-intrinsic ' "$out/$mode/js-census.txt"
done
echo 'Verified five isolated constructor replacement controls'
