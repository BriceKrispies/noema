#!/usr/bin/env bash
# Benchmark run: fresh seeded database, both services, tests/bench/run.py.
# The figures go to <run dir>/bench.json. Services are stopped on every exit path.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ROOT
source "$ROOT/scripts/lib/services.sh"

status=0
run_python_against_services bench tests/bench/run.py || status=$?
if [ "$status" -eq 0 ]; then
  echo "PASS bench (figures: $RUN/bench.json)"
else
  echo "FAIL bench, exit $status (run directory: $RUN)"
fi
exit "$status"
