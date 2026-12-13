#!/usr/bin/env bash
# Coordinator check (WG-6906): every row of NormalizationTest.txt (Unicode 18.0.0) through std.str.nfc, nfd and is_nfc.
# Not part of scripts/test.sh: the full file is about 20000 rows and runs on the reference machine.
#
# usage: scripts/unicode-normtest.sh <dl dir holding NormalizationTest-18.0.0/ and the other pinned folders> <scratch dir>
# The scratch dir receives the generated Lean file; the run prints the number of failing rows, which must be 0.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DL="${1:?usage: unicode-normtest.sh <dl dir> <scratch dir>}"
OUT="${2:?usage: unicode-normtest.sh <dl dir> <scratch dir>}"
mkdir -p "$OUT"
python -I "$ROOT/tools/unicode-normalization/gen_unicode_tables.py" vectors --full \
    --ucd-dir "$DL" --out "$OUT/NormalizationFull.lean"
cd "$ROOT"
# The rows file imports Noema.Lib.Stdlib, so it runs from inside the checkout. Its #eval prints the failure count.
LEAN_NUM_THREADS=2 lake env lean "$OUT/NormalizationFull.lean"
