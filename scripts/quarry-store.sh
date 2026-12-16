#!/usr/bin/env bash
# Builds the Quarry query store from the front ends' outputs (WG-6596): layer 1 (scripts/quarry-layer1.sh), then each
# dialect's constructs and links, then the facts of every link step, committed once with `noema-query commit-facts`.
#   scripts/quarry-store.sh OUT
# OUT holds the inputs: ts/web.tsx1 (plugins/typescript/scripts/export-web.sh), q1/quarry.db (layer 1), cs/export.nsem (the Roslyn export; cs/depot.nsem, the Depot's, optional), mir/*.nmrx (the MIR exports of the
# Rust crates) and rs/rs.nsyb (the Rust bundle). The result is OUT/q/quarry.db. Every program runs under the sandbox
# launcher (8 GB cap, wall limit).
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$(cd "$1" && pwd -W 2>/dev/null || pwd)"
REPO="${QUARRY_REPO:-quarry}"
S=plugins/syntax/scripts/sandboxed.sh
mkdir -p "$OUT/q" "$OUT/facts"
cp "$OUT/q1/quarry.db" "$OUT/q/quarry.db"
DB="$OUT/q/quarry.db"
run() { local exe="$1"; shift; bash "$S" "$exe" --rw "$OUT/q" --ro "$OUT" -- "$@" 2>&1 | { grep -v '^EXIT' || true; }; }
REV="$(git rev-parse HEAD)"
echo "== C# constructs"; run noema-csharp l2 "$OUT/cs/export.nsem" --db "$DB" --repo "$REPO" --prefix dotnet | tail -1
echo "== Rust constructs (MIR graph)"
run noema-rust-graph build --db "$DB" --bundle "$OUT/rs/rs.nsyb" --kinds "$OUT/q1/kinds/rust.tsv" --repo "${REPO}-rs" --commit "$REV" "$OUT"/mir/*.nmrx | tail -1
echo "== TypeScript constructs"; run noema-ts query-l2 --db "$DB" --repo "$REPO" --export "$OUT/ts/web.tsx1" --prefix web/ | tail -1
echo "== Python constructs and facts (needs the staged runtime: plugins/python/scripts/make-runtime.ps1)"
PYOUT="$OUT/py-$(date +%s)"
bash plugins/python/scripts/query-facts.sh "$PYOUT" "$DB" | tail -2
cp "$PYOUT/facts-python.tsv" "$OUT/facts/python.tsv"
echo "== SQL definitions (the oracle dump of db/schema.sql)"
cp plugins/sql/oracle/expected/file-db_schema.txt "$OUT/schema.dump"
run noema-sql-query l2 --db "$DB" --repo "$REPO" --file db/schema.sql --dump "$OUT/schema.dump" | tail -1
echo "== facts"
run noema-sql-query facts --db "$DB" --repo "$REPO" --file db/schema.sql --dump "$OUT/schema.dump" > "$OUT/facts/sql-ddl.tsv"
run noema-csharp facts "$OUT/cs/export.nsem" --prefix dotnet > "$OUT/facts/csharp.tsv"
# the Depot solution (corpus/dotnet-depot), when exported: its resolver rows and restore inventory feed the NM-26 rules
if [ -f "$OUT/cs/depot.nsem" ]; then run noema-csharp facts "$OUT/cs/depot.nsem" --prefix dotnet-depot > "$OUT/facts/csharp-depot.tsv"; fi
run noema-rust-graph facts --db "$DB" --repo "$REPO" > "$OUT/facts/rust.tsv"
run noema-ts query-facts --db "$DB" --repo "$REPO" --export "$OUT/ts/web.tsx1" --prefix web/ > "$OUT/facts/ts.tsv"
bash plugins/sql/facts.sh > "$OUT/facts/sql.tsv"
bash plugins/settings/facts.sh > "$OUT/facts/settings.tsv"
echo "== commit facts"
run noema-query --db "$DB" commit-facts --repo "$REPO" "$OUT"/facts/*.tsv | tail -1
echo "== derive (rules/: the C# web routes among them, NM-27)"
bash "$S" noema-query --rw "$OUT/q" --ro "$OUT" --ro rules -- --db "$DB" derive --repo "$REPO" --rules "$(cygpath -w "$PWD/rules")" 2>&1 \
  | { grep -v '^EXIT' || true; } | head -1
