#!/usr/bin/env bash
# WG-6539 criterion: a second ingest of a commit writes nothing, and a commit that changes one file writes only that
# file's objects (its source object and the commit's census).  Builds a repository from the Quarry subtree of a
# repository (git is used here only to make the fixture), commits it, changes one file, commits again, and ingests
# both commits with `noema` under the sandbox (no git process in Noema).
#   scripts/ingest-incremental.sh <quarry-source-repo> <rev>
set -u
cd "$(dirname "$0")/.."
SRC="$1"; REV="$2"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
R="$W/quarry"; mkdir -p "$R" "$W/db"; git init -q -b main "$R"
git -C "$SRC" archive "$REV" corpus | tar -x -C "$R"
G="git -c user.name=fixture -c user.email=fixture@example.invalid -c core.autocrlf=false -c gc.auto=0 -c maintenance.auto=false"
( cd "$R"; $G add -A; $G commit -q -m one; )
F=$(cd "$R" && git ls-files | head -1)
printf 'changed\n' >> "$R/$F"
( cd "$R"; $G commit -q -am two )
DB="$(cygpath -w "$W/db/s.db")"; ROOT="$(cygpath -w "$R")"
I="scripts/ingestcheck.sh $R/.git $W/db"
pick() { grep -o "\"$1\":[0-9a-z]*" | head -1; }
C1=$(git -C "$R" rev-parse HEAD~1); C2=$(git -C "$R" rev-parse HEAD)
for step in "$C1 first" "$C1 again" "$C2 changed-one-file" "$C2 again"; do
  set -- $step
  out=$($I --db "$DB" ingest "$ROOT" --rev "$1" --path corpus 2>&1)
  echo "$2 (${1:0:8}): $(echo "$out" | pick files) $(echo "$out" | pick written) $(echo "$out" | pick reused) $(echo "$out" | pick newSources)"
done
