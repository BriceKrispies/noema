#!/usr/bin/env bash
# The same recorded commands through nyn's own executor and through the Noema machine, each against the recording
# stand-in vulkan-1.dll (plugins/nyn/harness/fakevk.c); the two call logs are diffed (WG-6397). No GPU. A coordinator check.
#   scripts/devcalls.sh [TRACE_DIR [COMMANDS]]
set -u
cd "$(dirname "$0")/.." || exit 2
WW=$(pwd -W)
TC="${NOEMA_LEAN_TOOLCHAIN:-$(cygpath -m "$HOME")/.elan/toolchains/leanprover--lean4---v4.36.0}"
TRACE="${1:-C:/dev/nyn-consolidate/golden1/trace}"
N="${2:-11400}"
export PATH="$(cygpath -u "$TC/bin"):$PATH"
GCC=./.lake/build/bin/noema-fxdev.exe
mkdir -p out/devtrace out/devfake out/devcalls
python scripts/devtrace.py "$TRACE" out/devtrace/script.bin "$N" "${NOWRITES:-keep}" "${START:-0}" || exit 1
python scripts/devfakevk.py || exit 1
$GCC gcc "$WW/out/devfake/fakevk.c" "$WW/out/devfake/vulkan-1.dll" -shared -nostartfiles -nodefaultlibs -Wl,-e,DllMain -O1 -std=gnu11 -w -lmsvcrt -lkernel32 || exit 1
lake exe noemafxdevemit smoke-dll "$WW" out/devcalls/noema.c || exit 1
python scripts/devnynsmoke.py || exit 1
$GCC gcc "$WW/out/devcalls/noema.c" "$WW/out/devcalls/noema.exe" -O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11 -w -Wl,--stack,1073741824 -luser32 -lgdi32 || exit 1
$GCC gcc "$WW/out/devcalls/nyn.c" "$WW/out/devcalls/nyn.exe" -O2 -fwrapv -fno-strict-aliasing -std=gnu11 -w -Wl,--stack,1073741824 -luser32 -lgdi32 || exit 1
for who in nyn noema; do
  timeout 900 ./.lake/build/bin/noema-sandbox-demo.exe "$WW/out/devcalls/$who.exe" \
    --grant-r "C:/dev/nyn-consolidate/stack2/build/spv" --grant-r "$WW/out/devtrace" --grant-r "$WW/out/devfake" --grant-w "$WW/out/devcalls" \
    --mem 8589934592 --cpu 600000 --wall 600000 -- "$WW/out/devtrace/script.bin" "$WW/out/devfake/vulkan-1.dll" "$WW/out/devcalls/$who.log" 2>&1 | grep -a "commands \|EXIT\|no recording" 
done
python scripts/devcalls.py out/devcalls/nyn.log out/devcalls/noema.log
