#!/usr/bin/env bash
# The checker export (TSX1) of the Quarry web project, run under the sandbox with an 8 GB cap (WG-6596, WG-6541's exporter).
#   TSLIB=<directory holding the pinned typescript.js> plugins/typescript/scripts/export-web.sh OUT.tsx1
# NODE defaults to the standard install. node needs --preserve-symlinks under the sandbox's AppContainer.
set -euo pipefail
cd "$(dirname "$0")/../../.."
: "${TSLIB:?set TSLIB to the directory holding the pinned typescript.js (plugins/typescript/pins.json)}"
NODE="${NODE:-C:\Program Files\nodejs\node.exe}"
w() { cygpath -w "$1"; }
OUT="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
exec .lake/build/bin/noema-sandbox-demo.exe "$NODE" --grant-r "$(w "$PWD/corpus")" --grant-r "$(w "$PWD/plugins/typescript/export")" --grant-r "$(w "$PWD/runtime/telemetry")" --grant-r "$(w "$PWD/runtime/compute")" \
  --grant-r "$TSLIB" --grant-w "$(w "$(dirname "$OUT")")" --mem 8000000000 --cpu 600000 --wall 300000 -- \
  --preserve-symlinks --preserve-symlinks-main "$(w "$PWD/plugins/typescript/export/tsexport.cjs")" --tslib "$TSLIB" \
  --project "$(w "$PWD/corpus/web/tsconfig.json")" --out "$(w "$OUT")"
