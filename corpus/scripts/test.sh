#!/usr/bin/env bash
# Acceptance run: fresh seeded database, both services, tests/acceptance/run.py.
# Services are stopped on every exit path. Run from anywhere.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ROOT
source "$ROOT/scripts/lib/services.sh"

status=0
run_python_against_services test tests/acceptance/run.py || status=$?
if [ "$status" -eq 0 ]; then
  echo "PASS acceptance (run directory: $RUN)"
else
  echo "FAIL acceptance, exit $status (run directory: $RUN)"
fi
exit "$status"
