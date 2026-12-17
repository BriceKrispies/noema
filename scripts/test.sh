#!/usr/bin/env bash
# The test run (WG-6266, WG-6324): one mode, one budget.
#
#   scripts/test.sh     builds the test executables, runs every test, prints each exe's wall time and
#                       the total wall time of the run; fails if a test fails or the total exceeds the
#                       60 s cap.  There are no other modes.
#
# The heavy coordinator checks that cannot fit the budget are not here: the bootstrap fixpoint and the
# whole-valley emission run with `scripts/cstage.sh` (docs/design/c-emitter.md, sections 10-14).
#
# Builds the test executables (not counted in the budget), then runs each test exe, at most two at a
# time, and prints each exe's wall time and the total wall time of the run.  Each exe's full output is
# kept in out/test/<exe>.log.
set -u
cd "$(dirname "$0")/.." || exit 2
# the test executables that interpret Lean load the runtime DLL of the toolchain (PATH) and import
# the repository's modules from its build (LEAN_PATH), as `lake env` sets them
export PATH="$(lake env printenv PATH)"
export LEAN_PATH="$(lake env printenv LEAN_PATH)"

CAP_MS=60000
if [ $# -ne 0 ]; then
  echo "usage: scripts/test.sh"; exit 2
fi

# exe  lane
# Two lanes run at once; the total is the longer lane.  Rebalance by re-measuring the wall times.
# The C backend test, the gcc test and the gate test compile through the pinned gcc tool object; the data copy and
# the compiled C backend batches (the compile cache out/cbackend-cache) are made in the untimed build step first
# (`noema-cbackend-test --warm`).
TESTS="
noema-cbackend-test A
noema-gcc-test A
noema-evidence-test A
noema-gate-test A
noema-filemeta-test A
noema-store-test A
noema-primitive-test B
noema-target-test B
noema-container-test B
noema-tool-test B
noema-native-test B
noema-wasm-num-diff B
noema-replay-test A
noema-startup-test B
noema-nyn-render-test B
noema-lang-test B
noema-rust-target-test A
noema-host-test B
noema-docs A
typescript-rename-golden B
noema-ingest-test A
native-branches A
native-revisions A
"

# Build every test executable first, then warm every cache the timed tests use (WG-6275, WG-6278).  Not
# part of the timed run.  The caches, and what fills each:
#   - the native runtime archives (the targets NativeBuild.ensureRuntime builds): the lake build below;
#   - the persistent staged toolchain (ProofCheck.ensureStage, keyed on lean.exe): `noema-evidence-test --warm`;
#   - the native program cache out/native/<sha256> (keyed on the generated source and the runtime archive
#     hashes): `noema-native-test --warm` builds every case's program without running it;
#   - the pinned gcc's data copy (PinnedGcc.provision) and the compiled executables of the C backend test's batches
#     (out/cbackend-cache, keyed on the pinned tool object and the C text; the runs are never cached):
#     `noema-cbackend-test --warm`;
#   - the primitive test's exec.native program, which has no warm mode: that test runs once here, untimed.
#   - the first sandboxed Lean launch on freshly built Noema oleans (WG-6405): measured at 80-200 s, against
#     4-7 s for every later launch of the same content (the machine's antivirus is busy examining the new
#     content).  The primitive run below is the first such launch, so it pays that once, untimed; each
#     warm-up step's seconds are printed so a slow warm-up shows where it went.
# The verdict cache of the Lean checker is per process, on purpose: no verdict is reused across runs.
build_start=$(date +%s%N)
# the lake target of an exe is its name without the hyphens (noema-gate-test -> noemagatetest), except where the
# lakefile names the target differently: noema-rust-target-test is the lean_exe noemaruststarget
# noemacli (noema.exe) is the executable the ingest test runs on its fixture (WG-7042)
# noemaleanbatch is the batch checker that ProofCheck.checkMany launches (one Lean process for all proofs);
# without it the primitive and evidence tests fall back to one Lean process per proof
targets=$(echo "$TESTS" | awk 'NF && $1 != "typescript-rename-golden" && $1 != "native-branches" && $1 != "native-revisions" {print $1}' | tr -d '-' | sed 's/^noemarusttargettest$/noemaruststarget/')
if ! lake build $targets noemats noemaquery noemaleanbatch noemaleanindex noemalang noemacli Noema:static NoemaShell:static > out-test-build.log 2>&1; then
  grep -E "^error" out-test-build.log | head -20
  echo "build failed (see out-test-build.log)"
  exit 1
fi
step_s=$((build_start / 1000000000))
step_done() { local n=$(date +%s); echo "warm-up $1: $(( n - step_s )) s" >> out-test-build.log; step_s=$n; }
step_done "lake build"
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
for t in noema-filemeta-test noema-startup-test; do
  if ! ./.lake/build/bin/$t.exe --warm >> out-test-build.log 2>&1; then
    tail -5 out-test-build.log
    echo "$t compile warm-up failed (see out-test-build.log)"
    exit 1
  fi
done
if ! ./.lake/build/bin/noema-cbackend-test.exe --warm >> out-test-build.log 2>&1; then
  tail -5 out-test-build.log
  echo "pinned gcc provisioning failed (see out-test-build.log)"
  exit 1
fi
step_done "gcc, native, evidence warm-ups"
./.lake/build/bin/noema-primitive-test.exe >> out-test-build.log 2>&1
step_done "primitive test"
echo "primitive warm-up rc=$? (its failures show in the timed run)" >> out-test-build.log
build_ms=$(( ($(date +%s%N) - build_start) / 1000000 ))
grep '^warm-up ' out-test-build.log | sed 's/^/build (not timed) /'
rm -f out-test-build.log

mkdir -p out/test
rm -f out/test/*.log out/test/*.result

# Avoid launching a separate date process twice per executable on Windows.
# Keep the outer budget clock independent of these per-test measurements.
test_clock_us() {
  if [[ -n ${EPOCHREALTIME:-} ]]; then
    clock_us=${EPOCHREALTIME/./}
    clock_us=${clock_us/,/}
  else
    clock_us=$(( $(date +%s%N) / 1000 ))
  fi
}

# Runs one exe; writes "<rc> <wall_ms>" to out/test/<exe>.result.
run_one() {
  local exe=$1
  local s e rc
  test_clock_us; s=$clock_us
  if [ "$exe" = typescript-rename-golden ]; then
    python scripts/check-typescript-store-edit.py --compiler-golden > "out/test/$exe.log" 2>&1
  elif [ "$exe" = native-branches ]; then
    (python scripts/check-native-branches.py && python scripts/check-native-branches-adversarial.py) > "out/test/$exe.log" 2>&1
  elif [ "$exe" = native-revisions ]; then
    (python scripts/check-semantic-revisions.py && python scripts/check-semantic-revisions-adversarial.py) > "out/test/$exe.log" 2>&1
  else
    "./.lake/build/bin/$exe.exe" > "out/test/$exe.log" 2>&1
  fi
  rc=$?
  test_clock_us; e=$clock_us
  echo "$rc $(( (e - s) / 1000 ))" > "out/test/$exe.result"
}

# Runs every test of one lane, one after another.
run_lane() {
  local lane=$1 exe tag
  while read -r exe tag; do
    [ -z "${exe:-}" ] && continue
    [ "$tag" = "$lane" ] || continue
    run_one "$exe"
  done < <(echo "$TESTS" | awk 'NF')
}

# The shell people run needs no Lean toolchain runtime (WG-7048): started from a temp directory with every Lean/elan
# entry removed from PATH it must answer rpc noema.describe.  Part of the timed run (well under a second).
run_start=$(date +%s%N)
startup_rc=0
python scripts/check-shell-startup.py > out/test/shell-startup.log 2>&1 || startup_rc=$?
run_lane A &
run_lane B &
wait
run_ms=$(( ($(date +%s%N) - run_start) / 1000000 ))

fail=0
if [ "$startup_rc" != 0 ]; then
  fail=1
  echo "----- shell startup without the Lean toolchain on PATH -----"
  cat out/test/shell-startup.log
  echo "------------------------------------------------------------"
else
  echo "shell startup without Lean on PATH: $(cat out/test/shell-startup.log)"
fi
echo "build (not timed): $(awk "BEGIN{printf \"%.1f\", $build_ms/1000}") s"
printf "%-24s %4s %8s\n" "test" "rc" "wall"
while read -r exe tag; do
  [ -z "${exe:-}" ] && continue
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
echo "total (two lanes): ${total_s} s   cap 60 s"
if [ "$run_ms" -gt "$CAP_MS" ]; then
  echo "over the 60 s cap"
  fail=1
fi
if [ "$fail" = 0 ]; then echo "RESULT: PASS"; else
  # Keep the failing run's per-exe logs: the next run overwrites out/test (WG-6424).
  keep="out/test-fail/$(date +%Y%m%d-%H%M%S)"; mkdir -p "$keep" && cp out/test/*.log "$keep"/ 2>/dev/null
  echo "RESULT: FAIL (logs kept in $keep)"; fi
exit "$fail"
