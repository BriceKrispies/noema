#!/usr/bin/env bash
# The routine test run (WG-6266).
#
#   scripts/test.sh           routine run: sampled sweeps, one evidence fixture per rule
#   scripts/test.sh --full    full sweeps and every evidence fixture (not budgeted)
#
# Builds the test executables (not counted in the budget), then runs each routine test exe, at
# most two at a time, and prints each exe's wall time and the total wall time of the run.  Exits
# non-zero if any test fails, or, in routine mode, if the total exceeds the 60 s cap.
# Each exe's full output is kept in out/test/<exe>.log.
set -u
cd "$(dirname "$0")/.." || exit 2

CAP_MS=60000
FULL=0
[ "${1:-}" = "--full" ] && FULL=1

# target  exe  extra-argument  lane
# The two lanes are the two test processes allowed at once; each runs its tests one after another.
# Native, primitive and tool tests call `lake build Noema:static NoemaShell:static` (NativeBuild.ensureRuntime)
# inside their process; the untimed build step above has built those archives, so that call is a no-op, and
# a no-op rewrites no olean, trace or archive (checked by file times, WG-6275).
# Lane balance (WG-6278): each lane's sum of warm wall times, measured in the final runs, is about 32 s.
#   lane A: evidence 16 s, container 5, tool 5, native 4, store 1, replay 1       = 32 s
#   lane B: primitive 9 s, gcc 14, wasm 5, gate 4, render 0.1                      = 32 s
# Before WG-6278 the lanes were "lean" = evidence alone (29 s) and "free" = all others (46 s), so the
# free lane set the length of every run.  Rebalance by re-measuring the warm wall times, not by moving
# tests blindly.
TESTS="
noemaevidencetest noema-evidence-test takes-full A
noemaprimitivetest noema-primitive-test - B
noemanativetest noema-native-test - A
noematooltest noema-tool-test - A
noemastoretest noema-store-test - A
noemagcctest noema-gcc-test - B
noemacontainertest noema-container-test - A
noemareplaytest noema-replay-test - A
noemanynrendertest noema-nyn-render-test - B
noemagatetest noema-gate-test takes-full B
noemawasmnumdiff noema-wasm-num-diff takes-full B
"

# Build every test executable first, then warm every cache the timed tests use (WG-6275, WG-6278).  Not part
# of the timed run.  The caches, and what fills each:
#   - the native runtime archives (the targets NativeBuild.ensureRuntime builds): the lake build below;
#   - the persistent staged toolchain (ProofCheck.ensureStage, keyed on lean.exe): `noema-evidence-test --warm`;
#   - the native program cache out/native/<sha256> (NativeBuild.buildNative, keyed on the generated source and
#     the runtime archive hashes, so every kernel or primitive change empties it): `noema-native-test --warm`
#     builds every case's program without running it;
#   - the primitive test's exec.native program, which comes out of its attestation flow and has no
#     warm mode: that test runs once here, untimed; its own checks run again in the timed run.
# The verdict cache of the Lean checker is per process, on purpose: no verdict is reused across runs.
targets=$(echo "$TESTS" | awk 'NF {print $1}' | tr '\n' ' ')
build_start=$(date +%s%N)
if ! lake build $targets Noema:static NoemaShell:static > out-test-build.log 2>&1; then
  grep -E "^error" out-test-build.log | head -20
  echo "build failed (see out-test-build.log)"
  exit 1
fi
if ! ./.lake/build/bin/noema-evidence-test.exe --warm >> out-test-build.log 2>&1; then
  tail -5 out-test-build.log
  echo "cache warm-up failed (see out-test-build.log)"
  exit 1
fi
if ! ./.lake/build/bin/noema-native-test.exe --warm >> out-test-build.log 2>&1; then
  tail -5 out-test-build.log
  echo "native cache warm-up failed (see out-test-build.log)"
  exit 1
fi
./.lake/build/bin/noema-primitive-test.exe >> out-test-build.log 2>&1
echo "primitive warm-up rc=$? (its failures show in the timed run)" >> out-test-build.log
build_ms=$(( ($(date +%s%N) - build_start) / 1000000 ))
rm -f out-test-build.log

mkdir -p out/test
rm -f out/test/*.log out/test/*.result

# Runs one exe; writes "<rc> <wall_ms>" to out/test/<exe>.result.
run_one() {
  local exe=$1 extra=$2
  local args=()
  [ "$extra" = "takes-full" ] && [ "$FULL" = 1 ] && args=(--full)
  local s e rc
  s=$(date +%s%N)
  "./.lake/build/bin/$exe.exe" "${args[@]}" > "out/test/$exe.log" 2>&1
  rc=$?
  e=$(date +%s%N)
  echo "$rc $(( (e - s) / 1000000 ))" > "out/test/$exe.result"
}

# Runs every test of one lane, one after another.
run_lane() {
  local lane=$1 target exe extra tag
  while read -r target exe extra tag; do
    [ -z "${target:-}" ] && continue
    [ "$tag" = "$lane" ] || continue
    run_one "$exe" "${extra:-}"
  done < <(echo "$TESTS" | awk 'NF')
}

run_start=$(date +%s%N)
run_lane A &
run_lane B &
wait
run_ms=$(( ($(date +%s%N) - run_start) / 1000000 ))

fail=0
echo "build (not timed): $(awk "BEGIN{printf \"%.1f\", $build_ms/1000}") s"
printf "%-24s %4s %8s\n" "test" "rc" "wall"
while read -r target exe extra tag; do
  [ -z "${target:-}" ] && continue
  read -r rc ms < "out/test/$exe.result"
  printf "%-24s %4s %7ss\n" "$exe" "$rc" "$(awk "BEGIN{printf \"%.1f\", $ms/1000}")"
  if [ "$rc" != 0 ]; then
    fail=1
    echo "----- $exe (last 15 lines) -----"
    tail -15 "out/test/$exe.log"
    echo "----------------------------------"
  fi
done < <(echo "$TESTS" | awk 'NF')

total_s=$(awk "BEGIN{printf \"%.1f\", $run_ms/1000}")
if [ "$FULL" = 1 ]; then
  echo "total (full, two lanes): ${total_s} s   (not budgeted)"
else
  echo "total (routine, two lanes): ${total_s} s   cap 60 s"
  if [ "$run_ms" -gt "$CAP_MS" ]; then
    echo "over the 60 s cap"
    fail=1
  fi
fi
if [ "$fail" = 0 ]; then echo "RESULT: PASS"; else echo "RESULT: FAIL"; fi
exit "$fail"
