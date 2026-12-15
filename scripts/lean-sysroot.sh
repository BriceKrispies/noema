#!/usr/bin/env bash
# Prints the Lean sysroot of this checkout: the elan toolchain named by lean-toolchain, read directly because
# `lake env` costs seconds per call. Falls back to `lake env` when the toolchain is not where elan keeps it.
set -euo pipefail
cd "$(dirname "$0")/.."
tc="$(< lean-toolchain)"; tc="${tc//$'\r'/}"; tc="${tc//$'\n'/}"
name="${tc//\//--}"; name="${name//:/---}"
dir="${ELAN_HOME:-$HOME/.elan}/toolchains/$name"
if [ -f "$dir/bin/libleanshared.dll" ] || [ -x "$dir/bin/lean" ] || [ -f "$dir/bin/lean.exe" ]; then
  echo "$dir"
else
  lake env printenv LEAN_SYSROOT
fi
