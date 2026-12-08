#!/usr/bin/env bash
# The SQL facts of the cross-language queries (WG-6596): what each SQL string of the corpus reads and writes, as fact lines
# for `noema-query commit-facts` (Noema/Query/Facts.lean). Input is the sqlite resolution of WG-6552
# (plugins/sql/expected/resolve.txt: the tables and columns EXPLAIN reports, the columns a statement writes confirmed by sqlite)
# and which tables each statement opens for writing (expected/resolve-writes.txt: sqlite's OpenWrite, triggers included).
#   plugins/sql/facts.sh > out/sql-facts.tsv
# Per LINKED statement and table: `writes` when sqlite opens it for writing, else `reads`; per column `reads` or `writes`.
# The construct that holds the string is `@enclosing` (resolved against the stored layer-2 constructs at commit time).
# A statement that reads the whole settings table, or a key chosen at run time, is also an unknown `reads` of `setting:*`.
# A REFUSED statement (a text built at run time, a name sqlite refuses) is an unknown reading `sql.*`, with sqlite's reason.
set -eu
cd "$(dirname "$0")/../.."
R=plugins/sql/expected/resolve.txt
W=plugins/sql/expected/resolve-writes.txt
T=$'\t'
while IFS=$'\t' read -r lang file range kind status objs reads writes note; do
  site="b${range%%..*}-${range##*..}"
  if [ "$status" != LINKED ]; then
    printf 'unknown\treads\t@enclosing\tsql.*\t%s\t%s\t%s\n' "SQL statement not resolved: $objs" "$file" "$site"
    continue
  fi
  wt=" $(grep -F "$lang-$file-$range$T" "$W" | cut -f2) "
  for o in $objs; do
    case "$o" in table:*) t="${o#table:}" ;; *) continue ;; esac
    case "$wt" in *" $t "*) rel=writes ;; *) rel=reads ;; esac
    printf 'edge\t%s\t@enclosing\tsql.table:%s\tsqlite-explain\t%s\t%s\n' "$rel" "$t" "$file" "$site"
  done
  for c in $(echo "$reads" | tr ',' ' '); do
    [ "$c" = "-" ] || printf 'edge\treads\t@enclosing\tsql.column:%s\tsqlite-explain\t%s\t%s\n' "$c" "$file" "$site"
  done
  for c in $(echo "$writes" | tr ',' ' '); do
    [ "$c" = "-" ] || printf 'edge\twrites\t@enclosing\tsql.column:%s\tsqlite-explain\t%s\t%s\n' "$c" "$file" "$site"
  done
  case " $reads " in *settings.key*) printf 'unknown\treads\t@enclosing\tsetting:*\t%s\t%s\t%s\n' "the statement reads the settings table by a key that is not a literal of the statement: every setting may be read" "$file" "$site" ;; esac
done < "$R"
