#!/usr/bin/env bash
# Runs the pinned CPython 3.10.6 (`python -I`) under the sandbox with an 8 GB memory cap and a wall limit (WG-6551).
# Usage: plugins/python/scripts/pyrun.sh [--ro DIR]... [--rw DIR]... -- SCRIPT [ARGS]...
# Build the staged runtime first with make-runtime.ps1 (out/pyrt/). Read access: the directories named by --ro (the
# script's own directory is included by the caller); write access: those named by --rw. NOEMA_WALL_MS sets the wall
# limit in milliseconds (default 600000); NOEMA_CPU_MS the CPU limit (default 1800000).
set -euo pipefail
cd "$(dirname "$0")/../../.."
win() { cygpath -w "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
rt=out/pyrt
[ -f "$rt/python310.zip" ] && [ -f "$rt/python310._pth" ] || { echo "run plugins/python/scripts/make-runtime.ps1 first" >&2; exit 2; }
stage=(--stage 'C:\python\python310.dll' --stage 'C:\python\python3.dll' --stage 'C:\python\vcruntime140.dll'
       --stage 'C:\python\vcruntime140_1.dll' --stage "$(win "$rt/python310.zip")" --stage "$(win "$rt/python310._pth")")
opts=()
while [ "$1" != "--" ]; do
  case "$1" in
    --ro) opts+=(--grant-r "$(win "$2")"); shift 2;;
    --rw) opts+=(--grant-w "$(win "$2")"); shift 2;;
    *) echo "unexpected $1" >&2; exit 2;;
  esac
done
shift
extra=(); [ -n "${NOEMA_PY_STAGE:-}" ] && for f in $NOEMA_PY_STAGE; do extra+=(--stage "$f"); done
exec .lake/build/bin/noema-sandbox-demo.exe 'C:\python\python.exe' "${stage[@]}" "${extra[@]}" "${opts[@]}" \
  --mem 8000000000 --cpu "${NOEMA_CPU_MS:-1800000}" --wall "${NOEMA_WALL_MS:-600000}" -- -I "$@"
