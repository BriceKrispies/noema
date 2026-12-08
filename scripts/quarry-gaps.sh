#!/usr/bin/env bash
# The Quarry gap report (WG-6553): query Noema's model of corpus/ against the real implementation, then store and print the report.
#
#   scripts/quarry-gaps.sh sweep   OUT     the fee rule over the contract's whole sweep, on every build and every copy
#   scripts/quarry-gaps.sh query   OUT     the queries of the store (file census, constructs, claims, numbers) and the layer-3 lists
#   scripts/quarry-gaps.sh agree   OUT     per-function agreement of every translated function with its recorded oracle
#   scripts/quarry-gaps.sh report  OUT     build the report rows from the three, commit them to the store, print the report
#   scripts/quarry-gaps.sh print   OUT     print the stored report (the store only)
#
# OUT holds the store inputs of scripts/quarry-store.sh (q/quarry.db, mir/*.nmrx, ts/web.tsx1, cs/export.nsem, facts/) and receives
# everything else.  Every program runs under the sandbox launcher (8 GB cap, wall limit); cargo, dotnet and the toolchain builds, which
# the AppContainer cannot be granted, run under scripts/capped.ps1 (a Job Object with the same 8 GB cap and a wall limit); at most 2 jobs.
# Inputs that other front ends record, not rebuilt here (named in the report with their provenance):
#   CS_LAYER3_EXPORT   the C# export with member signatures (default OUT/cs/export.nsem)
#   CS_OUTPUTS         the recorded .NET outputs of plugins/csharp/agreement/*.cases.tsv (`NAME.outputs.tsv`)
#   PY_BUNDLE          the Python export (`corpus.pyxb`) of plugins/python/scripts/query-facts.sh
#   ACCEPTANCE         the results.json of a tests/acceptance run of the real services (corpus/scripts/test.sh)
set -euo pipefail
cd "$(dirname "$0")/.."
STEP="${1:?step: sweep|query|agree|report|print}"; OUT="${2:?OUT}"
mkdir -p "$OUT/fee"
W="$(pwd -W)"; case "$OUT" in [A-Za-z]:*|/*) WO="$(cygpath -m "$OUT")";; *) WO="$W/$OUT";; esac
FEE="$OUT/fee"; WF="$WO/fee"
G=plugins/query/gaps
NODE='C:\Program Files\nodejs\node.exe'
TSLIB="${TSLIB:?TSLIB: the directory of the global typescript package's lib}"
win() { cygpath -w "$1"; }
sbx() { # exe args... : the sandbox launcher with the caller's grants
  bash scripts/rustmir-sandboxed.sh "$@" 2>&1 | tr -d '\r' | { grep -v '^EXIT' || true; }
}
pyrun() { # python under the sandbox with the staged runtime (plugins/python/scripts/make-runtime.ps1 builds out/pyrt)
  NOEMA_PY_STAGE='C:\python\DLLs\_sqlite3.pyd C:\python\DLLs\sqlite3.dll C:\python\DLLs\_ctypes.pyd C:\python\DLLs\libffi-7.dll C:\python\DLLs\_socket.pyd C:\python\DLLs\select.pyd C:\python\DLLs\_hashlib.pyd C:\python\DLLs\libcrypto-1_1.dll C:\python\DLLs\unicodedata.pyd' \
    bash plugins/python/scripts/pyrun.sh "$@" 2>&1 | tr -d '\r' | { grep -v '^EXIT' || true; }
}
node_sbx() { # node under the sandbox: grants as --grant-r/--grant-w pairs before `--`
  .lake/build/bin/noema-sandbox-demo.exe "$NODE" "$@" 2>&1 | tr -d '\r' | { grep -v '^EXIT' || true; }
}
capped() { powershell -NoProfile -File scripts/capped.ps1 "$@"; }

sweep() {
  python $G/fee/mkplan.py "$FEE"
  # 1. the builds: the cdylib and wasm32 of crates/fees, with a private target and 2 jobs
  CARGO_TARGET_DIR="$WF/target" CARGO_BUILD_JOBS=2 capped -WallSec 900 -Exe "$(cygpath -w "$(command -v cargo)")" -ArgLine "build --offline -p quarry-fees" -Dir "$W/corpus" | tail -2
  CARGO_TARGET_DIR="$WF/target" CARGO_BUILD_JOBS=2 capped -WallSec 900 -Exe "$(cygpath -w "$(command -v cargo)")" -ArgLine "build --offline -p quarry-fees --release --target wasm32-unknown-unknown" -Dir "$W/corpus" | tail -2
  # 2. the translated definition of quote on the reference machine (needs the std models)
  sbx noema-rust-translate --ro "$OUT/mir" --ro "$FEE" --ro plugins/rust/std -- --std "$W/plugins/rust/std" corpus-run "$WF/plan.txt" "$WO/mir/quarry_fees.rlib.nmrx" > "$FEE/rust-l3.txt"
  # 3. the real builds, on every point
  pyrun --ro "$FEE" --rw "$FEE" -- "$WF/../../$G/fee/native.py" "$WF/target/debug/quarry_fees.dll" "$WF/native-real.txt" | tail -1
  node_sbx --grant-r "$(win "$FEE")" --grant-r "$(win $G/fee)" --grant-w "$(win "$FEE")" --env TZ=UTC --mem 8000000000 --cpu 600000 --wall 300000 -- \
    --preserve-symlinks --preserve-symlinks-main "$(win $G/fee/wasm.mjs)" "$(win "$FEE/target/wasm32-unknown-unknown/release/quarry_fees.wasm")" "$(win "$FEE/wasm-real.txt")" | tail -1
  pyrun --ro "$FEE" --ro corpus --ro "$G" --rw "$FEE" -- "$W/$G/fee/seedcopy.py" "$W/corpus/tools/seed.py" "$WF/seedpy-real.txt" | tail -1
  # .NET: the built service's own FeeNative.Quote, called by a scratch driver, over the same cdylib
  cp -r $G/fee/dotnet "$FEE/dotnet"
  capped -WallSec 600 -Exe 'C:\Program Files\dotnet\dotnet.exe' -ArgLine "build -c Release -o $WF/dotnet/bin" -Dir "$WF/dotnet" | tail -1
  SVC="${QUARRY_SERVICE_DLL:?QUARRY_SERVICE_DLL: the built dotnet/Quarry.Service/bin/Debug/net10.0/Quarry.Service.dll}"
  QUARRY_FEE_LIB="$(win "$FEE/target/debug/quarry_fees.dll")" capped -WallSec 900 -Exe 'C:\Program Files\dotnet\dotnet.exe' \
    -ArgLine "\"$WF/dotnet/bin/driver.dll\" \"$SVC\" \"$WF/dotnet-real.txt\"" -Dir "$WF"
  # 4. legacyQuote: Node, and the translated definition on the same cases
  mkdir -p "$FEE/dist/fees"; cp corpus/web/src/fees/legacy-quote.js "$FEE/dist/fees/"; echo '{"type":"module"}' > "$FEE/dist/package.json"
  node_sbx --grant-r "$(win "$FEE")" --grant-r "$(win plugins/typescript/agreement)" --grant-w "$(win "$FEE")" --env TZ=UTC --mem 8000000000 --cpu 600000 --wall 300000 -- \
    --preserve-symlinks --preserve-symlinks-main "$(win plugins/typescript/agreement/driver.mjs)" call "$(win "$FEE/dist")" "$(win "$FEE/js.cases.tsv")" > "$FEE/js.node.tsv"
  awk -F'\t' '{print $1"\tx"}' "$FEE/js.cases.tsv" > "$FEE/js.bogus.tsv"
  sbx noema-ts --ro "$OUT" --ro corpus/web -- js-agree "$WO/ts/web.tsx1" "$W/corpus/web" "$WF/js.cases.tsv" "$WF/js.bogus.tsv" > "$FEE/js-l3.raw" || true
  # 5. the Python definition of fee_quote on the reference machine, against CPython's own answers on the whole sweep
  awk '$6=="=>"{printf "fee_quote\t%s,%s,%s,%s\tint\t%s\n",$2,$3,$4,$5,$7}' "$FEE/seedpy-real.txt" > "$FEE/pyrecord.txt"
  sbx noema-python --ro "$FEE" -- agree "${PY_BUNDLE:?PY_BUNDLE}" "$WF/pyrecord.txt" | tee "$FEE/python-l3.txt" | tail -2
  python $G/fee/matrix.py "$FEE" corpus
}

query() {
  export QUERY_RO="$G"
  bash scripts/noema-query.sh "$OUT/q/quarry.db" file-census > "$OUT/census.tsv"
  bash scripts/noema-query.sh "$OUT/q/quarry.db" constructs > "$OUT/constructs.tsv"
  bash scripts/noema-query.sh "$OUT/q/quarry.db" batch "$W/$G/claims.batch" > "$OUT/claims.out"
  bash scripts/noema-query.sh "$OUT/q/quarry.db" literals 15 100 '120|1.2' > "$OUT/literals.txt"
  # the layer-3 lists
  CSX="${CS_LAYER3_EXPORT:-$OUT/cs/export.nsem}"
  sbx noema-csharp --ro "$(dirname "$CSX")" --ro plugins/sql -- coverage "$(cygpath -m "$CSX")" > "$OUT/cs-coverage.txt"
  sbx noema-rust-translate --ro "$OUT/mir" --ro plugins/rust/std -- --std "$W/plugins/rust/std" coverage "$WO"/mir/*.nmrx > "$OUT/rust-coverage.txt"
  sed -n '/^TOTAL/,$p' "$OUT/rust-coverage.txt" | grep -E '^    [a-z]' | awk '{print $1}' > "$OUT/rust-refnames.txt"
  : > "$OUT/rust-refused.txt"
  while read -r n; do
    sbx noema-rust-translate --ro "$OUT/mir" --ro plugins/rust/std -- --std "$W/plugins/rust/std" refused "$n" 100000 "$WO"/mir/*.nmrx \
      | grep -E '^[a-z_]+::' | sed "s/\$/\t$n/" >> "$OUT/rust-refused.txt" || true
  done < "$OUT/rust-refnames.txt"
  python $G/layer3.py "$OUT" plugins/typescript/agreement
  python $G/scenarios.py corpus "$OUT"
}

agree() {
  : > "$OUT/agreement.txt"
  # TypeScript and JavaScript: the recorded cases against the translated definitions (Node's recorded answers), and a fresh Node run of the web cases
  for n in web legacy-quote; do
    echo "ts $n $(sbx noema-ts --ro "$OUT" --ro corpus/web --ro plugins/typescript/agreement -- js-agree "$WO/ts/web.tsx1" "$W/corpus/web" "$W/plugins/typescript/agreement/$n.cases.tsv" "$W/plugins/typescript/agreement/$n.node.tsv" | tail -1)" >> "$OUT/agreement.txt"
  done
  mkdir -p "$FEE/webdist"
  node_sbx --grant-r "$(win corpus)" --grant-r "$TSLIB" --grant-w "$(win "$FEE")" --mem 8000000000 --cpu 600000 --wall 300000 -- \
    --preserve-symlinks --preserve-symlinks-main "$TSLIB\\tsc.js" -p "$(win corpus/web/tsconfig.json)" --outDir "$(win "$FEE/webdist")" > /dev/null || true
  echo '{"type":"module"}' > "$FEE/webdist/package.json"
  node_sbx --grant-r "$(win "$FEE")" --grant-r "$(win plugins/typescript/agreement)" --grant-w "$(win "$FEE")" --env TZ=UTC --mem 8000000000 --cpu 600000 --wall 300000 -- \
    --preserve-symlinks --preserve-symlinks-main "$(win plugins/typescript/agreement/driver.mjs)" call "$(win "$FEE/webdist")" "$(win plugins/typescript/agreement/web.cases.tsv)" > "$FEE/web.node.fresh.tsv"
  if diff -q <(tr -d '\r' < plugins/typescript/agreement/web.node.tsv) "$FEE/web.node.fresh.tsv" > /dev/null; then
    echo "node-fresh web 1468 cases identical to the recorded expectations" >> "$OUT/agreement.txt"
  else echo "node-fresh web DIFFERS from the recorded expectations" >> "$OUT/agreement.txt"; fi
  # C#: the translated members against the recorded .NET outputs
  CSX="${CS_LAYER3_EXPORT:-$OUT/cs/export.nsem}"; CSO="${CS_OUTPUTS:?CS_OUTPUTS}"
  mkdir -p "$OUT/cs-agree"; cp plugins/csharp/agreement/*.cases.tsv "$OUT/cs-agree/"; cp "$CSO"/*.outputs.tsv "$OUT/cs-agree/"
  for f in plugins/csharp/agreement/*.cases.tsv; do
    n="$(basename "$f" .cases.tsv)"
    echo "cs $(sbx noema-csharp --ro "$OUT/cs-agree" --ro "$(dirname "$CSX")" -- agree "$(cygpath -m "$CSX")" "$WO/cs-agree/$n.cases.tsv" "$WO/cs-agree/$n.outputs.tsv" | head -1)" >> "$OUT/agreement.txt"
  done
  # Python: the recorded 11,524 inputs of plugins/python/agree/record.py against the translated definition
  echo "py recorded $(grep -h 'disagreements' plugins/python/records/agreement.txt | head -1)" >> "$OUT/agreement.txt"
  cat "$FEE/python-l3.txt" | sed 's/^/py sweep /' >> "$OUT/agreement.txt" 2>/dev/null || true
}

report() {
  python $G/build_report.py "$OUT" > "$OUT/report.tsv"
  cp "$OUT/report.tsv" $G/report.tsv
  QUERY_RO="$OUT" bash scripts/noema-query.sh "$OUT/q/quarry.db" commit-report "$WO/report.tsv"
  print_report
}

print_report() { bash scripts/noema-query.sh "$OUT/q/quarry.db" report quarry-gaps "${3:-}"; }

case "$STEP" in
  sweep) sweep;; query) query;; agree) agree;; report) report;; print) print_report "$@";;
  *) echo "unknown step $STEP" >&2; exit 2;;
esac
