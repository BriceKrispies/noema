#!/usr/bin/env bash
# The SQL parse pass between two derives (NM-30; owner decision on the NM-22 open points). Rules find the SQL texts a
# program hands to a database (rules/common/sql.dl's `sql_text`, bound per library in rules/<lang>/sql-*.dl); the pure
# evaluator cannot parse SQL, so this script does, with the pinned grammar of plugins/sql (tree-sitter-sequel 0.3.13,
# `nsyn-export tree --grammar sql`), and commits what each text touches as `sql_touch(Text, Kind, Name)` rows. The
# second derive joins them into table_read, table_write, table_define and proc_call.
#
#   plugins/sql/touch.sh DB REPO [DERIVE-ARGS...]
#     1. noema-query derive (pass 1: commits the sql_text rows)
#     2. reads sql_text (`noema-query rows sql_text`) and each text's site
#     3. parses every distinct text and writes OUT/sql-touch.tsv: one `row sql_touch` line per touch, at the text's
#        first site
#     4. commits it, then runs derive again with DERIVE-ARGS (e.g. --check or --write-expected)
#
# What a parse gives, per text (Kind, Name):
#   statement  the kind of each statement (select, insert, update, delete, create_table, exec ...)
#   write      the target of INSERT INTO, UPDATE and DELETE FROM
#   define     the object of a CREATE, ALTER or DROP
#   read       every other table reference (FROM, JOIN, subqueries), CTE names left out
#   proc       the procedure of `EXEC[UTE] name`; the pinned grammar has no EXEC statement, so this one form is read
#              from the text's first two words
#   error      the grammar's ERROR and MISSING nodes, counted: the touches are still taken from the well-formed table
#              references, and the rules report the statement as partial
#   unparsed   nothing the grammar could read as a statement
# A hole of the folded text (`{}`, a `{N}` placeholder) is parsed as an identifier; a table named by one is `{}`.
# `$name` parameters (SQLite) are read as `@name`. Temporary tables (`#t`) and table variables (`@t`) are not tables.
# Every program runs under the sandbox launcher (plugins/syntax/scripts/sandboxed.sh).
set -euo pipefail
cd "$(dirname "$0")/../.."
REPO_DIR="$PWD"
DB="$1"; R="$2"; shift 2
S=plugins/syntax/scripts/sandboxed.sh
RULES="$(cygpath -w "$REPO_DIR/rules")"
WORK="$REPO_DIR/out/sql-touch"
rm -rf "$WORK"; mkdir -p "$WORK/t"
DBDIR="$(cd "$(dirname "$DB")" && pwd)"
DBW="$(cygpath -w "$DBDIR/$(basename "$DB")")"
q() { bash "$S" noema-query --rw "$DBDIR" --ro "$WORK" --ro rules -- --db "$DBW" "$@" 2>&1 | { grep -v '^EXIT' || true; }; }

echo "== pass 1: derive"
q derive --repo "$R" --rules "$RULES" | tail -3

echo "== candidate texts"
q --repo "$R" rows sql_text > "$WORK/texts.tsv"
q --repo "$R" datalog -e 'p(S, F, A, B) :- sql_text(_, _, _, S), node(S, _, F, A, B). ? p(S, F, A, B).' \
  | grep -v '^###\|^(' > "$WORK/sites.tsv" || true
# text (escaped) TAB path TAB site, the first site of each text
awk -F'\t' 'NR == FNR { f[$1] = $2; a[$1] = $3; b[$1] = $4; next }
  ($4 in f) && $3 != "proc" { print $2 "\t" f[$4] "\tb" a[$4] "-" b[$4] }' "$WORK/sites.tsv" "$WORK/texts.tsv" \
  | sort -t$'\t' -k1,1 -k2,2 -k3,3 | awk -F'\t' '!seen[$1]++' > "$WORK/first.tsv"
echo "$(wc -l < "$WORK/first.tsv" | tr -d ' ') distinct texts"

# the touches of one parse tree (stdin) of the SQL file $1: Kind TAB Name lines
touches() {
  LC_ALL=C awk -v BINMODE=3 -v sqlf="$1" '
    BEGIN { RS = "^$"; getline src < sqlf; close(sqlf); RS = "\n" }
    {
      match($0, /^ */); d = RLENGTH / 2
      line = substr($0, RLENGTH + 1); split(line, w, " ")
      k[NR] = w[1]; split(w[2], r, "\\.\\."); lo[NR] = r[1]; hi[NR] = r[2]
      par[NR] = (d > 0) ? st[d - 1] : 0; st[d] = NR; nn = NR
    }
    function txt(i) { return substr(src, lo[i] + 1, hi[i] - lo[i]) }
    function firstkid(i, kind,   j) { for (j = i + 1; j <= nn; j++) if (par[j] == i && k[j] == kind) return j; return 0 }
    function name(i,   t) { t = txt(i); if (t == "noema_hole") return "{}"; return t }
    END {
      errs = 0; ewhat = ""
      for (i = 1; i <= nn; i++) {
        if (k[i] == "ERROR" || k[i] == "MISSING") { errs++; if (length(ewhat) < 80) ewhat = ewhat (ewhat == "" ? "" : ", ") "\"" txt(i) "\"" }
        if (k[i] == "cte") { c = firstkid(i, "identifier"); if (c) cte[tolower(txt(c))] = 1 }
      }
      for (i = 1; i <= nn; i++) {
        p = par[i]
        if (k[p] == "statement" && k[i] != "cte" && k[i] !~ /^keyword_/ && !said[p]++) print "statement\t" k[i]
        if (k[i] == "insert") { o = firstkid(i, "object_reference"); if (o) tgt[o] = "write" }
        if (k[i] == "update") { rl = firstkid(i, "relation"); if (rl) { o = firstkid(rl, "object_reference"); if (o) tgt[o] = "write" } }
        if (k[i] == "delete" && k[p] == "statement") { f = firstkid(p, "from"); if (f) { o = firstkid(f, "object_reference"); if (o) tgt[o] = "write" } }
        if (k[i] ~ /^(create|alter|drop)_/) { o = firstkid(i, "object_reference"); if (o) tgt[o] = "define" }
        if (k[i] == "relation") { o = firstkid(i, "object_reference"); if (o && !(o in tgt)) rd[o] = 1 }
      }
      for (o in tgt) { nm = name(o); if (nm !~ /^[#@]/) print tgt[o] "\t" nm }
      for (o in rd) { if (o in tgt) continue; nm = name(o); if (nm ~ /^[#@]/ || (tolower(nm) in cte)) continue; print "read\t" nm }
      if (errs > 0) print "error\t" errs " ERROR or MISSING node(s) in tree-sitter-sequel 0.3.13: " ewhat
    }' | sort -u
}

echo "== parse"
: > "$WORK/sql-touch.tsv"
i=0
while IFS=$'\t' read -r etext path site; do
  i=$((i + 1))
  text="$(printf '%s' "$etext" | perl -pe 's/\\(.)/$1 eq "n" ? "\n" : $1 eq "t" ? "\t" : $1/ge')"
  f="$WORK/t/$i.sql"
  printf '%s' "$text" | perl -0777 -pe 's/\{\d*\}/noema_hole/g; s/\$([A-Za-z_]\w*)/\@$1/g' > "$f"
  first="$(tr 'a-z' 'A-Z' < "$f" | awk '{ for (j = 1; j <= NF; j++) { printf "%s ", $j; if (++c == 2) exit } }')"
  out="$WORK/t/$i.touch"
  case "$first" in
    EXEC\ *|EXECUTE\ *)
      { printf 'statement\texec\n'; printf 'proc\t%s\n' "$(awk '{ print $2; exit }' "$f")"; } > "$out" ;;
    *)
      bash "$S" nsyn --ro "$WORK" -- tree --grammar sql --file "$(cygpath -w "$f")" 2>/dev/null | { grep -v '^EXIT' || true; } > "$f.tree"
      touches "$f" < "$f.tree" > "$out"
      grep -q '^statement' "$out" || printf 'unparsed\tthe pinned grammar reads no statement in the text\n' > "$out" ;;
  esac
  while IFS=$'\t' read -r kind name; do
    printf 'row\tsql_touch\t%s\t%s\t%s\t%s\t%s\n' "$etext" "$kind" "$name" "$path" "$site" >> "$WORK/sql-touch.tsv"
  done < "$out"
done < "$WORK/first.tsv"
echo "$(wc -l < "$WORK/sql-touch.tsv" | tr -d ' ') sql_touch rows"
q commit-facts --repo "$R" "$(cygpath -w "$WORK/sql-touch.tsv")" | tail -1

echo "== pass 2: derive $*"
# the launcher reports the exit code as a line, so a failure or a drift under --check is read from the output
RG=--ro; for a in "$@"; do [ "$a" = --write-expected ] && RG=--rw; done
P2="$(bash "$S" noema-query --rw "$DBDIR" --ro "$WORK" "$RG" rules -- --db "$DBW" derive --repo "$R" --rules "$RULES" "$@" 2>&1 || true)"
grep -v '^EXIT' <<< "$P2" || true
if grep -q '^DRIFT' <<< "$P2" || grep -qP '^EXIT (?!0 )' <<< "$P2"; then echo "touch.sh: pass 2 failed or drifted" >&2; exit 1; fi
