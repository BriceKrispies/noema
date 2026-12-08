#!/usr/bin/env bash
# Tool objects that run the JDK and Ghidra's headless analyzer from the staged toolchain tree (WG-6578), as
# JSON-RPC lines for `noema rpc` (default: out/toolchain/ghidra-tools.jsonl).  Run toolchain-ghidra.sh first.
#
#   ghidra-java-version   java -version                          (the smoke run)
#   ghidra-export         AnalyzeHeadless: import one binary, analyze with the pinned options, run the exporter
#
# Limits: 8192 MB of job memory (the cap), a wall limit, and -Xmx5g so the heap stays well inside the cap.
# The environment points every writable location (home, temp, Ghidra's settings and cache) at the run's work directory.
set -eu
cd "$(dirname "$0")/../../.."
TREE=out/toolchain/ghidra-tree.json
[ -f "$TREE" ] || { echo "run toolchain-ghidra.sh first" >&2; exit 1; }
SHA="$(grep -o '\["jdk/bin/java.exe",[0-9]*,"[0-9a-f]*"\]' "$TREE" | grep -o '[0-9a-f]\{64\}')"
TREEJSON="$(cat "$TREE")"
WALL="${WALL_MS:-1500000}"
ENV='[["JAVA_TOOL_OPTIONS","-Duser.home={work}/home -Djava.io.tmpdir={work}/tmp -Dfile.encoding=UTF8 -Djava.system.class.loader=ghidra.GhidraClassLoader -Dghidra.userdir={work}/ghidra-user"],["CLASSPATH","{tree}/ghidra/Ghidra/Framework/Utility/lib/Utility.jar"],["TEMP","{work}/tmp"],["TMP","{work}/tmp"],["USERPROFILE","{work}/home"],["APPDATA","{work}/appdata"],["HOMEDRIVE","C:"],["HOMEPATH","/"]]'
LIM="{\"memoryMb\":8192,\"cpuMs\":3000000,\"wallMs\":$WALL,\"maxOutputBytes\":134217728}"
tool() { # name args inputs outputs
  printf '{"put":["tool.%s",{"tool":{"name":"%s","sha256":"%s","paths":[],"args":%s,"inputs":%s,"outputs":%s,"env":%s,"readRoots":[],"staged":[],"limits":%s,"maxProcs":64,"tier":"appContainer","tree":%s}}]}' \
    "$1" "$1" "$SHA" "$2" "$3" "$4" "$ENV" "$LIM" "$TREEJSON"
}
OUT=out/toolchain/ghidra-tools.jsonl
JAVA='[{"lit":"-Xmx5g"}],[{"lit":"-XX:+UseSerialGC"}],[{"lit":"-Xshare:auto"}]'
{
  printf '{"jsonrpc":"2.0","id":1,"method":"txn.commit","params":{"message":"ghidra and its jdk as data","ops":['
  tool ghidra-java-version '[[{"lit":"-version"}]]' '[]' '[]'; printf ','
  # analyzeHeadless PROJECTDIR PROJECTNAME -import BINARY -scriptPath DIR -postScript SCRIPT OUT -deleteProject
  tool ghidra-export "[$JAVA,[{\"lit\":\"ghidra.Ghidra\"}],[{\"lit\":\"ghidra.app.util.headless.AnalyzeHeadless\"}],[{\"out\":null}],[{\"lit\":\"noema\"}],[{\"lit\":\"-import\"}],[{\"in\":null}],[{\"lit\":\"-scriptPath\"}],[{\"in\":null}],[{\"lit\":\"-postScript\"}],[{\"lit\":\"NoemaExport.java\"}],[{\"out\":null}],[{\"lit\":\"-deleteProject\"}]]" '["in"]' '["out"]'
  printf ']}}\n'
} > "$OUT"
echo "wrote $OUT"
