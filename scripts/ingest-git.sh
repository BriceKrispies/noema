#!/usr/bin/env bash
# A git checkout's syntax layer, TypeScript constructs and facts in a store, kept current commit by commit.
#   scripts/ingest-git.sh --repo NAME --checkout DIR --store DIR [--rev REV] [--prep CMD] [--full]
#
# The first run (or --full) ingests everything. Later runs ingest REV incrementally from the commit the store last
# took (STORE/ingest.head): only files changed in git are bundled (`noema-syntax commit --since`), only TypeScript
# projects whose inputs changed are exported again (`tsaffected.cjs` over `tsexport.cjs --deps`), and constructs and
# facts no export holds any more are removed. The store after an incremental run holds what a full run at REV holds,
# except that a source object keeps the commit that first stored it.
#
# --rev moves DIR to REV (detached); DIR must be a clean checkout. --prep runs CMD in DIR after that (installing
# dependencies, generating sources) before the TypeScript exports. STORE holds noema.db, kinds/, ts/, facts/.
# Needs: lake build noemasyntax noemats noemaquery noemasandboxdemo; plugins/syntax/exporter built; node on PATH.
set -euo pipefail
NOEMA="$(cd "$(dirname "$0")/.." && pwd)"
REPO=""; CHECKOUT=""; STORE=""; REV=""; PREP=""; FULL=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO="$2"; shift 2;; --checkout) CHECKOUT="$2"; shift 2;; --store) STORE="$2"; shift 2;;
    --rev) REV="$2"; shift 2;; --prep) PREP="$2"; shift 2;; --full) FULL=1; shift;;
    *) echo "unexpected $1" >&2; exit 2;;
  esac
done
[ -n "$REPO" ] && [ -n "$CHECKOUT" ] && [ -n "$STORE" ] || { sed -n 3p "$0" >&2; exit 2; }
CHECKOUT="$(cd "$CHECKOUT" && pwd)"; mkdir -p "$STORE"/{kinds,ts,facts}; STORE="$(cd "$STORE" && pwd)"
B="$NOEMA/.lake/build/bin"; S="$NOEMA/plugins/syntax/scripts/sandboxed.sh"; X="$NOEMA/plugins/typescript/export"
LEANBIN="$(cd "$NOEMA" && lake env printenv LEAN_SYSROOT)/bin"
W="$(cygpath -w "$CHECKOUT")"; O="$(cygpath -w "$STORE")"; T="$(cygpath -w "$LEANBIN")"
export PATH="$LEANBIN:$PATH"
t0=$SECONDS; lap() { echo "== $1 ($((SECONDS - t0))s)"; }

[ -z "$(git -C "$CHECKOUT" status --porcelain --untracked-files=no)" ] || { echo "$CHECKOUT has local changes" >&2; exit 1; }
[ -n "$REV" ] && git -C "$CHECKOUT" checkout -q --detach "$REV"
REV="$(git -C "$CHECKOUT" rev-parse HEAD)"
OLD=""; [ $FULL -eq 0 ] && [ -s "$STORE/ingest.head" ] && OLD="$(cat "$STORE/ingest.head")"
[ $FULL -eq 1 ] && rm -rf "$STORE"/noema.db* "$STORE"/ts/* "$STORE"/facts/*
lap "${OLD:+incremental from ${OLD:0:12} }to $REV"
[ -n "$PREP" ] && { lap prep; (cd "$CHECKOUT" && eval "$PREP"); }

# ---- syntax layer
( cd "$CHECKOUT" && git ls-files -s -z ) > "$STORE/lsfiles.bin"
# JSON of 500 KB or more is kept as exact bytes, not parsed
( cd "$CHECKOUT" && git ls-files | while IFS= read -r f; do
    case "$f" in *.json|*.jsonc) [ "$(stat -c %s "$f")" -ge 500000 ] && continue;; esac; echo "$f"; done ) | LC_ALL=C sort > "$STORE/files.txt"
if [ -n "$OLD" ]; then
  git -C "$CHECKOUT" diff --name-only --no-renames "$OLD" "$REV" | LC_ALL=C sort > "$STORE/changed.txt"
  LC_ALL=C comm -12 "$STORE/files.txt" "$STORE/changed.txt" > "$STORE/bundle-list.txt"
else
  : > "$STORE/changed.txt"; cp "$STORE/files.txt" "$STORE/bundle-list.txt"
fi
cd "$NOEMA"
if [ ! -s "$STORE/kinds/typescript.tsv" ] || [ -z "$OLD" ]; then
  lap kinds
  for g in bash css csharp go html javascript json markdown python rust sql toml tsx typescript yaml; do
    bash "$S" nsyn --rw "$STORE/kinds" -- kinds --grammar $g | grep -P '^\d+\t' > "$STORE/kinds/$g.tsv"
  done
fi
lap "bundle $(wc -l < "$STORE/bundle-list.txt") files"
rm -f "$STORE/bundle.nsyb" "$STORE/refusals.tsv"
if [ -s "$STORE/bundle-list.txt" ]; then
  bash "$S" nsyn --ro "$CHECKOUT" --rw "$STORE" -- bundle --base "$W" --out "$O\\bundle.nsyb" --refusals "$O\\refusals.tsv" --list "$O\\bundle-list.txt"
else : > "$STORE/refusals.tsv"; fi
# the files kept out of the bundle by size are refusals, so a full and an incremental commit store them alike
( cd "$CHECKOUT" && git ls-files ) | LC_ALL=C sort | LC_ALL=C comm -23 - "$STORE/files.txt" \
  | while IFS= read -r f; do printf '%s\tjson\tnot parsed: 500 KB or more\n' "$f"; done >> "$STORE/refusals.tsv"
lap "syntax commit"
BUNDLE=(); [ -s "$STORE/bundle.nsyb" ] && BUNDLE=(--bundle "$O\\bundle.nsyb")
SINCE=(); [ -n "$OLD" ] && SINCE=(--since "$OLD")
"$B/noema-sandbox-demo.exe" "$(cygpath -w "$B/noema-syntax.exe")" --stage "$T\\libInit_shared.dll" --stage "$T\\libleanshared.dll" \
  --stage "$T\\libleanshared_1.dll" --stage "$T\\libleanshared_2.dll" --grant-r "$W" --grant-w "$O" \
  --mem "${INGEST_MEM:-24000000000}" --cpu 7200000 --wall 3600000 -- \
  commit --db "$O\\noema.db" --repo "$REPO" --commit "$REV" --base "$W" --files "$O\\lsfiles.bin" "${BUNDLE[@]}" "${SINCE[@]}" \
  --refusals "$O\\refusals.tsv" --kinds "$O\\kinds" --batch 50 > "$STORE/syntax.log" || true
cat "$STORE/syntax.log"
grep -q "^store:" "$STORE/syntax.log" || { echo "syntax commit failed" >&2; exit 1; }

# ---- TypeScript: export the affected projects
lap "TypeScript projects"
: > "$STORE/projects.tsv"
for t in $(git -C "$CHECKOUT" ls-files | grep -E '(^|/)tsconfig\.json$'); do
  d="$(dirname "$t")"; n="${d//\//-}"; [ "$d" = "." ] && n="root"
  printf '%s\t%s\n' "$n" "$t" >> "$STORE/projects.tsv"
done
# exports of projects that no longer exist
for f in "$STORE"/ts/*.tsx1; do
  [ -e "$f" ] || continue; n="$(basename "$f" .tsx1)"
  cut -f1 "$STORE/projects.tsv" | grep -qxF "$n" || rm -f "$STORE/ts/$n".*
done
node "$X/tsaffected.cjs" --root "$CHECKOUT" --projects "$STORE/projects.tsv" --ts "$STORE/ts" --changed "$STORE/changed.txt" > "$STORE/affected.txt"
lap "export $(wc -l < "$STORE/affected.txt") of $(wc -l < "$STORE/projects.tsv") projects"
while IFS=$'\t' read -r n t; do
  grep -qxF "$n" "$STORE/affected.txt" || continue
  d="$CHECKOUT/$(dirname "$t")"; lib=""
  while :; do
    [ -f "$d/node_modules/typescript/lib/typescript.js" ] && { lib="$d/node_modules/typescript/lib"; break; }
    [ "$d" = "$CHECKOUT" ] && break; d="$(dirname "$d")"
  done
  rm -f "$STORE/ts/$n".*
  if [ -z "$lib" ]; then echo "SKIP $n: no typescript in node_modules"; continue; fi
  if r=$(cd "$CHECKOUT" && node --max-old-space-size=16000 "$X/tsexport.cjs" --tslib "$lib" --project "$t" \
      --out "$STORE/ts/$n.tsx1" --deps "$STORE/ts/$n.deps" 2>&1); then echo "OK   $n  $r"
  else rm -f "$STORE/ts/$n".*; echo "FAIL $n  $(echo "$r" | grep -m1 -E '^[A-Za-z]*Error:' | cut -c1-250)"; fi
done < "$STORE/projects.tsv"

# ---- constructs and facts
lap "constructs and facts"
: > "$STORE/exports.tsv"
while IFS=$'\t' read -r n t; do
  [ -s "$STORE/ts/$n.tsx1" ] || continue
  d="$(dirname "$t")"; [ "$d" = "." ] && p="" || p="$d/"
  printf '%s\t%s\t%s\n' "$n" "$O\\ts\\$n.tsx1" "$p" >> "$STORE/exports.tsv"
done < "$STORE/projects.tsv"
for f in "$STORE"/facts/*.tsv; do
  [ -e "$f" ] || continue; n="$(basename "$f" .tsv)"
  cut -f1 "$STORE/exports.tsv" | grep -qxF "$n" || rm -f "$STORE/facts/$n".{tsv,done,ids}
done
"$B/noema-ts.exe" query-batch --db "$O\\noema.db" --repo "$REPO" --list "$O\\exports.tsv" --out "$O\\facts" > "$STORE/query.log" \
  || { cat "$STORE/query.log"; echo "query-batch failed" >&2; exit 1; }
grep -v "^skip " "$STORE/query.log" || true
: > "$STORE/facts-all.tsv"
cut -f1 "$STORE/exports.tsv" | while read -r n; do cat "$STORE/facts/$n.tsv"; done | LC_ALL=C sort -u > "$STORE/facts-all.tsv"
"$B/noema-query.exe" --db "$O\\noema.db" commit-facts --repo "$REPO" --replace "$O\\facts-all.tsv" | tail -3
echo "$REV" > "$STORE/ingest.head"
lap done
