#!/usr/bin/env bash
# The native oracle of the Ghidra agreement (WG-6578): compiles agreement/harness.c with the valley build's pinned gcc as
# a sandboxed tool object, runs the harness under the sandbox launcher (AppContainer, 8 GB cap, wall limit) on the
# recorded inputs, and writes out/agree/native.txt.   usage: agreement/run.sh [EXE]
set -eu
cd "$(dirname "$0")/../../.."
NOEMA="${NOEMA:-$PWD/.lake/build/bin/noema.exe}"
PY=/c/python/python.exe
EXE="${1:-out/valley-noema20/nemora_render.exe}"
MAP="${EXE%.exe}.link.map"; MAP="out/valley-noema20/nemora_render.link.map"
mkdir -p out/agree out/agree-store/out
w() { cygpath -w "$PWD/$1"; }
$PY -I plugins/ghidra/agreement/agree-tools.py prep plugins/ghidra/agreement/cases.txt "$MAP" out/agree/cases.rva.txt
$PY -I plugins/ghidra/agreement/agree-tools.py gcc /c/dev/noema/out/valley-noema20/commit.jsonl plugins/ghidra/agreement/harness.c out/agree/gcc.jsonl
cp out/agree/gcc.jsonl out/agree-store/in.jsonl
(cd out/agree-store && "$NOEMA" --permit '[{"kind":"host.tool.run","scope":"any"}]' rpc < in.jsonl) > out/agree/gcc.out
SHA="$($PY -I plugins/ghidra/agreement/agree-tools.py blob out/agree/gcc.out)"
[ -n "$SHA" ] || { echo "harness compile failed"; exit 1; }
cp "out/agree-store/out/tools/blobs/$SHA" out/agree/harness.exe
echo "harness.exe sha256 $SHA"
.lake/build/bin/noema-sandbox-demo.exe "$(w out/agree/harness.exe)" --grant-r "$(w out/valley-noema20)" --grant-r "$(w out/agree)" \
  --mem 8000000000 --cpu 120000 --wall 300000 -- "$(w out/valley-noema20/nemora_render.exe)" "$(w out/agree/cases.rva.txt)" 140000000 > out/agree/native.raw
grep -v "^EXIT" out/agree/native.raw | tr -d '\r' > out/agree/native.txt
grep "^EXIT" out/agree/native.raw; true
echo "native results: $(grep -c '' out/agree/native.txt) lines"
