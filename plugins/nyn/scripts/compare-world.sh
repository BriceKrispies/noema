#!/usr/bin/env bash
# Compares two bake output trees file by file by SHA-256 (WG-6470): identical, different, missing (in the new tree), extra.
#
#   plugins/nyn/scripts/compare-world.sh REF_DIR NEW_DIR [REPORT.tsv]
#
# Paths are compared relative to each directory; the step logs (NN-*.log, .err, .exit, .ntel telemetry, times.txt) are listed too, as `log`
# class, since they carry timings and so are never expected to be identical.  Exit 0 when every non-log file is identical.
set -u
REF="$1"; NEW="$2"; REP="${3:-}"; [ -n "$REP" ] || { TMPD="$(mktemp -d)"; REP="$TMPD/report.tsv"; SHOW=1; }
hashes() { (cd "$1" && find . -type f | LC_ALL=C sort | while read -r f; do printf '%s\t%s\n' "$(sha256sum "$f" | cut -d' ' -f1)" "${f#./}"; done); }
H="${REF_HASHES:-}"
if [ -n "$H" ] && [ -f "$H" ]; then cp "$H" "$REP.ref"; else hashes "$REF" > "$REP.ref"; [ -n "$H" ] && cp "$REP.ref" "$H"; fi
hashes "$NEW" > "$REP.new"
awk -F'\t' '
  function cls(p) { return (p ~ /(^|\/)[0-9][0-9]-[a-z_0-9]*\.(log|err|exit|ntel)$/ || p ~ /(^|\/)times\.txt$/) ? "log" : "data" }
  NR==FNR { r[$2]=$1; next }
  { n[$2]=$1 }
  END {
    for (p in r) { c = cls(p)
      if (!(p in n)) print "missing\t" c "\t" p
      else if (n[p] == r[p]) print "identical\t" c "\t" p
      else print "different\t" c "\t" p }
    for (p in n) if (!(p in r)) print "extra\t" cls(p) "\t" p
  }' "$REP.ref" "$REP.new" | LC_ALL=C sort -k3 > "$REP"
awk -F'\t' '{k=$1 "\t" $2; c[k]++} END {for (k in c) print c[k] "\t" k}' "$REP" | sort -k2 >&2
[ "${SHOW:-0}" = 1 ] && cat "$REP"
! awk -F'\t' '$2=="data" && $1!="identical"{bad=1} END{exit bad?0:1}' "$REP"
