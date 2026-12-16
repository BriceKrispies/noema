#!/usr/bin/env bash
# The C# semantic export of corpus/dotnet (WG-6542) through the toolchain-tree path (WG-6575).
#
#   plugins/csharp/scripts/export-quarry.sh            manifests + tool objects in out/csharp/ (does not run)
#   plugins/csharp/scripts/export-quarry.sh run        the same; then run plugins/csharp/scripts/run-export.py
#
# The export tool (tool.dotnet-csharp-export) loads any .sln, .slnx or project file named by its second input
# (NM-20); the Quarry solution and the adversarial fixture are two runs of it.
#
# The tree is scripts/toolchain-dotnet.sh's SDK tree plus the ASP.NET Core reference pack (the Quarry service is a
# web project), and the offline feed of the packages the solutions and the exporter restore (NUPKG_DIR, a flat folder of
# .nupkg files built with plugins/csharp/scripts/nupkg-closure.py from the exporter's and the corpus' packages, the
# Depot's listed in corpus/dotnet-depot/feed-packages.txt). The .NET Framework reference assemblies come from that feed
# (Microsoft.NETFramework.ReferenceAssemblies), pinned by the tree manifest. Environment as in toolchain-dotnet.sh.
set -eu
cd "$(dirname "$0")/../../.."

NOEMA="${NOEMA:-.lake/build/bin/noema.exe}"
SDK_VERSION="${SDK_VERSION:-10.0.204}"
RUNTIME_VERSION="${RUNTIME_VERSION:-10.0.8}"
NUPKG_DIR="${NUPKG_DIR:?set NUPKG_DIR to the feed folder}"
if [ -z "${DOTNET_DIR:-}" ]; then
  if command -v dotnet >/dev/null 2>&1; then DOTNET_DIR="$(dirname "$(command -v dotnet)")"
  else DOTNET_DIR="${ProgramFiles:-/c/Program Files}/dotnet"; fi
fi
for d in "$DOTNET_DIR/sdk/$SDK_VERSION" "$DOTNET_DIR/shared/Microsoft.NETCore.App/$RUNTIME_VERSION" \
         "$DOTNET_DIR/packs/Microsoft.NETCore.App.Ref/$RUNTIME_VERSION" \
         "$DOTNET_DIR/packs/Microsoft.AspNetCore.App.Ref/$RUNTIME_VERSION" "$DOTNET_DIR/host" \
         "$DOTNET_DIR/shared/Microsoft.AspNetCore.App/$RUNTIME_VERSION"; do
  [ -d "$d" ] || { echo "missing: $d" >&2; exit 1; }
done

S="sdk/$SDK_VERSION"
EX=()
for l in cs de es fr it ja ko pl pt-BR ru tr zh-Hans zh-Hant; do
  for d in "" Roslyn/ Extensions/ Roslyn/bincore/ Roslyn/binfx/; do EX+=(--exclude "$S/$d$l"); done
done
# kept: the web SDK (Quarry.Service) needs Microsoft.NET.Sdk.Razor and StaticWebAssets to evaluate
for s in FSharp.NET.Sdk Microsoft.Docker.Sdk Microsoft.NET.Sdk.BlazorWebAssembly \
         Microsoft.NET.Sdk.WindowsDesktop Microsoft.NET.Sdk.Worker; do
  EX+=(--exclude "$S/Sdks/$s")
done
for d in DotnetTools FSharp Containers TestHostNetFramework; do EX+=(--exclude "$S/$d"); done

SRC=(--src "dotnet.exe=$DOTNET_DIR/dotnet.exe" --src "host=$DOTNET_DIR/host" --src "$S=$DOTNET_DIR/$S"
     --src "shared/Microsoft.AspNetCore.App/$RUNTIME_VERSION=$DOTNET_DIR/shared/Microsoft.AspNetCore.App/$RUNTIME_VERSION"
     --src "shared/Microsoft.NETCore.App/$RUNTIME_VERSION=$DOTNET_DIR/shared/Microsoft.NETCore.App/$RUNTIME_VERSION"
     --src "packs/Microsoft.NETCore.App.Ref/$RUNTIME_VERSION=$DOTNET_DIR/packs/Microsoft.NETCore.App.Ref/$RUNTIME_VERSION"
     --src "packs/Microsoft.AspNetCore.App.Ref/$RUNTIME_VERSION=$DOTNET_DIR/packs/Microsoft.AspNetCore.App.Ref/$RUNTIME_VERSION"
     --src "packs/Microsoft.WindowsDesktop.App.Ref/$RUNTIME_VERSION=$DOTNET_DIR/packs/Microsoft.WindowsDesktop.App.Ref/$RUNTIME_VERSION"
     --src "feed=$NUPKG_DIR")

mkdir -p out/csharp
TREE=out/csharp/dotnet-tree.json
"$NOEMA" toolchain manifest dotnet.exe --exec-work "${SRC[@]}" "${EX[@]}" --out "$TREE"
SHA="$(grep -o '\["dotnet.exe",[0-9]*,"[0-9a-f]*"\]' "$TREE" | grep -o '[0-9a-f]\{64\}')"
TREEJSON="$(cat "$TREE")"

ENV='[["DOTNET_CLI_HOME","{work}\\home"],["USERPROFILE","{work}\\home"],["APPDATA","{work}\\appdata"],["DOTNET_NOLOGO","1"],["DOTNET_CLI_TELEMETRY_OPTOUT","1"],["DOTNET_ROOT","{tree}"],["DOTNET_MULTILEVEL_LOOKUP","0"],["NUGET_PACKAGES","{work}\\nuget"],["RestoreSources","{tree}\\feed"],["MSBUILDDISABLENODEREUSE","1"],["DOTNET_SKIP_FIRST_TIME_EXPERIENCE","1"],["DOTNET_SKIP_WORKLOAD_INTEGRITY_CHECK","1"],["DOTNET_ADD_GLOBAL_TOOLS_TO_PATH","0"],["DOTNET_CLI_UI_LANGUAGE","en"],["ProgramData","{work}\\pd"],["ProgramFiles","{work}\\pf"],["ProgramFiles(x86)","{work}\\pf86"],["HOMEDRIVE","C:"],["HOMEPATH","\\\\"]]'
LIM='{"memoryMb":8192,"cpuMs":1800000,"wallMs":600000,"maxOutputBytes":16777216}'
# the cap is per output file; the build publishes the SDK's compiler assembly (19 MB in SDK 10.0.403)
BUILD_LIM='{"memoryMb":8192,"cpuMs":1800000,"wallMs":600000,"maxOutputBytes":67108864}'
# Tool objects on the same staged tree (WG-6542 coordinator):
#  1. tool.dotnet-quarry-build: `msbuild -restore -t:Build` of the exporter, with the projects whose members the agreement
#     oracle runs (NoemaOracleProjects). Its output holes are the files the export and the oracle load (NoemaPublishFiles),
#     copied into out/exporter/.
#  2. tool.dotnet-csharp-export: the staged dotnet.exe itself, with the built NoemaCsExport.dll as its first argument and the
#     entry to load as its second. The exporter hosts the SDK's MSBuild in its own process (NM-20): it restores and builds
#     the entry in its work directory, then takes each project's compiler command line from a design-time build.
# Settings of both builds, recorded in plugins/csharp/FORMAT.md: one MSBuild node (-m:1; the exporter's MaxNodeCount=1:
# MSBuild's worker nodes cannot start in the AppContainer) and UseAppHost=false (the apphost pack is not staged).
# A list is one quoted property value: MSBuild splits an unquoted -p value on semicolons.
FLAGS='[{"lit":"-m:1"}],[{"lit":"-p:UseSharedCompilation=false"}],[{"lit":"-p:NuGetAudit=false"}],[{"lit":"-p:UseAppHost=false"}],[{"lit":"-p:DisableTransitiveFrameworkReferenceDownloads=true"}]'
PROPS='[{"lit":"--property"}],[{"lit":"UseSharedCompilation=false"}],[{"lit":"--property"}],[{"lit":"NuGetAudit=false"}],[{"lit":"--property"}],[{"lit":"UseAppHost=false"}],[{"lit":"--property"}],[{"lit":"DisableTransitiveFrameworkReferenceDownloads=true"}]'
# the oracle's projects, relative to the exporter's project folder
ORACLE="../../../../corpus/dotnet/Quarry.Abstractions/Quarry.Abstractions.csproj;../../../../corpus/dotnet/Quarry.Rules/Quarry.Rules.csproj;../../../../corpus/dotnet/Quarry.SchemaGen/Quarry.SchemaGen.csproj;../../../../corpus/dotnet/Quarry.Service/Quarry.Service.csproj;../../fixture/Semantics/Semantics.csproj"
# the files published beside the built exporter: its own, and the oracle's assemblies (paths below the output folder)
PUBLISH_SRC="Dapper.dll Microsoft.Build.Locator.dll Microsoft.CodeAnalysis.CSharp.dll Microsoft.CodeAnalysis.dll Microsoft.Data.Sqlite.dll Newtonsoft.Json.dll NoemaCsExport.dll NoemaCsExport.runtimeconfig.json Quarry.Abstractions.dll Quarry.Rules.dll Quarry.SchemaGen.dll Quarry.Service.dll Semantics.dll SQLitePCLRaw.batteries_v2.dll SQLitePCLRaw.core.dll SQLitePCLRaw.provider.e_sqlite3.dll NoemaModelOracle.dll NoemaModelOracle.Fx.exe NoemaModelOracle.Fx.exe.config runtimes/win-x64/native/e_sqlite3.dll buildroot.txt"
PUBLISHED=""
for f in $PUBLISH_SRC; do PUBLISHED="$PUBLISHED ${f##*/}"; done
printf '%s\n' $PUBLISHED > out/csharp/published.txt
PUB_SEGS=""
for f in $PUBLISHED; do
  [ -n "$PUB_SEGS" ] && PUB_SEGS="$PUB_SEGS,{\"lit\":\";\"}"
  PUB_SEGS="$PUB_SEGS,{\"out\":null}"
done
PUB_SEGS="${PUB_SEGS#,}"
PUB_FILES="$(printf '%s;' $PUBLISH_SRC)"
PUB_FILES="${PUB_FILES%;}"
BUILD_ARGS="[[{\"lit\":\"msbuild\"}],[{\"in\":null}],[{\"lit\":\"-restore\"}],[{\"lit\":\"-t:Build\"}],$FLAGS,[{\"lit\":\"-p:NoemaOracleProjects=\\\"$ORACLE\\\"\"}],[{\"lit\":\"-p:NoemaBuildRoot=corpus/dotnet\"}],[{\"lit\":\"-p:NoemaPublishFiles=\\\"$PUB_FILES\\\"\"}],[{\"lit\":\"-flp:logfile=\"},{\"out\":null}],[{\"lit\":\"-p:NoemaPublishOut=\\\"\"},$PUB_SEGS,{\"lit\":\"\\\"\"}]]"
# the in holes: the built program (an absolute path) and the entry to load; Release: the configuration of the parity
# fixtures. The checked execution path uses the Debug tool below.
RUN_ARGS="[[{\"in\":null}],[{\"lit\":\"--load\"}],[{\"in\":null}],[{\"lit\":\"--configuration\"}],[{\"lit\":\"Release\"}],$PROPS,[{\"lit\":\"--out\"}],[{\"out\":null}]]"
OUT=out/csharp/tools.jsonl
{
  printf '{"jsonrpc":"2.0","id":1,"method":"txn.commit","params":{"message":"C# export as data","ops":['
  printf '{"put":["tool.dotnet-quarry-build",{"tool":{"name":"dotnet-quarry-build","sha256":"%s","paths":[],"args":%s,"inputs":["plugins","corpus"],"outputs":["out"],"env":%s,"readRoots":[],"staged":[],"limits":%s,"maxProcs":16,"tier":"appContainer","execWork":true,"tree":%s}}]},' \
    "$SHA" "$BUILD_ARGS" "$ENV" "$BUILD_LIM" "$TREEJSON"
  printf '{"put":["tool.dotnet-csharp-export",{"tool":{"name":"dotnet-csharp-export","sha256":"%s","paths":[],"args":%s,"inputs":["corpus","plugins/csharp/fixture","out/exporter"],"outputs":["out"],"env":%s,"readRoots":[],"staged":[],"limits":%s,"maxProcs":16,"tier":"appContainer","execWork":true,"tree":%s}}]}' \
    "$SHA" "$RUN_ARGS" "$ENV" "$LIM" "$TREEJSON"
  # Match the Debug assemblies used by the executable witness checks, including conditional methods.
  printf ',{"put":["tool.dotnet-csharp-debug-export",{"tool":{"name":"dotnet-csharp-debug-export","sha256":"%s","paths":[],"args":%s,"inputs":["corpus","plugins/csharp/fixture","out/exporter"],"outputs":["out"],"env":%s,"readRoots":[],"staged":[],"limits":%s,"maxProcs":16,"tier":"appContainer","execWork":true,"tree":%s}}]}' \
    "$SHA" "${RUN_ARGS/Release/Debug}" "$ENV" "$LIM" "$TREEJSON"
  # 3. tool.dotnet-quarry-agree: the same built program in its agreement mode (WG-6542): members run on the recorded cases
  AGREE_ARGS='[[{"in":null}],[{"lit":"--agree"}],[{"in":null}],[{"lit":"--agree-out"}],[{"out":null}]]'
  printf ',{"put":["tool.dotnet-quarry-agree",{"tool":{"name":"dotnet-quarry-agree","sha256":"%s","paths":[],"args":%s,"inputs":["out/exporter","plugins/csharp/agreement","corpus/db"],"outputs":["out"],"env":%s,"readRoots":[],"staged":[],"limits":%s,"maxProcs":16,"tier":"appContainer","execWork":true,"tree":%s}}]}' \
    "$SHA" "$AGREE_ARGS" "$ENV" "$LIM" "$TREEJSON"
  # 4. tool.dotnet-model-oracle (NM-32): the same program in its model mode. It builds the entry, loads what it built and
  # asks each ORM context for its mapping, so the program's own code runs: an ingest opts in (run-export.py --model-oracle).
  # A .NET Framework project's model is built by NoemaModelOracle.Fx.exe, a child process on the system's .NET Framework.
  MODEL_ARGS="[[{\"in\":null}],[{\"lit\":\"--load\"}],[{\"in\":null}],[{\"lit\":\"--configuration\"}],[{\"lit\":\"Release\"}],$PROPS,[{\"lit\":\"--model\"}],[{\"lit\":\"--out\"}],[{\"out\":null}]]"
  printf ',{"put":["tool.dotnet-model-oracle",{"tool":{"name":"dotnet-model-oracle","sha256":"%s","paths":[],"args":%s,"inputs":["corpus","out/exporter"],"outputs":["out"],"env":%s,"readRoots":[],"staged":[],"limits":%s,"maxProcs":16,"tier":"appContainer","execWork":true,"tree":%s}}]}' \
    "$SHA" "$MODEL_ARGS" "$ENV" "$LIM" "$TREEJSON"
  printf ']}}\n'
} > "$OUT"
echo "wrote $TREE and $OUT"
