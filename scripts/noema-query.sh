#!/usr/bin/env bash
# Runs `noema-query` under the sandbox (8 GB cap, wall limit) over a store database (WG-6596).
#   scripts/noema-query.sh DB ARGS...      e.g. scripts/noema-query.sh out/q/quarry.db callers list_tools
# Extra read access (fact files for commit-facts): QUERY_RO="dir dir"
set -euo pipefail
cd "$(dirname "$0")/.."
DB="$1"; shift
D="$(dirname "$DB")"
ro=(); for d in ${QUERY_RO:-}; do ro+=(--ro "$d"); done
exec bash plugins/syntax/scripts/sandboxed.sh noema-query --rw "$D" "${ro[@]}" -- --db "$(cd "$D" && pwd -W)/$(basename "$DB")" "$@" | { grep -v '^EXIT' || true; }
