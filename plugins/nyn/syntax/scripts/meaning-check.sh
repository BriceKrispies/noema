#!/usr/bin/env bash
# Meaning check (WG-6480): for each tool, the canonical sources' NMIR with positions mapped back against the NMIR of the
# original sources, under the sandbox.  Usage: meaning-check.sh ORIGNMIRDIR CANONNMIRDIR ORIGTREE CANONTREE OUTLOG TOOL...
set -u
cd "$(dirname "$0")/../../../.."
on="$1"; cn="$2"; ot="$3"; ct="$4"; log="$5"; shift 5
: > "$log"
for t in "$@"; do
  echo "== $t" >> "$log"
  a=$(sha256sum "$on/$t/$t.nmir" | cut -d' ' -f1); b=$(sha256sum "$cn/$t/$t.nmir" | cut -d' ' -f1)
  echo "NMIR sha256 original $a canonical $b raw-identical=$([ "$a" = "$b" ] && echo yes || echo no)" >> "$log"
  scripts/rustmir-sandboxed.sh noema-nyn-syntax --ro "$on" --ro "$cn" --ro "$ot" --ro "$ct" -- nmir-remap "$on/$t/$t.nmir" "$cn/$t/$t.nmir" "$ot" "$ct" "tools/$t" 2>&1 | cut -c1-400 >> "$log"
done
