#!/usr/bin/env bash
# Merge an agent branch: fast-forward when possible; otherwise union the
# import-list files, resolve append-only lakefile conflicts (both sides add
# targets), stop on any other conflict; then build every target and run the
# purity/axiom audit.
set -u
b="$1"; msg="${2:-Merge $1}"
# A dirty tracked tree makes git refuse the merge, or a conflict resolution left unstaged slips past the commit:
# either way the built tree is not the committed one. Refuse up front.
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "MERGE REFUSED: uncommitted changes to tracked files"; git status --short --untracked-files=no; exit 1
fi
if git merge-base --is-ancestor "$b" HEAD; then
  echo "already merged: $b"
elif git merge-base --is-ancestor HEAD "$b"; then
  git merge --ff-only -q "$b" || { echo "MERGE FAILED: fast-forward of $b"; exit 1; }
else
  git merge --no-ff --no-commit "$b" >/dev/null 2>&1
  if ! git rev-parse -q --verify MERGE_HEAD >/dev/null; then echo "MERGE FAILED: git did not start merging $b"; exit 1; fi
  python scripts/union_imports.py Noema.lean NoemaShell.lean
  git add Noema.lean NoemaShell.lean
  if git diff --name-only --diff-filter=U | grep -qx lakefile.lean; then
    python scripts/resolve_lakefile.py lakefile.lean && git add lakefile.lean
  fi
  # manifest/theorems.json is generated from the fragments: take either side, rewrite it after the build.
  regen_registry=0
  if git diff --name-only --diff-filter=U | grep -qx manifest/theorems.json; then
    git checkout --theirs manifest/theorems.json && git add manifest/theorems.json; regen_registry=1
  fi
  left=$(git diff --name-only --diff-filter=U)
  if [ -n "$left" ]; then
    echo "UNRESOLVED CONFLICTS:"; echo "$left"
    echo "$left" | grep -q '^manifest/theorems.d/' && echo "hint: fragment statements are generated; if only statement texts conflict, take one side, then lake exe noemaaudit --regenerate && lake exe noemaaudit --write-registry"
    exit 1
  fi
  git commit -qm "$msg" || true
fi
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "MERGE CHECK FAILED: the working tree differs from the merge commit"; git status --short --untracked-files=no; exit 1
fi
# This script builds and audits only. It runs no tests: the coordinator runs scripts/test.sh on the stack.
# Every lean_exe/lean_lib target the lakefile declares (so new test exes are built too).
targets=$(grep -oE '^lean_(exe|lib) [A-Za-z0-9_]+' lakefile.lean | awk '{print $2}' | tr '\n' ' ')
lake build $targets > out/merge-build.log 2>&1; build_rc=$?
grep -E "^error" out/merge-build.log | head -20; tail -1 out/merge-build.log
if [ $build_rc != 0 ]; then echo "MERGE CHECK FAILED: lake build exit $build_rc"; exit 1; fi
if [ "${regen_registry:-0}" = 1 ]; then
  lake exe noemaaudit --write-registry >/dev/null 2>&1
  git add manifest/theorems.json && git commit -qm "Rewrite the theorem registry from the fragments after merging $b" || true
fi
# The audit must pass: a merge that leaves violations fails here (it once printed them and exited 0).
lake exe noemaaudit > out/merge-audit.log 2>&1; audit_rc=$?
head -c 400 out/merge-audit.log; echo
if [ $audit_rc != 0 ]; then echo "MERGE CHECK FAILED: noemaaudit exit $audit_rc (out/merge-audit.log)"; exit 1; fi
