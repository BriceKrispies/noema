#!/usr/bin/env bash
# Runs a Lean executable (by path) under the sandbox: network off, memory cap, wall limit (WG-6480).
# Usage: sbx-exe.sh EXE [--ro DIR]... [--rw DIR]... -- ARGS...   (NOEMA_MEM bytes, default 8000000000; NOEMA_WALL_MS)
set -euo pipefail
cd "$(dirname "$0")/../../../.."
win() { cygpath -w "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
T="$(cygpath -w "$(lake env printenv LEAN_SYSROOT)/bin")"
exe="$(win "$1")"; shift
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
  "${opts[@]}" --mem "${NOEMA_MEM:-8000000000}" --cpu 3000000 --wall "${NOEMA_WALL_MS:-600000}" -- "$@"
