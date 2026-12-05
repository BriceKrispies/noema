#!/usr/bin/env bash
# Merge an agent branch: fast-forward when possible; otherwise union the
# import-list files, resolve append-only lakefile conflicts (both sides add
# targets), stop on any other conflict; then build every target and run the
# purity/axiom audit.
set -u
b="$1"; msg="${2:-Merge $1}"
if git merge-base --is-ancestor HEAD "$b"; then
  git merge --ff-only -q "$b"
else
  git merge --no-ff --no-commit "$b" >/dev/null 2>&1
  python scripts/union_imports.py Noema.lean NoemaShell.lean
  git add Noema.lean NoemaShell.lean
  if git diff --name-only --diff-filter=U | grep -qx lakefile.lean; then
    python scripts/resolve_lakefile.py lakefile.lean && git add lakefile.lean
  fi
  left=$(git diff --name-only --diff-filter=U)
  if [ -n "$left" ]; then echo "UNRESOLVED CONFLICTS:"; echo "$left"; exit 1; fi
  git commit -qm "$msg" || true
fi
# This script builds and audits only. It runs no tests: the coordinator runs scripts/test.sh on the stack.
# Every lean_exe/lean_lib target the lakefile declares (so new test exes are built too).
targets=$(grep -oE '^lean_(exe|lib) [A-Za-z0-9_]+' lakefile.lean | awk '{print $2}' | tr '\n' ' ')
lake build $targets 2>&1 | grep -E "^error" | head -20
lake build $targets 2>&1 | tail -1
lake exe noemaaudit 2>/dev/null | head -c 200; echo
