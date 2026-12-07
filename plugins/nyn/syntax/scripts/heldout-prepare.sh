#!/usr/bin/env bash
# Held-out commits for the seed deltas (WG-6480): the last N commits of a nyn checkout (read-only, `git -C`) that touch
# files of the census list, oldest first; the state before the oldest as the chain's start, and per commit the new
# versions of the census files it changed.  Usage: heldout-prepare.sh REPO TIP LIST N OUTDIR
set -eu
repo="$1"; tip="$2"; list="$3"; n="$4"; out="$5"
mkdir -p "$out"
sel=()
for c in $(git -C "$repo" rev-list --no-merges "$tip" -n 400); do
  ch=$(git -C "$repo" diff-tree --no-commit-id --name-only -r "$c" | grep -Fxf <(sed 's|^\./||' "$list") || true)
  if [ -n "$ch" ]; then sel+=("$c"); fi
  [ "${#sel[@]}" -ge "$n" ] && break
done
# oldest first
rev=(); for ((i=${#sel[@]}-1; i>=0; i--)); do rev+=("${sel[$i]}"); done
first="${rev[0]}"
mkdir -p "$out/s0"
while read -r f; do
  f="${f#./}"
  mkdir -p "$(dirname "$out/s0/$f")"
  git -C "$repo" show "$first^:$f" > "$out/s0/$f.tmp" 2>/dev/null && mv "$out/s0/$f.tmp" "$out/s0/$f" || rm -f "$out/s0/$f.tmp"
done < "$list"
i=0
: > "$out/commits.txt"
for c in "${rev[@]}"; do
  i=$((i+1)); d=$(printf "%s/c%02d" "$out" "$i"); mkdir -p "$d"
  echo "c$(printf %02d $i) $c $(git -C "$repo" log -1 --format=%s "$c" | cut -c1-80)" >> "$out/commits.txt"
  for f in $(git -C "$repo" diff-tree --no-commit-id --name-only -r "$c" | grep -Fxf <(sed 's|^\./||' "$list") || true); do
    if git -C "$repo" cat-file -e "$c:$f" 2>/dev/null; then
      mkdir -p "$(dirname "$d/$f")"; git -C "$repo" show "$c:$f" > "$d/$f"
      # the previous version, for the xz baseline
      mkdir -p "$(dirname "$out/prev/c$(printf %02d $i)/$f")"; git -C "$repo" show "$c^:$f" > "$out/prev/c$(printf %02d $i)/$f" 2>/dev/null || rm -f "$out/prev/c$(printf %02d $i)/$f"
    fi
  done
done
echo "commits: ${#rev[@]}"
