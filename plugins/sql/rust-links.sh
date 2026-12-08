#!/usr/bin/env bash
# Rust SQL-string links (WG-6552, criterion 2 part 3): every string literal (plain or raw) of a corpus Rust file whose
# text is an SQL statement is read as Rust reads it (the wrapper removed, a line continuation removed), parsed with the
# pinned SQL grammar (tree-sitter-sequel 0.3.13, nsyn-export tree --grammar sql), and its relations (the table or view
# of each `relation`, not a column alias) are linked to the schema objects of sqlite's dump of corpus/db/schema.sql
# (plugins/sql/oracle/expected/file-db_schema.txt), the objects Noema's schema meaning is checked against.
#
# Statement-level trust, as for the layer-1 SQL links: a literal whose parse has an ERROR or MISSING node is refused
# by name, and so is a literal with a format placeholder (`{name}`), since its text is not fixed. Nothing is linked from a
# refused literal.
#
#   plugins/sql/rust-links.sh     print the links; compare with plugins/sql/expected/rust-links.txt
set -eu
cd "$(dirname "$0")/../.."
EXP="$PWD/plugins/syntax/exporter/target/release/nsyn-export.exe"
WORK="$PWD/out/sql-rust"
rm -rf "$WORK"; mkdir -p "$WORK"

# the schema objects: the names of the sqlite_schema rows of type table and view (hex-decoded)
awk -F'|' '$1 == "S" { t = substr($2, 2); n = substr($3, 2); print t "\t" n }' plugins/sql/oracle/expected/file-db_schema.txt \
  | while IFS=$'\t' read -r t n; do
      tt="$(echo "$t" | xxd -r -p)"
      case "$tt" in table|view) echo "$n" | xxd -r -p; echo ;; esac
    done | sort -u > "$WORK/schema-objects.txt"

# the relations of a parse: object_reference nodes that are the child of a relation node
relations() { # tree text on stdin
  awk '
    /^ *relation / { match($0, /^ */); ind = RLENGTH; want = 1; next }
    want && /object_reference/ { match($0, /^ */); if (RLENGTH == ind + 2) { s = $0; sub(/^ *object_reference [0-9.]+ "/, "", s); sub(/"$/, "", s); print s }; want = 0 }
  ' | sort -u | paste -sd, -
}

cd corpus
for f in $(git ls-files '*.rs' | sort); do
  "$EXP" tree --grammar rust --file "$f" 2>/dev/null \
    | sed -E 's/^ *//' \
    | grep -E "^(string_literal|raw_string_literal) [0-9]+\.\.[0-9]+ " \
    | while read -r kind range _; do
        s="${range%%..*}"; e="${range##*..}"
        id="$(echo "$f.$s" | tr '/' '_')"
        raw="$WORK/$id.raw"
        tail -c +$((s+1)) "$f" | head -c $((e-s)) > "$raw"
        if [ "$kind" = string_literal ]; then
          body="$(perl -0777 -pe 's/^"//; s/"\z//; s/\\n\s*//g' "$raw")"
        else
          body="$(perl -0777 -pe 's/^r#*"//; s/"#*\z//' "$raw")"
        fi
        head_text="$(printf '%s' "$body" | perl -0777 -pe 's/^\s+//' | head -c 6 | tr 'a-z' 'A-Z')"
        case "$head_text" in SELECT*|INSERT*|UPDATE*|DELETE*) ;; *) continue ;; esac
        sql="$WORK/$id.sql"; printf '%s' "$body" > "$sql"
        if grep -q '{' "$sql"; then
          printf '%s\t%s\t%s\t-\t%s\n' "$f" "$range" "${head_text%% *}" "REFUSED: format placeholder (runtime text)"
          continue
        fi
        tree="$("$EXP" tree --grammar sql --file "$sql" 2>/dev/null)"
        errs="$(echo "$tree" | grep -c 'ERROR\|MISSING' || true)"
        if [ "$errs" -gt 0 ]; then
          printf '%s\t%s\t%s\t-\t%s\n' "$f" "$range" "${head_text%% *}" "REFUSED: statement has $errs ERROR or MISSING node(s) in tree-sitter-sequel 0.3.13"
          continue
        fi
        rels="$(echo "$tree" | relations)"
        if [ -z "$rels" ]; then
          printf '%s\t%s\t%s\t-\t%s\n' "$f" "$range" "${head_text%% *}" "REFUSED: no relation in the statement"
          continue
        fi
        missing=""
        for r in $(echo "$rels" | tr ',' ' '); do grep -qxF "$r" "$WORK/schema-objects.txt" || missing="$missing $r"; done
        if [ -n "$missing" ]; then
          printf '%s\t%s\t%s\t%s\t%s\n' "$f" "$range" "${head_text%% *}" "$rels" "REFUSED: relation not a schema object:$missing"
        else
          printf '%s\t%s\t%s\t%s\t%s\n' "$f" "$range" "${head_text%% *}" "$rels" "LINKED"
        fi
      done
done
