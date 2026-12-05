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
# Lane "lean" holds the evidence run alone: it imports the Noema oleans in sandboxed Lean processes.
# Lane "free" holds the rest.  Native, primitive and tool tests call `lake build Noema:static
# NoemaShell:static` (NativeBuild.ensureRuntime) inside their process; the untimed build step above has
# built those archives, so that call is a no-op, and a no-op rewrites no olean, trace or archive (checked
# by file times, WG-6275).  Measured: putting them beside the evidence run made the two lanes compete for
# the CPU and did not shorten the run.
TESTS="
noemaevidencetest noema-evidence-test takes-full lean
noemanativetest noema-native-test - free
noemaprimitivetest noema-primitive-test - free
noematooltest noema-tool-test - free
noemastoretest noema-store-test - free
noemagcctest noema-gcc-test - free
noemacontainertest noema-container-test - free
noemareplaytest noema-replay-test - free
noemanynrendertest noema-nyn-render-test - free
noemagatetest noema-gate-test takes-full free
noemawasmnumdiff noema-wasm-num-diff takes-full free
"

# Build every test executable first, then warm the caches the timed tests use (WG-6275): the native
# runtime archives (the same targets NativeBuild.ensureRuntime builds) and the persistent staged toolchain
# (`noema-evidence-test --warm`, ProofCheck.ensureStage).  Not part of the timed run.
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
run_lane lean &
run_lane free &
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
