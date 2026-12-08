#!/usr/bin/env bash
# The C# semantic export of corpus/dotnet (WG-6542) through the toolchain-tree path (WG-6575).
#
#   plugins/csharp/scripts/export-quarry.sh            manifests + tool objects in out/csharp/ (does not run)
#   plugins/csharp/scripts/export-quarry.sh run        the same, then runs the export tool twice (out/csharp/run1.nsem, run2.nsem)
#
# The tree is scripts/toolchain-dotnet.sh's SDK tree plus the ASP.NET Core reference pack (the Quarry service is a
# web project), and the offline feed of the packages the solution restores (NUPKG_DIR, a flat folder of .nupkg
# files: built with plugins/csharp/scripts/nupkg-closure.py). Environment as in toolchain-dotnet.sh.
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
         "$DOTNET_DIR/packs/Microsoft.AspNetCore.App.Ref/$RUNTIME_VERSION" "$DOTNET_DIR/host"; do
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
# the run: build the solution's projects and the exporter, then export. Input holes name files of the work
# directory; the output hole is the export file. Two build workers at most.
# -m:1, not -m:2: MSBuild's out-of-process worker nodes need OpenProcess on the processes it starts, which the
# AppContainer denies ("Cannot acquire required number of nodes"), so a build runs in one worker (at most 2 allowed).
# -p:UseAppHost=false: the apphost pack is not in the tree (it is a download otherwise, and the sandbox has no network:
# the run hung to its wall limit); the program then runs as `dotnet <dll>`.
FLAGS='[{"lit":"-m:1"}],[{"lit":"-p:UseSharedCompilation=false"}],[{"lit":"-p:NuGetAudit=false"}],[{"lit":"-p:UseAppHost=false"}],[{"lit":"-p:DisableTransitiveFrameworkReferenceDownloads=true"}]'
# msbuild, not `dotnet run`: the export is the csproj's post-build step (NoemaExport target), so one worker builds
# the solution and writes the export; `dotnet run` would start MSBuild nodes, which the AppContainer refuses.
EXPORT_ARGS="[[{\"lit\":\"msbuild\"}],[{\"in\":null}],[{\"lit\":\"-restore\"}],[{\"lit\":\"-t:Build\"}],$FLAGS,[{\"lit\":\"-flp:logfile=\"},{\"out\":null}],[{\"lit\":\"-p:NoemaExportOut=\"},{\"out\":null}]]"
OUT=out/csharp/tools.jsonl
{
  printf '{"jsonrpc":"2.0","id":1,"method":"txn.commit","params":{"message":"quarry C# export as data","ops":['
  printf '{"put":["tool.dotnet-quarry-export",{"tool":{"name":"dotnet-quarry-export","sha256":"%s","paths":[],"args":%s,"inputs":["plugins","corpus"],"outputs":["out"],"env":%s,"readRoots":[],"staged":[],"limits":%s,"maxProcs":16,"tier":"appContainer","execWork":true,"tree":%s}}]}' \
    "$SHA" "$EXPORT_ARGS" "$ENV" "$LIM" "$TREEJSON"
  printf ']}}\n'
} > "$OUT"
echo "wrote $TREE and $OUT"
if [ "${1:-}" = "run" ]; then
  echo "run: noema rpc < $OUT, then tool.run"
fi
