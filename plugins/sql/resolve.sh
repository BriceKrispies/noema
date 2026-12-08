#!/usr/bin/env bash
# SQL string resolution (WG-6552, owner decision: the input is not rewritten). Every SQL string literal of a corpus Rust
# or C# file is found by its tree-sitter span (nsyn-export tree; the literal's text is the tree node's bytes, unwrapped as
# the language reads it). SQLite is the oracle for what the statement uses: the pinned sqlite3 CLI (3.44.4) under the
# sandbox launcher runs `EXPLAIN` on the statement against a database built from corpus/db/schema.sql, and reads
#   - the tables and indexes it opens (OpenRead/OpenWrite) by root page, named from sqlite_schema;
#   - the columns it reads (Column p1 p2: cursor p1 of the object, column p2 by pragma_table_info/index_info);
#   - the columns a statement writes (the INSERT list and UPDATE SET fields, which the tree-sitter tree names): each
#     one is probed with `EXPLAIN SELECT "col" FROM "table"`, and sqlite's answer decides whether the column exists.
# Views are expanded by sqlite, so the objects reported are the base tables and indexes it reads. A statement sqlite
# refuses is refused by its message. A format template (`{name}`) has no fixed text and is refused by name.
# The `?N` placeholders are not rewritten: sqlite compiles them. The tree-sitter ERROR count is recorded as a grammar note.
#
#   plugins/sql/resolve.sh        print the resolution; compare with plugins/sql/expected/resolve.txt
set -eu
cd "$(dirname "$0")/../.."
REPO="$PWD"
SB="$REPO/.lake/build/bin/noema-sandbox-demo.exe"
EXP="$REPO/plugins/syntax/exporter/target/release/nsyn-export.exe"
SQLITE="${SQLITE:-/c/android/android-sdk/platform-tools/sqlite3.exe}"
CORPUS="$REPO/corpus"
WORK="$REPO/out/sql-resolve"
rm -rf "$WORK"; mkdir -p "$WORK/lit"
LIMITS=(--mem 8000000000 --wall 120000 --cpu 120000)
w() { cygpath -w "$1"; }
LAST="$WORK/last.out"

# sb STDIN-FILE EXE ARGS...: runs EXE sandboxed (writable WORK, readable CORPUS); stdout to $LAST, stderr to $LAST.err
sb() {
  local stdin="$1"; shift
  local -a a=("$SB" "$(w "$1")"); shift
  [ -n "$stdin" ] && a+=(--stdin "$(w "$stdin")")
  a+=("${LIMITS[@]}" --grant-w "$(w "$WORK")" --grant-r "$(w "$CORPUS")" -- "$@")
  "${a[@]}" < "${stdin:-/dev/null}" > "$LAST" 2> "$LAST.err" || true
  sed -i '/^EXIT /d' "$LAST"
}

# the schema database: the pinned CLI reads corpus/db/schema.sql (the final layout, as the oracle does)
printf '.read %s\n' "$(w "$CORPUS/db/schema.sql")" > "$WORK/build.sql"
sb "" "$SQLITE" "$(w "$WORK/schema.db")" ".read $(w "$CORPUS/db/schema.sql")"
DB="$WORK/schema.db"

# the sqlite_schema catalogue: root pages, names and types; the columns of tables and indexes
cat > "$WORK/catalogue.sql" <<'SQL'
.mode list
.separator "\t"
SELECT 'R', rootpage, type, name FROM sqlite_schema WHERE rootpage > 0;
SELECT 'N', type, name FROM sqlite_schema;
SELECT 'C', s.name, p.cid, p.name FROM sqlite_schema s, pragma_table_info(s.name) p WHERE s.type = 'table';
SELECT 'X', s.name, x.seqno, x.name FROM sqlite_schema s, pragma_index_info(s.name) x WHERE s.type = 'index';
SQL
sb "" "$SQLITE" -readonly "$DB" ".read $(w "$WORK/catalogue.sql")"
cp "$LAST" "$WORK/catalogue.tsv"

# probe NAME: sqlite's answer on one EXPLAIN; prints the output, returns non-zero when sqlite refuses
probe() { # sql-text
  local script="$WORK/probe.sql"
  printf '.explain off
.headers on
.mode list
.separator "	"
EXPLAIN %s;
' "$1" > "$script"
  sb "" "$SQLITE" -readonly -bail "$DB" ".read $(w "$script")"
  if [ -s "$LAST.err" ] || ! grep -q '^addr' "$LAST"; then
    head -1 "$LAST.err" | sed 's/^Error: //' >&2 || true
    return 1
  fi
  cat "$LAST"
}

# the literals: (language, file, range, kind) from the tree-sitter tree, each unwrapped and written to WORK/lit
: > "$WORK/literals.tsv"
cd corpus
for lang in rust csharp; do
  case "$lang" in rust) ext='*.rs'; kinds='string_literal|raw_string_literal' ;; csharp) ext='*.cs'; kinds='string_literal|verbatim_string_literal|raw_string_literal' ;; esac
  for f in $(git ls-files "$ext" | sort); do
    "$EXP" tree --grammar "$lang" --file "$f" 2>/dev/null \
      | sed -E 's/^ *//' \
      | grep -E "^($kinds) [0-9]+\.\.[0-9]+ " \
      | while read -r kind range _; do
          s="${range%%..*}"; e="${range##*..}"
          id="$lang-$(echo "$f" | tr '/' '_')-$s"
          raw="$WORK/lit/$id.raw"
          tail -c +$((s+1)) "$f" | head -c $((e-s)) > "$raw"
          case "$kind" in
            string_literal|verbatim_string_literal) body="$(perl -0777 -pe 's/^@?"//; s/"\z//; s/\\n\s*//g' "$raw")" ;;
            raw_string_literal) case "$(head -c 1 "$raw")" in
              r) body="$(perl -0777 -pe 's/^r#*"//; s/"#*\z//' "$raw")" ;;
              *) body="$(perl -0777 -pe 's/^"""//; s/"""\z//' "$raw")" ;;
            esac ;;
          esac
          head_text="$(printf '%s' "$body" | perl -0777 -pe 's/^\s+//' | head -c 7 | tr 'a-z' 'A-Z')"
          case "$head_text" in SELECT*|INSERT*|UPDATE*|DELETE*) ;; *) continue ;; esac
          sql="$WORK/lit/$id.sql"
          printf '%s' "$(printf '%s' "$body" | perl -0777 -pe 's/\A\s+//; s/\s+\z//')" > "$sql"
          printf '%s\t%s\t%s\t%s\t%s\n' "$id" "$lang" "$f" "$range" "$kind" >> "$WORK/literals.tsv"
        done
  done
done
cd "$REPO"

# controls: sqlite must refuse a column the table does not have, and accept one it has (else the probe means nothing)
if probe 'SELECT "tools"."no_such_column" FROM "tools"' > /dev/null 2>&1; then echo 'control failed: sqlite accepted a missing column' >&2; exit 1; fi
probe 'SELECT "tools"."retired" FROM "tools"' > /dev/null 2>&1 || { echo 'control failed: sqlite refused an existing column' >&2; exit 1; }

# the tree-sitter names of the columns a statement writes: "table<TAB>col" per line. INSERT: the identifiers of the
# column list and its object_reference table; UPDATE: the identifiers of the SET fields and the relation table.
written() { # tree text on stdin
  awk -F'\t' '
    function ind(s) { match(s, /^ */); return RLENGTH }
    /^ *insert / { ins = 1; upd = 0; tbl = ""; next }
    /^ *update / { upd = 1; ins = 0; tbl = ""; next }
    ins && /object_reference/ && tbl == "" { t = $0; sub(/^ *object_reference [0-9.]+ "/, "", t); sub(/"$/, "", t); tbl = t; next }
    upd && /^ *relation / { rel = ind($0); want = 1; next }
    upd && want && /object_reference/ && ind($0) == rel + 2 { t = $0; sub(/^ *object_reference [0-9.]+ "/, "", t); sub(/"$/, "", t); tbl = t; want = 0; next }
    ins && /^ *column / { col = ind($0); wc = 1; next }
    ins && wc && /identifier/ && ind($0) == col + 2 { c = $0; sub(/^ *identifier [0-9.]+ "/, "", c); sub(/"$/, "", c); print tbl "\t" c; wc = 0; next }
    upd && /^ *assignment / { asg = ind($0); wf = 1; next }
    upd && wf && /^ *field / && ind($0) == asg + 2 { f = ind($0); wi = 1; next }
    upd && wi && /identifier/ && ind($0) == f + 2 { c = $0; sub(/^ *identifier [0-9.]+ "/, "", c); sub(/"$/, "", c); print tbl "\t" c; wi = 0; next }
  ' 
}

: > "$WORK/resolve.tsv"
while IFS=$'\t' read -r id lang file range kind; do
  sql="$WORK/lit/$id.sql"
  first="$(head -c 7 "$sql" | tr 'a-z' 'A-Z' | awk '{print $1}')"
  if grep -qF '{' "$sql"; then
    printf '%s\t%s\t%s\t%s\tREFUSED\t%s\t%s\t%s\t%s\n' "$lang" "$file" "$range" "$first" "format template (its text is built at run time)" "-" "-" "-" >> "$WORK/resolve.tsv"
    continue
  fi
  if ! explained="$(probe "$(cat "$sql")" 2> "$WORK/err.txt")"; then
    printf '%s\t%s\t%s\t%s\tREFUSED\tsqlite: %s\t-\t-\t-\n' "$lang" "$file" "$range" "$first" "$(head -1 "$WORK/err.txt")" >> "$WORK/resolve.tsv"
    continue
  fi
  printf '%s\n' "$explained" > "$WORK/explain-$id.txt"
  # the sqlite_schema objects the program opens, and the columns it reads
  read_out="$(printf '%s\n' "$explained" | awk -F'\t' -v cat="$WORK/catalogue.tsv" '
    BEGIN {
      while ((getline line < cat) > 0) {
        n = split(line, f, "\t")
        if (f[1] == "R") { rtype[f[2]] = f[3]; rname[f[2]] = f[4] }
        else if (f[1] == "C" || f[1] == "X") { colname[f[2] SUBSEP f[3]] = f[4] }
      }
    }
    $0 ~ /^addr/ { next }
    $2 == "OpenRead" || $2 == "OpenWrite" { obj[$3] = $4; if (!(($4) in seen)) { seen[$4] = 1; print "OBJ\t" rtype[$4] "\t" rname[$4] } }
    $2 == "Column" { o = obj[$3]; c = colname[rname[o] SUBSEP $4]; if (c != "") print "COL\t" rname[o] "." c }
  ' | sort -u)"
  objects="$(printf '%s\n' "$read_out" | awk -F'\t' '$1=="OBJ"{printf "%s:%s ", $2, $3}' | sed 's/ $//')"
  reads="$(printf '%s\n' "$read_out" | awk -F'\t' '$1=="COL"{print $2}' | sort -u | paste -sd, -)"
  if [ -z "$objects" ]; then
    printf '%s\t%s\t%s\t%s\tREFUSED\tsqlite opens no table or index\t-\t-\t-\n' "$lang" "$file" "$range" "$first" >> "$WORK/resolve.tsv"
    continue
  fi
  # the written columns (tree-sitter names), each confirmed by sqlite
  writes=""; bad=""
  while IFS=$'\t' read -r wt wc; do
    [ -z "$wc" ] && continue
    if probe "SELECT \"$wt\".\"$wc\" FROM \"$wt\"" > /dev/null 2>&1; then writes="$writes$wt.$wc,"; else bad="$bad$wt.$wc,"; fi
  done < <("$EXP" tree --grammar sql --file "$sql" 2>/dev/null | written)
  writes="$(echo "$writes" | sed 's/,$//')"
  treeerr="$("$EXP" tree --grammar sql --file "$sql" 2>/dev/null | grep -c 'ERROR\|MISSING' || true)"
  if [ -n "$bad" ]; then
    printf '%s\t%s\t%s\t%s\tREFUSED\tsqlite: no column %s\t%s\t%s\t%s\n' "$lang" "$file" "$range" "$first" "${bad%,}" "$objects" "$reads" "$writes" >> "$WORK/resolve.tsv"
    continue
  fi
  printf '%s\t%s\t%s\t%s\tLINKED\t%s\t%s\t%s\ttree-sitter ERROR nodes: %s\n' "$lang" "$file" "$range" "$first" "$objects" "${reads:--}" "${writes:--}" "$treeerr" >> "$WORK/resolve.tsv"
done < "$WORK/literals.tsv"
sort "$WORK/resolve.tsv" > "$REPO/plugins/sql/expected/resolve.txt"
# the statement texts the resolution was made from (the tree-sitter node bytes, unwrapped), one per line
while IFS=$'	' read -r id lang file range kind; do
  printf '%s	%s
' "$lang-$file-$range" "$(tr '
' ' ' < "$WORK/lit/$id.sql")"
done < "$WORK/literals.tsv" | sort > "$REPO/plugins/sql/expected/resolve-statements.txt"
# the tables each statement opens for writing (sqlite's OpenWrite on the table's root page, triggers included), one line per
# statement: `<lang>-<file>-<range>` TAB the table names (WG-6596: a write is told from a read by the opcode, not by the keyword)
while IFS=$'	' read -r id lang file range kind; do
  [ -f "$WORK/explain-$id.txt" ] || continue
  w="$(awk -F'	' -v cat="$WORK/catalogue.tsv" 'BEGIN { while ((getline line < cat) > 0) { n = split(line, f, "	"); if (f[1] == "R" && f[3] == "table") rname[f[2]] = f[4] } }
    $2 == "OpenWrite" && ($4 in rname) { print rname[$4] }' "$WORK/explain-$id.txt" | sort -u | paste -sd' ' -)"
  printf '%s	%s
' "$lang-$file-$range" "$w"
done < "$WORK/literals.tsv" | sort > "$REPO/plugins/sql/expected/resolve-writes.txt"
echo "resolved: $(wc -l < "$REPO/plugins/sql/expected/resolve.txt" | tr -d ' ') literals"
