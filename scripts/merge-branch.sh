#!/usr/bin/env bash
# Merge an agent branch: union the import-list files, stop on any other
# conflict, then build every target and run the purity/axiom audit.
set -u
b="$1"; msg="${2:-Merge $1}"
git merge --no-ff --no-commit "$b" >/dev/null 2>&1
python scripts/union_imports.py Noema.lean NoemaShell.lean
git add Noema.lean NoemaShell.lean
left=$(git diff --name-only --diff-filter=U)
if [ -n "$left" ]; then echo "UNRESOLVED CONFLICTS:"; echo "$left"; exit 1; fi
git commit -qm "$msg" || true
lake build Noema NoemaShell Samples noemacli noemaaudit noemaingest noemasandboxdemo noemastoretest noemanativetest 2>&1 | grep -E "^error" | head -20
lake build Noema NoemaShell Samples noemacli noemaaudit noemaingest noemasandboxdemo noemastoretest noemanativetest 2>&1 | tail -1
lake exe noemaaudit 2>/dev/null | head -c 200; echo
