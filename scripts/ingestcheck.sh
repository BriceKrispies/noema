#!/usr/bin/env bash
# Runs `noema` under the sandbox launcher (read access to one .git directory, write access to one work directory,
# 8 GiB memory cap, wall limit) and prints the command's output and the launcher's measured time and peak memory.
#   scripts/ingestcheck.sh <git-dir> <work-dir> <noema args...>
set -u
cd "$(dirname "$0")/.."
GD="$1"; WD="$2"; shift 2
exec .lake/build/bin/noema-sandbox-demo.exe "$(cygpath -w "$PWD/.lake/build/bin/noema.exe")" \
  --grant-r "$(cygpath -w "$GD")" --grant-w "$(cygpath -w "$WD")" \
  --mem 8589934592 --cpu 1800000 --wall 1800000 -- "$@"
