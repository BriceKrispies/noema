#!/usr/bin/env bash
# Coordinator check (WG-6906): NormalizationTest.txt (Unicode 18.0.0) through std.str.nfc, nfd and is_nfc.
# Not part of scripts/test.sh. Owner's budget: the whole check, build included, under 5 minutes of wall time.
#
# The full file (20171 rows) measured 304.7 s compiled (lake exe noemanormtest, 6 GiB cap), over the budget, so the check
# runs a representative subset that the generator writes from the file's own lines (verbatim, with the @Part headers):
#   * every row of Part0 (specific cases, 46), Part2 (canonical order, 2004), Part3 (PRI #29, 194), Part4 (canonical
#     closures, 735) and Part5 (chained primary composites, 38): these are the composition and reordering categories;
#   * every row with a composition-excluded code point (1120): the exclusions of CompositionExclusions.txt and the
#     derived ones (singletons, non-starter decompositions);
#   * every 16th row of the Hangul single-character rows of Part1 (699 of 11172): the syllables and jamo, stride 16;
#   * every 2nd row of the other Part1 single-character rows (2431 of 4862): the bulk of the file, stride 2;
#   * every combining-class boundary: each distinct pair of classes (a, b) of adjacent non-starters in any source is
#     covered by a kept row (125 of 125; the generator prints the count).
# Total 7267 rows. Stride and reasons are the generator's `subset` mode (tools/unicode-normalization/gen_unicode_tables.py).
#
# usage: scripts/unicode-normtest.sh <dl dir holding the NormalizationTest-18.0.0/, UnicodeData-18.0.0/ and
#        CompositionExclusions-18.0.0/ folders> <scratch dir>
# It verifies the pinned digests, writes the subset to the scratch dir, builds the compiled checker and runs it; it prints
# the progress every 2000 rows and the number of failing rows (must be 0) and exits non-zero otherwise.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DL="${1:?usage: unicode-normtest.sh <dl dir> <scratch dir>}"
OUT="${2:?usage: unicode-normtest.sh <dl dir> <scratch dir>}"
mkdir -p "$OUT"
GEN="$ROOT/tools/unicode-normalization/gen_unicode_tables.py"
python -I "$GEN" verify --ucd-dir "$DL"
python -I "$GEN" subset --ucd-dir "$DL" --out "$OUT/NormalizationSubset.txt" --part1-stride 2 --hangul-stride 16
cd "$ROOT"
LEAN_NUM_THREADS=2 lake build noemanormtest
LEAN_NUM_THREADS=2 lake exe noemanormtest "$OUT/NormalizationSubset.txt"
