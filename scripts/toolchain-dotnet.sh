#!/usr/bin/env bash
# The .NET SDK as a toolchain-tree tool (WG-6575): build the tree manifest of the installed SDK, stage it,
# and write the tool objects that run `dotnet` from the staged copy inside the AppContainer.
#
#   scripts/toolchain-dotnet.sh            manifest + tool objects in out/toolchain/ (does not stage)
#   scripts/toolchain-dotnet.sh stage      the same, then copy and verify the tree into the toolchains folder
#
# Environment:
#   DOTNET_DIR       the installation (default: the directory of `dotnet` on PATH, else $ProgramFiles/dotnet)
#   SDK_VERSION      the SDK directory under sdk/            (default 10.0.204)
#   RUNTIME_VERSION  Microsoft.NETCore.App under shared/     (default 10.0.8; the SDK's own host runs on it)
#   NUPKG_DIR        a directory of the .nupkg files the build restores, offline; they are staged as feed/
#                    (default: none)
#   NOEMA            the noema executable                    (default .lake/build/bin/noema.exe)
#
# The tree holds only what `dotnet build` of a project needs: dotnet.exe, host/fxr, the SDK's directory
# without its F#, container, test-host and web SDKs and without translated resources, the runtime, and the
# reference assemblies of the targeting pack.  The installation itself is only read.
#
# Run the tools with, for example (the operator permits the effect, the caller grants it for the tool):
#   noema --permit '[{"kind":"host.tool.run","scope":"any"}]' rpc < out/toolchain/dotnet-tools.jsonl
set -eu
cd "$(dirname "$0")/.."

NOEMA="${NOEMA:-.lake/build/bin/noema.exe}"
SDK_VERSION="${SDK_VERSION:-10.0.204}"
RUNTIME_VERSION="${RUNTIME_VERSION:-10.0.8}"
if [ -z "${DOTNET_DIR:-}" ]; then
  if command -v dotnet >/dev/null 2>&1; then DOTNET_DIR="$(dirname "$(command -v dotnet)")"
  else DOTNET_DIR="${ProgramFiles:-/c/Program Files}/dotnet"; fi
fi
for d in "$DOTNET_DIR/sdk/$SDK_VERSION" "$DOTNET_DIR/shared/Microsoft.NETCore.App/$RUNTIME_VERSION" \
         "$DOTNET_DIR/packs/Microsoft.NETCore.App.Ref/$RUNTIME_VERSION" "$DOTNET_DIR/host"; do
  [ -d "$d" ] || { echo "missing: $d (set DOTNET_DIR, SDK_VERSION, RUNTIME_VERSION)" >&2; exit 1; }
done

S="sdk/$SDK_VERSION"
EX=()
for l in cs de es fr it ja ko pl pt-BR ru tr zh-Hans zh-Hant; do
  for d in "" Roslyn/ Extensions/ Roslyn/bincore/ Roslyn/binfx/; do EX+=(--exclude "$S/$d$l"); done
done
for s in FSharp.NET.Sdk Microsoft.Docker.Sdk Microsoft.NET.Sdk.BlazorWebAssembly Microsoft.NET.Sdk.Razor \
         Microsoft.NET.Sdk.StaticWebAssets Microsoft.NET.Sdk.Web Microsoft.NET.Sdk.Web.ProjectSystem \
         Microsoft.NET.Sdk.WebAssembly Microsoft.NET.Sdk.WindowsDesktop Microsoft.NET.Sdk.Worker; do
  EX+=(--exclude "$S/Sdks/$s")
done
for d in DotnetTools FSharp Containers TestHostNetFramework; do EX+=(--exclude "$S/$d"); done

SRC=(--src "dotnet.exe=$DOTNET_DIR/dotnet.exe" --src "host=$DOTNET_DIR/host" --src "$S=$DOTNET_DIR/$S"
     --src "shared/Microsoft.NETCore.App/$RUNTIME_VERSION=$DOTNET_DIR/shared/Microsoft.NETCore.App/$RUNTIME_VERSION"
     --src "packs/Microsoft.NETCore.App.Ref/$RUNTIME_VERSION=$DOTNET_DIR/packs/Microsoft.NETCore.App.Ref/$RUNTIME_VERSION")
if [ -n "${NUPKG_DIR:-}" ]; then SRC+=(--src "feed=$NUPKG_DIR"); fi

mkdir -p out/toolchain
TREE=out/toolchain/dotnet-tree.json
# --exec-work: a toolchain that builds code and runs it must be able to load what it writes into its work directory
"$NOEMA" toolchain manifest dotnet.exe --exec-work "${SRC[@]}" "${EX[@]}" --out "$TREE"

SHA="$(grep -o '\["dotnet.exe",[0-9]*,"[0-9a-f]*"\]' "$TREE" | grep -o '[0-9a-f]\{64\}')"
TREEJSON="$(cat "$TREE")"
# the environment of every dotnet run; {work} is the run's work directory, {tree} the staged tree
ENV='[["DOTNET_CLI_HOME","{work}\\home"],["USERPROFILE","{work}\\home"],["APPDATA","{work}\\appdata"],["DOTNET_NOLOGO","1"],["DOTNET_CLI_TELEMETRY_OPTOUT","1"],["DOTNET_ROOT","{tree}"],["DOTNET_MULTILEVEL_LOOKUP","0"],["NUGET_PACKAGES","{work}\\nuget"],["RestoreSources","{tree}\\feed"],["MSBUILDDISABLENODEREUSE","1"],["DOTNET_SKIP_FIRST_TIME_EXPERIENCE","1"],["DOTNET_SKIP_WORKLOAD_INTEGRITY_CHECK","1"],["DOTNET_ADD_GLOBAL_TOOLS_TO_PATH","0"],["DOTNET_CLI_UI_LANGUAGE","en"],["ProgramData","{work}\\pd"],["ProgramFiles","{work}\\pf"],["ProgramFiles(x86)","{work}\\pf86"],["HOMEDRIVE","C:"],["HOMEPATH","\\"]]'
LIM='{"memoryMb":8192,"cpuMs":600000,"wallMs":300000,"maxOutputBytes":16777216}'
# flags every build or run takes: two build workers at most, no compiler server, no network audit, no
# download of the targeting packs of frameworks the project does not use
FLAGS='[{"lit":"-nologo"}],[{"lit":"-v:m"}],[{"lit":"-m:2"}],[{"lit":"-p:UseSharedCompilation=false"}],[{"lit":"-p:NuGetAudit=false"}],[{"lit":"-p:DisableTransitiveFrameworkReferenceDownloads=true"}]'
tool() { # name args inputs
  printf '{"put":["tool.%s",{"tool":{"name":"%s","sha256":"%s","paths":[],"args":%s,"inputs":%s,"outputs":[],"env":%s,"readRoots":[],"staged":[],"limits":%s,"maxProcs":16,"tier":"appContainer","tree":%s}}]}' \
    "$1" "$1" "$SHA" "$2" "$3" "$ENV" "$LIM" "$TREEJSON"
}
OUT=out/toolchain/dotnet-tools.jsonl
{
  printf '{"jsonrpc":"2.0","id":1,"method":"txn.commit","params":{"message":"dotnet as data","ops":['
  tool dotnet-info '[[{"lit":"--info"}]]' '[]'; printf ','
  tool dotnet-build "[[{\"lit\":\"build\"}],[{\"in\":null}],$FLAGS]" '["src"]'; printf ','
  tool dotnet-run "[[{\"lit\":\"run\"}],[{\"lit\":\"--project\"}],[{\"in\":null}],$FLAGS]" '["src"]'
  printf ']}}\n'
} > "$OUT"
echo "wrote $TREE and $OUT"

if [ "${1:-}" = "stage" ]; then "$NOEMA" toolchain stage "$TREE"; fi
