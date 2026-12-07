#!/usr/bin/env bash
# Runs noema-rust-mir (or another Lean exe of this repository) under the sandbox with an 8 GB memory cap and a
# 10 minute wall limit (WG-6440; NOEMA_WALL_MS raises it for the agreement run).  Usage: scripts/rustmir-sandboxed.sh EXE-NAME [--ro DIR] [--rw DIR]... -- ARGS...
# Read access: the directories named by --ro; write access: those named by --rw.  The exe's runtime DLLs
# are staged next to it.  Paths are converted to absolute Windows form.
set -euo pipefail
cd "$(dirname "$0")/.."
win() { cygpath -w "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
T="$(cygpath -w "$(lake env printenv LEAN_SYSROOT)/bin")"
exe="$(win ".lake/build/bin/$1.exe")"; shift
opts=()
while [ "$1" != "--" ]; do
  case "$1" in
    --ro) opts+=(--grant-r "$(win "$2")"); shift 2;;
    --rw) opts+=(--grant-w "$(win "$2")"); shift 2;;
    *) echo "unexpected $1" >&2; exit 2;;
  esac
done
shift
exec .lake/build/bin/noema-sandbox-demo.exe "$exe" \
  --stage "$T/libInit_shared.dll" --stage "$T/libleanshared.dll" --stage "$T/libleanshared_1.dll" --stage "$T/libleanshared_2.dll" \
  "${opts[@]}" --mem 8000000000 --cpu "${RUSTMIR_CPU:-1800000}" --wall "${RUSTMIR_WALL:-${NOEMA_WALL_MS:-600000}}" -- "$@"
