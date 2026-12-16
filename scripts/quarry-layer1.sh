#!/usr/bin/env bash
# Layer 1 of the Quarry corpus in a fresh store (WG-6596): the lossless syntax of every tracked file of corpus/, the same
# ingest `noema-syntax commit` does for every codebase. Every program runs under the sandbox (8 GB cap, wall limit).
#   scripts/quarry-layer1.sh OUTDIR     (OUTDIR must not exist; the store is OUTDIR/quarry.db, repository name `quarry`)
# CORPUS (default corpus) names another checkout's corpus folder below the repository, e.g. a patched one (NM-33).
# Needs: lake build noemasyntax noemasandboxdemo; plugins/syntax/exporter built (cargo build --release --offline).
set -euo pipefail
cd "$(dirname "$0")/.."
[ $# -eq 1 ] && [ ! -e "$1" ] || { echo "usage: $0 OUTDIR (not existing)" >&2; exit 2; }
OUT="$1"; mkdir -p "$OUT/kinds"
W="$(pwd -W)"; O="$W/$OUT"
S=plugins/syntax/scripts/sandboxed.sh
C="${CORPUS:-corpus}"
REV="$(git -C "$C" rev-parse HEAD)"
( cd "$C" && git ls-files -s -z ) > "$OUT/lsfiles.bin"
( cd "$C" && git ls-files ) | LC_ALL=C sort > "$OUT/files.txt"
for g in bash css csharp go html javascript json markdown python rust sql toml tsx typescript xml yaml; do
  bash $S nsyn --rw "$OUT/kinds" -- kinds --grammar $g | grep -P '^\d+\t' > "$OUT/kinds/$g.tsv"
done
bash $S nsyn --ro "$C" --rw "$OUT" -- bundle --base "$W/$C" --out "$O/quarry.nsyb" --refusals "$O/refusals.tsv" --list "$O/files.txt"
NOEMA_WALL_MS=1200000 bash $S noema-syntax --ro "$C" --ro "$OUT" --rw "$OUT" -- commit --db "$O/quarry.db" --repo quarry --commit "$REV" \
  --base "$W/$C" --files "$O/lsfiles.bin" --bundle "$O/quarry.nsyb" --refusals "$O/refusals.tsv" --kinds "$O/kinds" --batch 50
