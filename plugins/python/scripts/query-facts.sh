#!/usr/bin/env bash
# The Python constructs and facts of the cross-language queries (WG-6596): the export, the layer-1 trees, the census inputs,
# then `noema-python query` commits the constructs to DB and prints the facts (OUTDIR/facts-python.tsv).
# Usage: plugins/python/scripts/query-facts.sh OUTDIR DB    (OUTDIR must not exist; DB already holds layer 1 of the corpus)
# Needs: lake build noemapython; the staged runtime (powershell plugins/python/scripts/make-runtime.ps1); the layer-1
# exporter (plugins/syntax/exporter, cargo build --release --offline); .lake/build/bin/noema-sandbox-demo.exe.
# Steps: pin check, export twice (identical bytes), decode and re-encode, tree-sitter bundle, translation, recorded
# CPython answers, agreement, census, layer-1 link.  Exits non-zero at the first failed gate.
set -euo pipefail
cd "$(dirname "$0")/../../.."
[ $# -eq 2 ] && [ ! -e "$1" ] || { echo "usage: $0 OUTDIR DB (OUTDIR not existing)" >&2; exit 2; }
DB="$2"; DBD="$(dirname "$DB")"
OUT="$1"; mkdir -p "$OUT/run1" "$OUT/run2" "$OUT/nsyn" "$OUT/agree" "$OUT/records"
W="$(pwd -W)"; case "$OUT" in [A-Za-z]:*|/*) O="$OUT";; *) O="$W/$OUT";; esac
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
# 1. the export
py --ro plugins/python/exporter --ro corpus --rw "$OUT/run1" -- "$W/plugins/python/exporter/export.py" "$W/corpus" "$O/run1/corpus.pyxb"
# 2. layer 1 of the same files (the trees the constructs link down to) and the grammar's kind table
files=$(cd corpus && find . -name '*.py' | sed 's#^\./##' | LC_ALL=C sort | tr '
' ' ')
sbx bash plugins/syntax/scripts/sandboxed.sh nsyn --ro corpus --rw "$OUT/nsyn" -- bundle --base "$W/corpus" --out "$O/nsyn/py.nsyb" $files
bash plugins/syntax/scripts/sandboxed.sh nsyn --rw "$OUT/nsyn" -- kinds --grammar python | grep -P '^\d+	' > "$OUT/nsyn/kinds.tsv"
# 3. what the interpreter provides for the imported modules
lean "$OUT" census-modules "$O/run1/corpus.pyxb" > "$OUT/agree/modules.txt"
py --ro plugins/python/agree --rw "$OUT/agree" -- "$W/plugins/python/agree/provides.py" "$O/agree/provides.tsv" $(tr '
' ' ' < "$OUT/agree/modules.txt")
# 4. constructs into the store, facts out
Q=("$O/run1/corpus.pyxb" "$O/nsyn/py.nsyb" "$O/nsyn/kinds.tsv" "$O/agree/provides.tsv")
sbx bash plugins/syntax/scripts/sandboxed.sh noema-python --ro "$OUT" --rw "$DBD" -- query "${Q[@]}" --db "$DB" --repo "${QUARRY_REPO:-quarry}"
sbx bash plugins/syntax/scripts/sandboxed.sh noema-python --ro "$OUT" --rw "$DBD" -- query "${Q[@]}" > "$OUT/facts-python.tsv"
echo "facts in $OUT/facts-python.tsv"
