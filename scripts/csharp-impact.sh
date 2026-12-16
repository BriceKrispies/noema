#!/usr/bin/env bash
# The change-impact check of the C# parity gate (NM-33, scenario dotnet-depot-change-impact): two stores, the base the
# fixture store, the head the same with corpus/dotnet-depot/changes/shortages-join-work-orders.patch applied, compared by
# `noema-query impact --check` against rules/common/impact.expected.
#
#   scripts/csharp-impact.sh OUT --base-db DB --exports DIR [--head-depot FILE]
#
# OUT is a folder below the repository (it must not exist). DB is the base store (scripts/csharp-fixture-store.sh),
# DIR the exports it was built from (export.nsem, export-depot.nsem, export-model.tsv). The head:
#   1. a detached worktree of HEAD at OUT/src with the patch applied and staged there (layer 1 reads the index)
#   2. the head Depot export: FILE, or run-export.py --depot-only on OUT/src/corpus (the sandboxed tool run)
#   3. scripts/csharp-fixture-store.sh with CORPUS=OUT/src/corpus and the base Quarry export and model rows
# The worktree is removed at the end. Extra arguments go to `impact` (--write-expected to rewrite the fixture).
set -euo pipefail
cd "$(dirname "$0")/.."
[ $# -ge 5 ] && [ ! -e "$1" ] || { echo "usage: $0 OUT --base-db DB --exports DIR [--head-depot FILE] [IMPACT-ARGS...]" >&2; exit 2; }
OUT="$1"; shift
BASE=""; EXPORTS=""; HEAD_DEPOT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --base-db) BASE="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"; shift 2 ;;
    --exports) EXPORTS="$(cd "$2" && pwd)"; shift 2 ;;
    --head-depot) HEAD_DEPOT="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"; shift 2 ;;
    *) break ;;
  esac
done
[ -f "$BASE" ] && [ -d "$EXPORTS" ] || { echo "csharp-impact: --base-db and --exports are required" >&2; exit 2; }
S=plugins/syntax/scripts/sandboxed.sh
PY="${PYTHON:-uv run --no-project python}"
PATCH=corpus/dotnet-depot/changes/shortages-join-work-orders.patch

mkdir -p "$OUT"
SRC="$OUT/src"
cleanup() { git worktree remove --force "$SRC" > /dev/null 2>&1 || true; }
trap cleanup EXIT
echo "== head sources"
git worktree add --detach "$SRC" HEAD > /dev/null
git -C "$SRC" apply --directory=corpus/dotnet-depot -p1 "$PWD/$PATCH"
git -C "$SRC" add -A corpus/dotnet-depot

echo "== head Depot export"
mkdir -p "$OUT/hx"
cp "$EXPORTS/export.nsem" "$EXPORTS/export-model.tsv" "$OUT/hx/"
if [ -n "$HEAD_DEPOT" ]; then
  cp "$HEAD_DEPOT" "$OUT/hx/export-depot.nsem"
else
  NOEMA="${NOEMA:-$(cygpath -w "$PWD/.lake/build/bin/noema.exe")}" $PY -I plugins/csharp/scripts/run-export.py \
    "$(cd "$OUT/hx" && pwd -W)/export.nsem" --depot-only --corpus "$(realpath --relative-to="$PWD" "$SRC/corpus")" | grep -v '^wrote out/csharp/' || true
fi
[ -s "$OUT/hx/export-depot.nsem" ] || { echo "csharp-impact: no head Depot export" >&2; exit 1; }

echo "== head store"
CORPUS="$(realpath --relative-to="$PWD" "$SRC/corpus")" bash scripts/csharp-fixture-store.sh "$OUT/h" --exports "$OUT/hx" > "$OUT/head-store.log" 2>&1 \
  || { tail -20 "$OUT/head-store.log"; exit 1; }

echo "== impact"
[ $# -gt 0 ] || set -- --check
BD="$(dirname "$BASE")"; HD="$(cd "$OUT/h/q" && pwd)"
bash "$S" noema-query --rw "$BD" --rw "$HD" --ro rules -- impact --base main --base-db "$(cygpath -w "$BASE")" \
  --head main --head-db "$(cygpath -w "$HD/quarry.db")" --rules "$(cygpath -w "$PWD/rules")" "$@" 2>&1 \
  | { grep -v '^EXIT' || true; } | tee "$OUT/impact.txt"
grep -q '^ok ' "$OUT/impact.txt" && ! grep -qE '^(DRIFT|MISSING)' "$OUT/impact.txt"
