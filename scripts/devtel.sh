#!/usr/bin/env bash
# The overhead of the telemetry (WG-6472) on the device replay: the Noema executor against the recording stand-in
# vulkan-1.dll, no GPU, once without and once with `--telemetry`, RUNS times each, under the sandbox driver with a memory
# cap and a wall limit.  Prints the replay wall of each run (the command loop of dev_smoke, `clock()`), the minimum of each
# arm (a shared machine only ever adds time) and the overhead of the telemetry arm.
#   scripts/devtel.sh [RUNS [HZ [TRACE_DIR [COMMANDS]]]]      BUILD=1 builds out/devcalls/noema.exe from the current sources
# The last telemetry run's trace stays at out/devcalls/tel.ntel; read it with
#   .lake/build/bin/noema-telreport.exe out/devcalls/tel.ntel --exe out/devcalls/noema.exe
set -u
cd "$(dirname "$0")/.." || exit 2
WW=$(pwd -W)
RUNS="${1:-5}"
HZ="${2:-1000}"
TC="${NOEMA_LEAN_TOOLCHAIN:-$(cygpath -m "$HOME")/.elan/toolchains/leanprover--lean4---v4.36.0}"
TRACE="${3:-C:/dev/nyn-consolidate/golden1/trace}"
N="${4:-11400}"
export PATH="$(cygpath -u "$TC/bin"):$PATH"
GCC=./.lake/build/bin/noema-fxdev.exe
mkdir -p out/devtrace out/devfake out/devcalls
if [ "${BUILD:-0}" = 1 ] || [ ! -f out/devcalls/noema.exe ]; then
  python scripts/devtrace.py "$TRACE" out/devtrace/script.bin "$N" "${NOWRITES:-keep}" "${START:-0}" > /dev/null || exit 1
  python scripts/devfakevk.py > /dev/null || exit 1
  $GCC gcc "$WW/out/devfake/fakevk.c" "$WW/out/devfake/vulkan-1.dll" -shared -nostartfiles -nodefaultlibs -Wl,-e,DllMain -O1 -std=gnu11 -w -lmsvcrt -lkernel32 || exit 1
  lake exe noemafxdevemit smoke-dll "$WW" out/devcalls/noema.c > /dev/null || exit 1
  $GCC gcc "$WW/out/devcalls/noema.c" "$WW/out/devcalls/noema.exe" -O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11 -w -Wl,--stack,1073741824 -luser32 -lgdi32 || exit 1
fi
run() { # $1 label, rest: extra program arguments
  local label="$1"; shift
  timeout 900 ./.lake/build/bin/noema-sandbox-demo.exe "$WW/out/devcalls/noema.exe" \
    --grant-r "C:/dev/nyn-consolidate/stack2/build/spv" --grant-r "$WW/out/devtrace" --grant-r "$WW/out/devfake" --grant-w "$WW/out/devcalls" \
    --mem 8589934592 --cpu 600000 --wall 600000 -- "$WW/out/devtrace/script.bin" "$WW/out/devfake/vulkan-1.dll" "$WW/out/devcalls/tel-$label.log" "$@" 2>&1 \
    | grep -a "^replay:\|mismatches\|^process:\|EXIT\|^telemetry:" | tr '\n' ' '
  echo
}
for r in $(seq 1 "$RUNS"); do
  echo "run $r off: $(run off)"
  echo "run $r on : $(run on --telemetry "$WW/out/devcalls/tel.ntel" --telemetry-hz "$HZ")"
done | tee out/devcalls/devtel.txt
awk '
  /^run [0-9]+ off/ { for (i = 1; i <= NF; i++) if ($i == "replay:") { v = $(i + 1) + 0; if (!("off" in m) || v < m["off"]) m["off"] = v; s["off"] += v; n["off"]++ } }
  /^run [0-9]+ on / { for (i = 1; i <= NF; i++) if ($i == "replay:") { v = $(i + 1) + 0; if (!("on" in m) || v < m["on"]) m["on"] = v; s["on"] += v; n["on"]++ } }
  END { printf "replay wall: off min %.3f s mean %.3f s; on min %.3f s mean %.3f s; overhead of the minimum %.2f %%, of the mean %.2f %%\n",
        m["off"], s["off"] / n["off"], m["on"], s["on"] / n["on"], (m["on"] / m["off"] - 1) * 100, (s["on"] / n["on"] / (s["off"] / n["off"]) - 1) * 100 }' out/devcalls/devtel.txt
