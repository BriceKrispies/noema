#!/usr/bin/env bash
# The fixture store of the C# rule files (NM-39): every `rules/**/*.expected` is derived on the store this script
# builds, and `derive --check` holds on it.
#
#   scripts/csharp-fixture-store.sh OUT [--exports DIR] [DERIVE-ARGS...]
#
# OUT is a folder below the repository (it must not exist); the store is OUT/q/quarry.db, repository `quarry`.
#   1. layer 1 of corpus/ (scripts/quarry-layer1.sh), with the XML grammar: project and configuration files are trees,
#      so the restore inventory rows keyed by a project file are placed (an exporter built before the XML grammar
#      leaves the .csproj files out of layer 1 and every row keyed by one is refused)
#   2. the C# exports of corpus/dotnet (Quarry.sln) and corpus/dotnet-depot (Quarry.Depot.slnx) and the runtime model
#      oracle of the Depot, through the sandboxed tool runs (plugins/csharp/scripts/export-quarry.sh, run-export.py
#      --model-oracle); NUPKG_DIR names the offline feed, SDK_VERSION and RUNTIME_VERSION the staged .NET. With
#      --exports DIR, DIR holds export.nsem, export-depot.nsem and export-model.tsv of an earlier run instead.
#   3. the C# constructs (`noema-csharp l2`, prefixes dotnet and dotnet-depot), the facts and resolver rows of both
#      exports (Quarry's restore inventory left out, as the fixtures always were), the oracle's model rows
#      (`noema-csharp model-facts`), committed with `noema-query commit-facts`
#   4. the two derives around the SQL parse (plugins/sql/touch.sh); DERIVE-ARGS go to the second one (--check, or
#      --write-expected to rewrite the fixtures).
# Every program runs under the sandbox launcher.
set -euo pipefail
cd "$(dirname "$0")/.."
[ $# -ge 1 ] && [ ! -e "$1" ] || { echo "usage: $0 OUT (not existing, below the repository) [--exports DIR] [DERIVE-ARGS...]" >&2; exit 2; }
OUT="$1"; shift
EXPORTS=""
if [ "${1:-}" = "--exports" ]; then EXPORTS="$(cd "$2" && pwd)"; shift 2; fi
S=plugins/syntax/scripts/sandboxed.sh
# a bare `python` may be a store stub on Windows, so uv is the default
PY="${PYTHON:-uv run --no-project python}"

XK="$(bash "$S" nsyn -- kinds --grammar xml 2>&1 || true)"
grep -qP '\t1\telement$' <<< "$XK" || { echo "nsyn-export has no XML grammar: cargo build --release --offline in plugins/syntax/exporter" >&2; exit 1; }

echo "== layer 1"
bash scripts/quarry-layer1.sh "$OUT/l1" > /dev/null
mkdir -p "$OUT/cs" "$OUT/q"
OUTW="$(cd "$OUT" && pwd -W)"

echo "== C# exports"
if [ -n "$EXPORTS" ]; then
  cp "$EXPORTS/export.nsem" "$EXPORTS/export-depot.nsem" "$EXPORTS/export-model.tsv" "$OUT/cs/"
else
  bash plugins/csharp/scripts/export-quarry.sh
  NOEMA="${NOEMA:-$(cygpath -w "$PWD/.lake/build/bin/noema.exe")}" $PY -I plugins/csharp/scripts/run-export.py "$OUTW/cs/export.nsem" --model-oracle \
    | grep -v '^wrote out/csharp/' || true
fi
for f in export.nsem export-depot.nsem export-model.tsv; do [ -s "$OUT/cs/$f" ] || { echo "missing $OUT/cs/$f" >&2; exit 1; }; done

echo "== constructs, facts, rows"
cp "$OUT/l1/quarry.db" "$OUT/q/quarry.db"
DB="$OUTW/q/quarry.db"
CS="$OUTW/cs"
run() { local exe="$1"; shift; bash "$S" "$exe" --rw "$OUT/q" --ro "$OUT/cs" -- "$@" 2>&1 | { grep -v '^EXIT' || true; }; }
run noema-csharp l2 "$CS/export.nsem" --db "$DB" --repo quarry --prefix dotnet | tail -1
run noema-csharp l2 "$CS/export-depot.nsem" --db "$DB" --repo quarry --prefix dotnet-depot | tail -1
run noema-csharp facts "$CS/export.nsem" --prefix dotnet | grep -vP '^row\tmanifest\t' > "$OUT/cs/csharp.tsv"
run noema-csharp facts "$CS/export-depot.nsem" --prefix dotnet-depot > "$OUT/cs/csharp-depot.tsv"
run noema-csharp model-facts "$CS/export-model.tsv" --export "$CS/export-depot.nsem" --prefix dotnet-depot > "$OUT/cs/model.tsv"
run noema-query --db "$DB" commit-facts --repo quarry "$CS/csharp.tsv" "$CS/csharp-depot.tsv" "$CS/model.tsv" | tail -2

echo "== derive, SQL parse, derive"
bash plugins/sql/touch.sh "$OUT/q/quarry.db" quarry "$@"
