#!/usr/bin/env bash
# Tool objects that run the JDK and Ghidra's headless analyzer from the staged toolchain tree (WG-6578), as
# JSON-RPC lines for `noema rpc` (default: out/toolchain/ghidra-tools.jsonl).  Run toolchain-ghidra.sh first.
#
#   ghidra-java-version   java -version                          (the smoke run)
#   ghidra-javac          compiles the two small patches of the JDK (java.io.WinNTFileSystem, sun.nio.fs.WindowsLinkSupport; see GAPS.md, "AppContainer")
#   ghidra-export         AnalyzeHeadless: import one binary, analyze with the pinned options, run the exporter
#
# Limits: 8192 MB of job memory (the cap), a wall limit, and -Xmx5g so the heap stays well inside the cap.
# The environment points every writable location (home, temp, Ghidra's settings and cache) at the run's work
# directory.  Paths in values use forward slashes (a backslash in this file would be mangled by some shells).
set -eu
cd "$(dirname "$0")/../../.."
TREE=out/toolchain/ghidra-tree.json
[ -f "$TREE" ] || { echo "run toolchain-ghidra.sh first" >&2; exit 1; }
SHA="$(grep -o '\["jdk/bin/java.exe",[0-9]*,"[0-9a-f]*"\]' "$TREE" | grep -o '[0-9a-f]\{64\}')"
TREEJSON="$(cat "$TREE")"
WALL="${WALL_MS:-1500000}"
COMMON='["CLASSPATH","{tree}/ghidra/Ghidra/Framework/Utility/lib/Utility.jar"],["TEMP","{work}/tmp"],["TMP","{work}/tmp"],["USERPROFILE","{work}/home"],["APPDATA","{work}/appdata"],["HOMEDRIVE","C:"],["HOMEPATH","/"]'
# the JVM options: the Ghidra class loader, home and settings in the work directory, and the patched
# java.io.WinNTFileSystem (the AppContainer is denied GetVolumeInformation on the volume root, which File.createTempFile
# asks for; the patch answers the file name limit, 255, without asking)
ENV_EXPORT="[[\"JAVA_TOOL_OPTIONS\",\"-Duser.home={work}/home -Djava.io.tmpdir={work}/tmp -Dfile.encoding=UTF8 -Djava.system.class.loader=ghidra.GhidraClassLoader -Dghidra.userdir={work}/ghidra-user --patch-module=java.base={work}/in/jdkpatch\"],$COMMON]"
ENV_VERSION="[[\"JAVA_TOOL_OPTIONS\",\"-Duser.home={work}/home -Dfile.encoding=UTF8\"],$COMMON]"
ENV_JAVAC="[[\"JDK_JAVAC_OPTIONS\",\"--patch-module java.base={work}/in/jdksrc -d {work}/classes -nowarn\"],$COMMON]"
LIM="{\"memoryMb\":8192,\"cpuMs\":3000000,\"wallMs\":$WALL,\"maxOutputBytes\":134217728}"
tool() { # name args inputs outputs env
  printf '{"put":["tool.%s",{"tool":{"name":"%s","sha256":"%s","paths":[],"args":%s,"inputs":%s,"outputs":%s,"env":%s,"readRoots":[],"staged":[],"limits":%s,"maxProcs":64,"tier":"appContainer","tree":%s}}]}' \
    "$1" "$1" "$SHA" "$2" "$3" "$4" "$5" "$LIM" "$TREEJSON"
}
OUT=out/toolchain/ghidra-tools.jsonl
JAVA='[{"lit":"-Xmx5g"}],[{"lit":"-XX:+UseSerialGC"}],[{"lit":"-Xshare:auto"}]'
{
  printf '{"jsonrpc":"2.0","id":1,"method":"txn.commit","params":{"message":"ghidra and its jdk as data","ops":['
  tool ghidra-java-version '[[{"lit":"-version"}]]' '[]' '[]' "$ENV_VERSION"; printf ','
  # javac of the patched source; the output hole is a JVM -D property (unused) that names the class file javac writes
  tool ghidra-javac '[[{"lit":"-Dnoema.out1="},{"out":null}],[{"lit":"-Dnoema.out2="},{"out":null}],[{"lit":"-m"}],[{"lit":"jdk.compiler/com.sun.tools.javac.Main"}],[{"in":null}],[{"in":null}]]' '["in"]' '["classes","tmp","home"]' "$ENV_JAVAC"; printf ','
  # analyzeHeadless PROJECTDIR PROJECTNAME -import BINARY -preScript OPTIONS -postScript EXPORT OUT
  tool ghidra-export "[$JAVA,[{\"lit\":\"ghidra.Ghidra\"}],[{\"lit\":\"ghidra.app.util.headless.AnalyzeHeadless\"}],[{\"out\":null}],[{\"lit\":\"noema\"}],[{\"lit\":\"-import\"}],[{\"in\":null}],[{\"lit\":\"-scriptPath\"}],[{\"in\":null},{\"lit\":\"/..\"}],[{\"lit\":\"-preScript\"}],[{\"in\":null}],[{\"lit\":\"-postScript\"}],[{\"in\":null}],[{\"out\":null}],[{\"lit\":\"-max-cpu\"}],[{\"lit\":\"2\"}],[{\"lit\":\"-analysisTimeoutPerFile\"}],[{\"lit\":\"1200\"}],[{\"lit\":\"-deleteProject\"}]]" '["in"]' '["out","tmp","home","appdata","ghidra-user","proj"]' "$ENV_EXPORT"
  printf ']}}\n'
} > "$OUT"
echo "wrote $OUT"
