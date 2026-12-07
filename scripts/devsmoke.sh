#!/usr/bin/env bash
# Replay of recorded device commands through the Noema logic and the glue, machine stubbed (WG-6397).
# No Vulkan, no GPU.  A coordinator check, not a suite test.
#   scripts/devsmoke.sh TRACE_DIR [COMMANDS [nowrites]]   extract, emit, build, run sandboxed (8 GiB cap)
#   REAL=1 scripts/devsmoke.sh ...   the REAL machine reads the layout/pipeline/group plans (Vulkan calls are fakes that succeed):
#     a plan the machine cannot read prints "REAL MACHINE refused op ..."; reply mismatches there are expected (no GPU data)
set -u
cd "$(dirname "$0")/.." || exit 2
WW=$(pwd -W)
TC="${NOEMA_LEAN_TOOLCHAIN:-$(cygpath -m "$HOME")/.elan/toolchains/leanprover--lean4---v4.36.0}"
TRACE="${1:-C:/dev/nyn-consolidate/golden1/trace}"
mkdir -p out/devtrace
python scripts/devtrace.py "$TRACE" out/devtrace/script.bin "${2:-400}" "${3:-keep}" "${START:-0}" || exit 1
if [ "${REAL:-}" = 1 ]; then
  python scripts/devvkfake.py out/devtrace/vkfake.h || exit 1
  lake exe noemafxdevemit smoke-real "$WW" out/devtrace/smoke.c || exit 1
else
  lake exe noemafxdevemit smoke "$WW" out/devtrace/smoke.c || exit 1
fi
PATH="$(cygpath -u "$TC/bin"):$PATH" ./.lake/build/bin/noema-fxdev.exe gcc "$WW/out/devtrace/smoke.c" "$WW/out/devtrace/smoke.exe" \
  -O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11 -w -Wl,--stack,1073741824 -luser32 -lgdi32 || exit 1
timeout 900 ./.lake/build/bin/noema-sandbox-demo.exe "$WW/out/devtrace/smoke.exe" \
  --grant-r "C:/dev/nyn-consolidate/stack2/build/spv" --grant-r "$WW/out/devtrace" \
  --mem 8000000000 --cpu 600000 --wall 600000 -- "$WW/out/devtrace/script.bin" ${SMOKE_ARGS:-}
