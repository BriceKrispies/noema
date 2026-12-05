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
# Lane "lean": runs Lean or lake (evidence imports the Noema oleans; native, primitive and tool
# build through `lake build` inside the test process).  Those run one after another, never beside
# each other: a concurrent `lake build` made the evidence run fail with "unknown module" (WG-6266).
# Lane "free": no Lean, no lake.  The two lanes are the two test processes allowed at once.
TESTS="
noemaevidencetest noema-evidence-test takes-full lean
noemanativetest noema-native-test - lean
noemaprimitivetest noema-primitive-test - lean
noematooltest noema-tool-test - lean
noemastoretest noema-store-test - free
noemagcctest noema-gcc-test - free
noemacontainertest noema-container-test - free
noemagatetest noema-gate-test takes-full free
noemawasmnumdiff noema-wasm-num-diff takes-full free
"

# Build every test executable first.  Not part of the timed run.
targets=$(echo "$TESTS" | awk 'NF {print $1}' | tr '\n' ' ')
build_start=$(date +%s%N)
if ! lake build $targets > out-test-build.log 2>&1; then
  grep -E "^error" out-test-build.log | head -20
  echo "build failed (see out-test-build.log)"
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
