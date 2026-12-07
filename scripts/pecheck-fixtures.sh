#!/usr/bin/env bash
# The negative and positive fixtures of the byte-level check of executables (WG-6428).  Each program in
# examples/pecheck is built with the pinned MinGW gcc and the C backend's flags and a linker map, then
# checked with `noema-pecheck`: `ok_*` must be accepted, `bad_*` must be refused with the named rule.
# Builds nothing of Noema's own and runs none of the programs.  Needs `lake build noemapecheck`.
#
#   scripts/pecheck-fixtures.sh [OUTDIR]       (default out/pecheck)
set -u
cd "$(dirname "$0")/.." || exit 2
OUT="${1:-out/pecheck}"
GCC="${NOEMA_PINNED_GCC:-C:/ProgramData/mingw64/mingw64/bin/gcc.exe}"
CHECK=".lake/build/bin/noema-pecheck.exe"
[ -x "$CHECK" ] || { echo "missing $CHECK (lake build noemapecheck)"; exit 2; }
mkdir -p "$OUT"
FLAGS="-O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11 -w -fno-use-linker-plugin -Wl,--no-insert-timestamp"
fail=0
# name | extra link flags | expected: accepted, or the rule the refusal must name
while IFS='|' read -r name extra want; do
  src="examples/pecheck/$name.c"
  exe="$OUT/$name.exe"
  map="$OUT/$name.map"
  "$GCC" $FLAGS -I examples/pecheck "$src" -o "$exe" -Wl,-Map,"$map" $extra -luser32 -lgdi32 -luserenv -ladvapi32 2> "$OUT/$name.gcc.log" \
    || { echo "FAIL $name: gcc failed (see $OUT/$name.gcc.log)"; fail=1; continue; }
  if [ "$want" = accepted ]; then
    "$CHECK" --policy c-backend --exe "$exe" --map "$map" --json "$OUT/$name.json" > "$OUT/$name.txt" \
      && echo "PASS $name: accepted" || { echo "FAIL $name: expected accepted"; sed -n 1,6p "$OUT/$name.txt"; fail=1; }
  else
    "$CHECK" --policy c-backend --exe "$exe" --map "$map" --json "$OUT/$name.json" --expect-refused "$want" > "$OUT/$name.txt" \
      && echo "PASS $name: refused with [$want]" || { echo "FAIL $name: expected refusal [$want]"; sed -n 1,6p "$OUT/$name.txt"; fail=1; }
  fi
done <<'LIST'
ok_clean||accepted
ok_executor||accepted
ok_broker||accepted
bad_hidden_import||hidden-os-import
bad_getprocaddress||dynamic-resolution
bad_wx_section||writable-executable-section
bad_virtualprotect||executable-memory
bad_syscall||syscall-instruction
bad_entry|-Wl,-e,evil_start|entry-point
bad_broker_program_call||hidden-os-import
bad_broker_resolution||dynamic-resolution
LIST
exit $fail
