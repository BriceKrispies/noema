#!/usr/bin/env bash
# Config decoder check (WG-6552): for each corpus file given, the Lean decoder's canonical dump (noemadata dump) must
# equal the pinned reference parser's dump (refdump.py, under python -I) byte for byte, the reference dump must equal
# the committed expected dump (plugins/data/oracle/expected/FORMAT/NAME.txt), and print-back must be ok.
# Everything runs under the sandbox launcher with a memory cap and a wall limit (the rules of the repository).
# usage: check.sh CORPUS OUT FORMAT FILE...      (FILE relative to CORPUS; OUT must not exist yet)
set -u
[ $# -ge 4 ] || { echo "usage: check.sh CORPUS OUT FORMAT FILE..."; exit 2; }
CORPUS="$(cd "$1" && pwd)"; [ -e "$2" ] && { echo "refusing to reuse $2"; exit 2; }
mkdir -p "$2"; OUT="$(cd "$2" && pwd)"
FORMAT="$3"; shift 3
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
SB="$REPO/.lake/build/bin/noema-sandbox-demo.exe"
NOEMADATA="$REPO/.lake/build/bin/noemadata.exe"
PY="${PY:-/c/python/python.exe}"
PYHOME="$(dirname "$PY")"
LIMITS=(--mem 8000000000 --wall 120000 --cpu 120000)
w() { cygpath -w "$1"; }
LAST="$OUT/last.out"

# The stdlib zip of this Python install, staged beside a copy of python.exe (see oracle.sh).
mkdir -p "$OUT/py"
if [ ! -f "$OUT/py/python310.zip" ]; then
  (cd "$PYHOME/Lib" && 7z a -tzip -mx=3 -r "$(w "$OUT/py/python310.zip")" "*.py" encodings \
     -xr!__pycache__ -xr!test -xr!idlelib -xr!tkinter -xr!turtledemo -xr!ensurepip -xr!lib2to3 \
     -xr!site-packages -xr!pydoc_data > "$OUT/py/7z.log" 2>&1) || { echo "stdlib zip failed"; exit 1; }
  # The pinned reference parsers (pure Python): tomli 2.2.1 (TOML) and PyYAML 6.0.3 (YAML), from this install's
  # site-packages, added to the same zip so that python -I imports them from sys.path.
  (cd "$PYHOME/Lib/site-packages" && 7z a -tzip -mx=3 -r "$(w "$OUT/py/python310.zip")" tomli yaml \
     -xr!__pycache__ > "$OUT/py/7z-ref.log" 2>&1) || { echo "reference packages zip failed"; exit 1; }
fi

# pyrun ARGS...: python -I, sandboxed, reading the corpus and the oracle directory; stdout to $LAST
pyrun() {
  "$SB" "$(w "$PY")" --stage "$(w "$OUT/py/python310.zip")" --stage "$(w "$PYHOME/python310.dll")" \
    --stage "$(w "$PYHOME/python3.dll")" --stage "$(w "$PYHOME/vcruntime140.dll")" \
    --stage "$(w "$PYHOME/vcruntime140_1.dll")" --tree "DLLs/pyexpat.pyd=$(w "$PYHOME/DLLs/pyexpat.pyd")" \
    --grant-r "$(w "$CORPUS")" --grant-r "$(w "$HERE")" \
    --grant-r "$(w "$PYHOME")" --grant-w "$(w "$OUT")" "${LIMITS[@]}" -- -I "$@" > "$LAST" 2> "$LAST.err"
  RC="$(grep '^EXIT ' "$LAST" | tail -1 | awk '{print $2}')"
  sed -i '/^EXIT /d' "$LAST"
}

# leanrun ARGS...: the noemadata executable, sandboxed, reading the corpus; stdout to $LAST
leanrun() {
  "$SB" "$(w "$NOEMADATA")" --grant-r "$(w "$CORPUS")" --grant-w "$(w "$OUT")" "${LIMITS[@]}" -- "$@" > "$LAST" 2> "$LAST.err"
  RC="$(grep '^EXIT ' "$LAST" | tail -1 | awk '{print $2}')"
  sed -i '/^EXIT /d' "$LAST"
}

mkdir -p "$OUT/ref" "$OUT/lean"
all_ok=0
for rel in "$@"; do
  name="$(echo "$rel" | tr '/' '_')"
  if [ "$FORMAT" = sln ]; then
    # the .sln reference is Microsoft's parser run through the sandboxed toolchain (reference/sln/Program.cs); its
    # captured canonical dump is the reference (no Python reference for this format)
    if [ -f "$HERE/reference/sln/$name.txt" ]; then cp "$HERE/reference/sln/$name.txt" "$OUT/ref/$name.txt"; ref_rc=0
    else : > "$OUT/ref/$name.txt"; ref_rc=2; fi
  else
    pyrun "$(w "$HERE/refdump.py")" "$FORMAT" "$(w "$CORPUS/$rel")"
    cp "$LAST" "$OUT/ref/$name.txt"
    ref_rc="$RC"
  fi
  leanrun dump "$FORMAT" "$(w "$CORPUS/$rel")"
  cp "$LAST" "$OUT/lean/$name.txt"
  lean_rc="$RC"
  leanrun printback "$FORMAT" "$(w "$CORPUS/$rel")"
  pb="$(head -1 "$LAST")"
  rm -f "$LAST" "$LAST.err"

  verdict="ok"
  if ! cmp -s "$OUT/ref/$name.txt" "$OUT/lean/$name.txt" || [ "$ref_rc" != "$lean_rc" ]; then
    verdict="FAIL decoder differs from the reference (reference exit $ref_rc, decoder exit $lean_rc)"
  fi
  exp="$HERE/expected/$FORMAT/$name.txt"
  if [ -f "$exp" ] && ! cmp -s "$exp" "$OUT/ref/$name.txt"; then
    verdict="FAIL reference differs from the committed expected dump"
  elif [ ! -f "$exp" ]; then
    verdict="FAIL no committed expected dump ($exp)"
  fi
  [ "$pb" = "ok" ] || verdict="FAIL print-back: $pb"
  [ "$verdict" = "ok" ] || all_ok=1
  echo "$rel: $verdict ($(wc -l < "$OUT/lean/$name.txt" | tr -d ' ') lines)"
done
exit $all_ok
