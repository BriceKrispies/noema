#!/usr/bin/env bash
# Ghidra and its JDK as one toolchain tree (WG-6578, mechanism of WG-6575): build the tree manifest of the
# verified extracted downloads, and (with `stage`) copy and verify it into the toolchains folder.
#
#   plugins/ghidra/scripts/toolchain-ghidra.sh [stage]
#
# Environment:
#   DOWNLOADS  the downloads folder (default $LOCALAPPDATA/Noema/downloads), holding the two extracted trees
#              ghidra-12.2-extracted/ghidra_12.2_PUBLIC and temurin-21.0.13.1-extracted/jdk-21.0.13.1+2
#              (pins.json records their download hashes; nothing here downloads)
#   NOEMA      the noema executable (default .lake/build/bin/noema.exe)
#
# The tree is `jdk/` (the JDK without jmods and the source archive) and `ghidra/` (the install without docs, the
# GPL support sources, extensions, debugger modules, the server and the docker files).  The binary is
# jdk/bin/java.exe.  Ghidra's launch scripts need cmd.exe, which the AppContainer cannot run, so the run
# (plugins/ghidra/scripts/ghidra-run.sh) starts java.exe with Ghidra's own class path.
set -eu
cd "$(dirname "$0")/../../.."
NOEMA="${NOEMA:-.lake/build/bin/noema.exe}"
DL="${DOWNLOADS:-$LOCALAPPDATA/Noema/downloads}"
G="$DL/ghidra-12.2-extracted/ghidra_12.2_PUBLIC"
J="$DL/temurin-21.0.13.1-extracted/jdk-21.0.13.1+2"
[ -d "$G" ] && [ -d "$J" ] || { echo "missing the extracted downloads under $DL" >&2; exit 1; }
mkdir -p out/toolchain
"$NOEMA" toolchain manifest jdk/bin/java.exe \
  --src "jdk=$J" --src "ghidra=$G" \
  --exclude jdk/jmods --exclude jdk/lib/src.zip \
  --exclude ghidra/docs --exclude ghidra/GPL --exclude ghidra/Extensions --exclude ghidra/docker \
  --exclude ghidra/server --exclude ghidra/Ghidra/.dbDirLock --exclude ghidra/Ghidra/Debug \
  --out out/toolchain/ghidra-tree.json
echo "wrote out/toolchain/ghidra-tree.json"
if [ "${1:-}" = "stage" ]; then "$NOEMA" toolchain stage out/toolchain/ghidra-tree.json; fi
