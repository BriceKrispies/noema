#!/usr/bin/env bash
# Runs a built program of the syntax plugins under the sandbox with an 8 GB memory cap and a wall limit (WG-6475).
# Usage: plugins/syntax/scripts/sandboxed.sh (nsyn|NAME) [--ro DIR]... [--ro-tree DIR]... [--rw DIR]... -- ARGS...
#   nsyn  the exporter (plugins/syntax/exporter/target/release/nsyn-export.exe), a native program
#   NAME  a Lean executable of this repository (.lake/build/bin/NAME.exe), its runtime DLLs staged next to it
# Read access: the directories named by --ro; write access: those named by --rw.  --ro-tree DIR reads a large tree
# through a tree grant (WG-6713): granted once, kept, and reused by every later launch, instead of an ACL change per
# launch; `noema-sandbox-demo --tree-revoke DIR` takes it away.  NOEMA_WALL_MS sets the wall limit
# in milliseconds (default 600000).  NOEMA_LAUNCHER_TELEMETRY=PATH records the launcher's own trace (WG-6711: the job's
# CPU, peak memory, wall and the limits hit, kept even when the program is killed at a limit).
set -euo pipefail
cd "$(dirname "$0")/../../.."
win() { cygpath -w "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
which="$1"; shift
stage=()
if [ "$which" = nsyn ]; then
  exe="$(win plugins/syntax/exporter/target/release/nsyn-export.exe)"
else
  T="$(cygpath -w "$(lake env printenv LEAN_SYSROOT)/bin")"
  exe="$(win ".lake/build/bin/$which.exe")"
  stage=(--stage "$T/libInit_shared.dll" --stage "$T/libleanshared.dll" --stage "$T/libleanshared_1.dll" --stage "$T/libleanshared_2.dll")
fi
opts=()
while [ "$1" != "--" ]; do
  case "$1" in
    --ro) opts+=(--grant-r "$(win "$2")"); shift 2;;
    --ro-tree) opts+=(--grant-tree-r "$(win "$2")"); shift 2;;
    --rw) opts+=(--grant-w "$(win "$2")"); shift 2;;
    *) echo "unexpected $1" >&2; exit 2;;
  esac
done
shift
if [ -n "${NOEMA_LAUNCHER_TELEMETRY:-}" ]; then opts+=("--telemetry=$NOEMA_LAUNCHER_TELEMETRY"); fi
exec .lake/build/bin/noema-sandbox-demo.exe "$exe" "${stage[@]}" "${opts[@]}" \
  --mem 8000000000 --cpu "${SYNTAX_CPU:-1800000}" --wall "${NOEMA_WALL_MS:-600000}" -- "$@"
