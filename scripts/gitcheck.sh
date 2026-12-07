#!/usr/bin/env bash
# Checks Noema's pure git reader against git (WG-6554).
#
#   scripts/gitcheck.sh <repo-root> <rev> [<path>]
#
# Runs `noema-gitread dump` under the sandbox launcher (read access to the repository's .git directory only, write
# access to one output directory, 8 GiB memory cap, wall limit), then compares with git, which only this script runs,
# outside Noema:
#   ls.txt    equals  git ls-tree -r -z <rev>[:<path>]
#   blobs.bin equals  git cat-file --batch  fed the blob ids of that listing, in order
# Prints the reader's read time and peak memory.  Exit 0 only if both are byte-identical.
set -u
cd "$(dirname "$0")/.."
ROOT="$1"; REV="$2"; SUB="${3:-}"
EXE="$(cygpath -w "$PWD/.lake/build/bin/noema-gitread.exe")"
DEMO=".lake/build/bin/noema-sandbox-demo.exe"
WORK="$(mktemp -d)"; OUT="$WORK/out"; mkdir -p "$OUT"
trap 'rm -rf "$WORK"' EXIT
GITDIR="$(cd "$ROOT" && git rev-parse --absolute-git-dir)"
COMMON="$(cd "$ROOT" && git rev-parse --path-format=absolute --git-common-dir)"
RW="$(cygpath -w "$ROOT")"
GRANTS=(--grant-r "$(cygpath -w "$GITDIR")")
[ "$COMMON" != "$GITDIR" ] && GRANTS+=(--grant-r "$(cygpath -w "$COMMON")")
RES=$("$DEMO" "$EXE" "${GRANTS[@]}" --grant-w "$(cygpath -w "$OUT")" --mem 8589934592 --cpu 900000 --wall 900000 -- dump "$RW" "$REV" "$SUB" "$(cygpath -w "$OUT")" 2>&1)
echo "$RES"
echo "$RES" | grep -q '^EXIT 0 ' || { echo "FAIL: reader did not finish"; exit 1; }
SPEC="$REV"; [ -n "$SUB" ] && SPEC="$REV:$SUB"
git -C "$ROOT" ls-tree -r -z "$SPEC" > "$WORK/ls.expected"
FAIL=0
cmp "$WORK/ls.expected" "$OUT/ls.txt" && echo "listing equals git ls-tree -r ($(tr -cd '\0' < "$WORK/ls.expected" | wc -c) entries)" || FAIL=1
# blob ids of the listing, in order (gitlinks are not blobs)
tr '\0' '\n' < "$WORK/ls.expected" | awk -F'[ \t]' '$2=="blob"{print $3}' > "$WORK/ids"
git -C "$ROOT" cat-file --batch < "$WORK/ids" > "$WORK/blobs.expected"
cmp "$WORK/blobs.expected" "$OUT/blobs.bin" && echo "blobs equal git cat-file ($(wc -l < "$WORK/ids") blobs, $(stat -c %s "$OUT/blobs.bin") bytes)" || FAIL=1
[ $FAIL = 0 ] && echo "OK" || echo "FAIL"
exit $FAIL
