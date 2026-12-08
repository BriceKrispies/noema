#!/usr/bin/env bash
# Export one binary with Ghidra under the sandbox launcher (WG-6578):  ghidra-run.sh EXE RUNNAME
#
# 1. compiles the two patched JDK classes with the tree's own javac (tool.ghidra-javac, sandboxed);
# 2. runs Ghidra's headless analyzer on EXE with the pinned options and the exporter (tool.ghidra-export,
#    sandboxed, 8 GB job memory cap, wall limit in ghidra-tools.sh).
# The answers are out/ghidra/RUNNAME.javac.out and out/ghidra/RUNNAME.rpc.out; the export is copied to
# out/ghidra/RUNNAME.gpx.
#
# Ghidra refuses a project path with a dot-prefixed element (.claude/worktrees/...), so the run happens in a store
# root outside any such path (GHIDRA_RUNROOT, default $LOCALAPPDATA/Noema/ghidra-run).
set -eu
cd "$(dirname "$0")/../../.."
REPO="$(pwd)"
NOEMA="${NOEMA:-$REPO/.lake/build/bin/noema.exe}"
PY=/c/python/python.exe
export GHIDRA_RUNROOT="${GHIDRA_RUNROOT:-$LOCALAPPDATA/Noema/ghidra-run}"
mkdir -p out/ghidra "$GHIDRA_RUNROOT/out"
plugins/ghidra/scripts/ghidra-tools.sh >/dev/null
rpc() { cp "$1" "$GHIDRA_RUNROOT/in.jsonl"; (cd "$GHIDRA_RUNROOT" && "$NOEMA" --permit '[{"kind":"host.tool.run","scope":"any"}]' rpc < in.jsonl) > "$2"; }
$PY -I plugins/ghidra/scripts/ghidra-run.py javac "out/ghidra/$2.javac.jsonl"
rpc "out/ghidra/$2.javac.jsonl" "out/ghidra/$2.javac.out"
PATCH="$($PY -I plugins/ghidra/scripts/ghidra-run.py blob "out/ghidra/$2.javac.out" | tr " " ",")"
echo "patched class blob $PATCH"
$PY -I plugins/ghidra/scripts/ghidra-run.py export "out/ghidra/$2.jsonl" "$1" "$PATCH"
rpc "out/ghidra/$2.jsonl" "out/ghidra/$2.rpc.out"
$PY -I plugins/ghidra/scripts/rpc-tail.py "out/ghidra/$2.rpc.out" 600 | head -5
