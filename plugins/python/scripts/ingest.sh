#!/usr/bin/env bash
# Runs the whole Python ingestion of the corpus, every program under the sandbox with an 8 GB cap (WG-6551).
# Usage: plugins/python/scripts/ingest.sh OUTDIR     (OUTDIR must not exist; results go to OUTDIR/records)
# Needs: lake build noemapython; the staged runtime (powershell plugins/python/scripts/make-runtime.ps1); the layer-1
# exporter (plugins/syntax/exporter, cargo build --release --offline); .lake/build/bin/noema-sandbox-demo.exe.
# Steps: pin check, export twice (identical bytes), decode and re-encode, tree-sitter bundle, translation, recorded
# CPython answers, agreement, census, layer-1 link.  Exits non-zero at the first failed gate.
set -euo pipefail
cd "$(dirname "$0")/../../.."
[ $# -eq 1 ] && [ ! -e "$1" ] || { echo "usage: $0 OUTDIR (not existing)" >&2; exit 2; }
OUT="$1"; mkdir -p "$OUT/run1" "$OUT/run2" "$OUT/nsyn" "$OUT/agree" "$OUT/records"
W="$(pwd -W)"; O="$W/$OUT"
PY='C:/python/python.exe'
PINNED=32ce1d2650ea8b9d394f5b8f94677d27888dccdc3713365bf903a8c465c9d776
got=$(sha256sum "$PY" | cut -d' ' -f1)
[ "$got" = "$PINNED" ] || { echo "interpreter sha256 $got is not the pin $PINNED" >&2; exit 1; }
STAGE='C:\python\DLLs\_sqlite3.pyd C:\python\DLLs\sqlite3.dll C:\python\DLLs\_ctypes.pyd C:\python\DLLs\libffi-7.dll C:\python\DLLs\_socket.pyd C:\python\DLLs\select.pyd C:\python\DLLs\_hashlib.pyd C:\python\DLLs\libcrypto-1_1.dll C:\python\DLLs\unicodedata.pyd'
# The sandbox driver prints `EXIT <code> ...` last; its own exit status is not the program's, so read the line.
sbx() { local out code; out=$("$@" 2>&1) || true; printf '%s\n' "$out" | grep -v '^EXIT' || true
        code=$(printf '%s\n' "$out" | sed -n 's/^EXIT \([0-9][0-9]*\) .*/\1/p' | tail -1); [ "$code" = 0 ]; }
py() { NOEMA_PY_STAGE="$STAGE" sbx bash plugins/python/scripts/pyrun.sh "$@"; }
lean() { local ro=$1; shift; sbx bash plugins/syntax/scripts/sandboxed.sh noema-python --ro "$ro" -- "$@"; }
R="$OUT/records"
{ echo "interpreter C:/python/python.exe"; echo "sha256 $got"; py --ro plugins/python/agree --rw "$OUT/agree" -- -c 'import sys; print(sys.version)'; } > "$R/interpreter.txt"
# 1. export twice, the bytes must be identical
for r in run1 run2; do
  py --ro plugins/python/exporter --ro corpus --rw "$OUT/$r" -- "$W/plugins/python/exporter/export.py" "$W/corpus" "$O/$r/corpus.pyxb"
done
a=$(sha256sum "$OUT/run1/corpus.pyxb" | cut -d' ' -f1); b=$(sha256sum "$OUT/run2/corpus.pyxb" | cut -d' ' -f1)
[ "$a" = "$b" ] || { echo "two exports differ: $a $b" >&2; exit 1; }
echo "export sha256 $a (two runs identical)" > "$R/export.txt"
# 2. decode and re-encode
lean "$OUT/run1" roundtrip "$O/run1/corpus.pyxb" | tee -a "$R/export.txt"
# 3. layer 1: the tree-sitter trees of the same files, and the grammar's kind table
files=$(cd corpus && find . -name '*.py' | sed 's#^\./##' | LC_ALL=C sort | tr '\n' ' ')
sbx bash plugins/syntax/scripts/sandboxed.sh nsyn --ro corpus --rw "$OUT/nsyn" -- bundle --base "$W/corpus" --out "$O/nsyn/py.nsyb" $files
bash plugins/syntax/scripts/sandboxed.sh nsyn --rw "$OUT/nsyn" -- kinds --grammar python | grep -P '^\d+\t' > "$OUT/nsyn/kinds.tsv"
# 4. translation, link
lean "$OUT" translate "$O/run1/corpus.pyxb" > "$R/translate.txt"
lean "$OUT" link "$O/run1/corpus.pyxb" "$O/nsyn/py.nsyb" "$O/nsyn/kinds.tsv" > "$R/link.txt"
lean "$OUT" link "$O/run1/corpus.pyxb" "$O/nsyn/py.nsyb" "$O/nsyn/kinds.tsv" -v | grep '^construct' > "$R/constructs.tsv" || true
# 5. what the interpreter provides, then the census
lean "$OUT" census-modules "$O/run1/corpus.pyxb" > "$OUT/agree/modules.txt"
py --ro plugins/python/agree --rw "$OUT/agree" -- "$W/plugins/python/agree/provides.py" "$O/agree/provides.tsv" $(tr '\n' ' ' < "$OUT/agree/modules.txt")
cp "$OUT/agree/provides.tsv" "$R/provides.tsv"
lean "$OUT" census "$O/run1/corpus.pyxb" "$O/agree/provides.tsv" > "$R/census.tsv"
# 6. recorded answers of the pinned interpreter, then the agreement run
py --ro plugins/python/agree --ro corpus --rw "$OUT/agree" -- "$W/plugins/python/agree/record.py" "$W/corpus" "$O/agree/fee_quote.tsv"
{ echo "record sha256 $(sha256sum "$OUT/agree/fee_quote.tsv" | cut -d' ' -f1) ($(wc -l < "$OUT/agree/fee_quote.tsv") inputs)"
  lean "$OUT" agree "$O/run1/corpus.pyxb" "$O/agree/fee_quote.tsv"; } | tee "$R/agreement.txt"
echo "records in $R"
