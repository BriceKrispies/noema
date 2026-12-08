#!/usr/bin/env bash
# The SQL oracle (WG-6552). Runs the pinned sqlite3 CLI (3.44.4, corpus/CONTRACT.md) under the sandbox launcher and
# writes into OUT what it makes of the corpus SQL:
#   file-<name>.txt   a fresh database built from that one file alone, dumped; a file the engine refuses gives an
#                     "ERROR <message>" line instead (the migrations marked "apply: no" need the tables earlier
#                     files create, so most of them are refused on their own: that refusal is the answer)
#   applied.txt       a fresh database built from schema.sql, then the migrations marked "apply: after-schema" in
#                     the order seed.py applies them
#   seeded.txt        the database the corpus's own loader builds: tools/seed.py run with python -I. seed.py uses
#                     Python's sqlite3 module (3.37.2 on this machine, see seeded.version.txt), not the pinned CLI
# Every value is written as a type tag plus hex bytes, so the dumps are exact (see dump_sql below).
# The clock is a stated input: CLOCK (default 2026-12-08 00:00:00) replaces every 'now' in the SQL of a copy of the
# corpus (clock-corpus), and is written to clock.txt. No column is masked.
# usage: oracle.sh CORPUS OUT        (CORPUS: the corpus directory; OUT: a directory that does not exist yet)
set -u
[ $# -eq 2 ] || { echo "usage: oracle.sh CORPUS OUT"; exit 2; }
CORPUS="$(cd "$1" && pwd)"
[ -e "$2" ] && { echo "refusing to reuse $2"; exit 2; }
mkdir -p "$2"; OUT="$(cd "$2" && pwd)"
# The clock (WG-6552, owner rule: nondeterminism is a stated, recorded input). The corpus' schema and migrations
# call strftime(..., 'now'); the pinned CLI and the loader read the clock of the machine. So the oracle works on a
# copy of db/, config/ and tools/ in which every 'now' literal in the SQL is replaced by CLOCK, and CLOCK is written
# to clock.txt beside the dumps. Nothing else in the copy changes, and no column is masked.
CLOCK="${CLOCK:-2026-12-08 00:00:00}"
SOURCE_CORPUS="$CORPUS"
CORPUS="$OUT/clock-corpus"
mkdir -p "$CORPUS" && cp -r "$SOURCE_CORPUS/db" "$SOURCE_CORPUS/config" "$SOURCE_CORPUS/tools" "$CORPUS/" || exit 2
for f in "$CORPUS"/db/schema.sql "$CORPUS"/db/migrations/*.sql; do sed -i "s/'now'/'$CLOCK'/g" "$f"; done
echo "$CLOCK" > "$OUT/clock.txt"
REPO="$(cd "$(dirname "$0")/../../.." && pwd)"
SB="$REPO/.lake/build/bin/noema-sandbox-demo.exe"
SQLITE="${SQLITE:-/c/android/android-sdk/platform-tools/sqlite3.exe}"
PY="${PY:-/c/python/python.exe}"
LIMITS=(--mem 8000000000 --wall 120000 --cpu 120000)
w() { cygpath -w "$1"; }

# sb STDIN-FILE GRANT-DIR EXE ARGS...: runs EXE sandboxed (stdin from STDIN-FILE if given, writable GRANT-DIR, read
# CORPUS). Its stdout goes to $LAST, the EXIT line's code to $RC. The launcher's own EXIT line is removed.
sb() {
  local stdin="$1" grant="$2"; shift 2
  local -a a=("$SB" "$(w "$1")"); shift
  [ -n "$stdin" ] && a+=(--stdin "$(w "$stdin")")
  a+=("${LIMITS[@]}" --grant-w "$(w "$grant")" --grant-r "$(w "$CORPUS")" -- "$@")
  "${a[@]}" > "$LAST" 2> "$LAST.err"
  RC="$(grep '^EXIT ' "$LAST" | tail -1 | awk '{print $2}')"
  sed -i '/^EXIT /d' "$LAST"
}

# The dump: one record per line, fields separated by '|'. A value is '-' (NULL), 'i'<int>, 'r'<real>, 't'<hex of the
# UTF-8 bytes> or 'b'<hex>. The records: S sqlite_schema rows; C pragma table_info; F foreign_key_list; I index_list;
# X index_info (every index of every table, in order).
enc() { echo "CASE typeof($1) WHEN 'null' THEN '-' WHEN 'integer' THEN 'i'||$1 WHEN 'real' THEN 'r'||$1 WHEN 'text' THEN 't'||hex($1) ELSE 'b'||hex($1) END"; }
dump_sql() {
  echo ".mode list"
  echo ".separator |"
  echo "SELECT 'S', $(enc type), $(enc name), $(enc tbl_name), $(enc rootpage), $(enc sql) FROM sqlite_schema ORDER BY type, name;"
  echo "SELECT 'C', $(enc s.name), $(enc 'p.cid'), $(enc 'p.name'), $(enc 'p.type'), $(enc 'p."notnull"'), $(enc 'p.dflt_value'), $(enc 'p.pk') FROM sqlite_schema s, pragma_table_info(s.name) p WHERE s.type = 'table' ORDER BY s.name, p.cid;"
  echo "SELECT 'F', $(enc s.name), $(enc 'f.id'), $(enc 'f.seq'), $(enc 'f."table"'), $(enc 'f."from"'), $(enc 'f."to"'), $(enc 'f.on_update'), $(enc 'f.on_delete'), $(enc 'f."match"') FROM sqlite_schema s, pragma_foreign_key_list(s.name) f WHERE s.type = 'table' ORDER BY s.name, f.id, f.seq;"
  echo "SELECT 'I', $(enc s.name), $(enc 'l.seq'), $(enc 'l.name'), $(enc 'l."unique"'), $(enc 'l.origin'), $(enc 'l.partial') FROM sqlite_schema s, pragma_index_list(s.name) l WHERE s.type = 'table' ORDER BY s.name, l.seq;"
  echo "SELECT 'X', $(enc s.name), $(enc 'l.name'), $(enc 'x.seqno'), $(enc 'x.cid'), $(enc 'x.name') FROM sqlite_schema s, pragma_index_list(s.name) l, pragma_index_info(l.name) x WHERE s.type = 'table' ORDER BY s.name, l.seq, x.seqno;"
}

# build_and_dump NAME DUMP SQLFILE...: builds the database OUT/NAME from the SQL files in order (bail on the first
# error), then writes its dump to DUMP. A refused build is written as one "ERROR <message>" line instead.
build_and_dump() {
  local name="$1" dump="$2"; shift 2
  local db="$OUT/$name" script="$OUT/$name.build.sql" dsql="$OUT/$name.dump.sql"
  { echo ".bail on"; for f in "$@"; do cat "$f"; echo; done; } > "$script"
  { echo ".bail on"; dump_sql; } > "$dsql"
  rm -f "$db"
  sb "$script" "$OUT" "$SQLITE" "$(w "$db")"
  if [ "$RC" != "0" ]; then
    echo "ERROR $(grep -m1 -i 'error' "$LAST.err" | tr -d '\r')" > "$dump"
  else
    sb "$dsql" "$OUT" "$SQLITE" "$(w "$db")"
    mv "$LAST" "$dump"
  fi
  rm -f "$db" "$script" "$dsql" "$LAST" "$LAST.err"
}

LAST="$OUT/.last"
sb "" "$OUT" "$SQLITE" -version
echo "$(head -1 "$LAST" | tr -d '\r')" > "$OUT/engine.version.txt"; rm -f "$LAST" "$LAST.err"

# one database per corpus SQL file, each built from that file alone
for f in "$CORPUS"/db/schema.sql "$CORPUS"/db/migrations/*.sql; do
  rel="${f#$CORPUS/}"; name="$(echo "$rel" | tr '/' '_' | sed 's/\.sql$//')"
  build_and_dump "file-$name" "$OUT/file-$name.txt" "$f"
done

# schema.sql, then the migrations marked "apply: after-schema" (seed.py's rule: the marker is on the first line)
applied=("$CORPUS/db/schema.sql")
for f in "$CORPUS"/db/migrations/*.sql; do
  if head -1 "$f" | grep -q 'apply: after-schema'; then applied+=("$f"); fi
done
build_and_dump applied "$OUT/applied.txt" "${applied[@]}"

# the migration history in file-name order, every file (WG-6552: an ALTER TABLE's link is checked against the table
# after the migrations before it; the history files need their predecessors, so they run together)
history=("$CORPUS"/db/migrations/*.sql)
build_and_dump history "$OUT/history.txt" "${history[@]}"

# the corpus loader: seed.py builds its own database (python -I; its sqlite3 module is not the pinned CLI)
rm -f "$OUT/seeded.db"
# Python runs from a stdlib zip (python310.zip, built from the install's Lib by 7z into OUT/py) staged beside a copy
# of python.exe: the sandbox starts every program from a staged copy with an empty environment, so the stdlib has to
# sit beside it. sqlite3 needs its extension and sqlite3.dll staged too. -I is kept.
PYHOME="$(dirname "$PY")"
mkdir -p "$OUT/py"
if [ ! -f "$OUT/py/python310.zip" ]; then
  (cd "$PYHOME/Lib" && 7z a -tzip -mx=3 -r "$(w "$OUT/py/python310.zip")" "*.py" encodings \
     -xr!__pycache__ -xr!test -xr!idlelib -xr!tkinter -xr!turtledemo -xr!ensurepip -xr!lib2to3 \
     -xr!site-packages -xr!pydoc_data > "$OUT/py/7z.log" 2>&1) || { echo "stdlib zip failed"; exit 1; }
fi
pyrun() { # pyrun ARGS...: python -I with the staged stdlib, sandboxed (the same grants as sb)
  "$SB" "$(w "$PY")" --stage "$(w "$OUT/py/python310.zip")" --stage "$(w "$PYHOME/python310.dll")" \
    --stage "$(w "$PYHOME/python3.dll")" --stage "$(w "$PYHOME/vcruntime140.dll")" \
    --stage "$(w "$PYHOME/vcruntime140_1.dll")" --stage "$(w "$PYHOME/DLLs/sqlite3.dll")" \
    --tree "DLLs/_sqlite3.pyd=$(w "$PYHOME/DLLs/_sqlite3.pyd")" --grant-r "$(w "$CORPUS")" --grant-r "$(w "$PYHOME")" \
    --grant-w "$(w "$OUT")" "${LIMITS[@]}" -- -I "$@" > "$LAST" 2> "$LAST.err"
  RC="$(grep '^EXIT ' "$LAST" | tail -1 | awk '{print $2}')"
  sed -i '/^EXIT /d' "$LAST"
}
rm -f "$OUT/seeded.db"
pyrun "$(w "$CORPUS/tools/seed.py")" "$(w "$OUT/seeded.db")"
cp "$LAST" "$OUT/seeded.load.txt"; cp "$LAST.err" "$OUT/seeded.load.err"; rm -f "$LAST" "$LAST.err"
pyrun -c "import sys, sqlite3; print(sys.version.split()[0], 'sqlite3 module', sqlite3.sqlite_version)"
cp "$LAST" "$OUT/seeded.version.txt"; rm -f "$LAST" "$LAST.err"

if [ "$RC" = "0" ] && [ -f "$OUT/seeded.db" ]; then
  # every row of every table, in rowid order, after the schema dump; the table list is fixed by schema.sql
  { echo ".bail on"; dump_sql
    for t in "members:id,handle,display,tier,joined_at,prefs_json" \
             "tools:id,name,tool_class,location,retired,widget" \
             "reservations:id,tool_id,member_id,starts_at,ends_at,minutes,flags,fee_cents,cancelled" \
             "fee_ledger:id,reservation_id,member_id,amount_cents,recorded_at,source" \
             "maintenance_logs:id,tool_id,rule,note,logged_at" \
             "settings:key,value" \
             "audit_events:id,at,kind,payload"; do
      name="${t%%:*}"; cols="${t#*:}"; sel=""
      for c in ${cols//,/ }; do sel="$sel${sel:+, }$(enc "$c")"; done
      echo "SELECT 'R', '$name', $sel FROM $name ORDER BY rowid;"
    done; } > "$OUT/seeded.dump.sql"
  sb "$OUT/seeded.dump.sql" "$OUT" "$SQLITE" "$(w "$OUT/seeded.db")"
  mv "$LAST" "$OUT/seeded.txt"; rm -f "$LAST" "$LAST.err"
  rm -f "$OUT/seeded.db" "$OUT/seeded.dump.sql"
fi
echo "oracle written to $OUT"
