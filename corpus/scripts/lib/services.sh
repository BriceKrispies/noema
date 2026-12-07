# Shared helpers for smoke.sh, test.sh and bench.sh. Source it; do not run it.
#
# Callers set ROOT (corpus root, absolute) before sourcing. Everything else is
# derived here. A run directory is always new: it is created with a plain mkdir,
# never reused and never deleted.

ROOT="${ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
SERVER_URL="http://127.0.0.1:7410"
DOTNET_URL="http://127.0.0.1:7411"
SERVER_PID=""
DOTNET_PID=""

# Windows-native programs (the .exe, dotnet, sqlite3, python) get Windows paths.
winpath() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s\n' "$1"; fi
}

new_run_dir() { # prefix -> sets RUN (absolute); fails if the directory already exists
  local prefix="$1" stamp
  stamp="$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$ROOT/out"
  RUN="$ROOT/out/$prefix-$stamp"
  if ! mkdir "$RUN" 2>/dev/null; then
    echo "run directory already exists, not reusing it: $RUN" >&2
    return 1
  fi
  DB="$RUN/quarry.db"
}

seed_fresh_db() { # needs RUN and DB
  if [ -e "$DB" ]; then
    echo "database already exists: $DB" >&2
    return 1
  fi
  python "$ROOT/tools/seed.py" "$DB" | tee "$RUN/seed.log"
}

# elapsed_ms <start ns> <end ns> -> milliseconds with three decimals
elapsed_ms() {
  local us=$(( ($2 - $1) / 1000 ))
  printf '%d.%03d' $((us / 1000)) $((us % 1000))
}

# start_services: starts both services, then polls both health endpoints every
# 50 ms. For each service it records the wall time from just before its process
# starts to its first healthy answer, and writes <run dir>/cold-start.json.
# Needs RUN and DB; sets SERVER_PID and DOTNET_PID.
start_services() {
  export QUARRY_DB="$(winpath "$DB")"
  export QUARRY_WEB_ROOT="$(winpath "$ROOT/web")"
  export QUARRY_PORT=7410
  export QUARRY_FEE_LIB="$(winpath "$ROOT/target/debug/quarry_fees.dll")"
  export QUARRY_RULES_DIR="$(winpath "$ROOT/dotnet/Quarry.Rules/bin/Debug/net10.0")"
  export QUARRY_DOTNET_PORT=7411

  local t_server t_dotnet ms_server="" ms_dotnet="" i
  t_server=$(date +%s%N)
  "$ROOT/target/debug/quarry-server.exe" >"$RUN/server.log" 2>&1 &
  SERVER_PID=$!
  t_dotnet=$(date +%s%N)
  dotnet "$ROOT/dotnet/Quarry.Service/bin/Debug/net10.0/Quarry.Service.dll" >"$RUN/dotnet.log" 2>&1 &
  DOTNET_PID=$!

  for ((i = 0; i < 600; i++)); do # 600 polls x 50 ms: at most 30 s
    if [ -z "$ms_server" ] && curl -fsS --max-time 1 "$SERVER_URL/api/health" >/dev/null 2>&1; then
      ms_server=$(elapsed_ms "$t_server" "$(date +%s%N)")
    fi
    if [ -z "$ms_dotnet" ] && curl -fsS --max-time 1 "$DOTNET_URL/health" >/dev/null 2>&1; then
      ms_dotnet=$(elapsed_ms "$t_dotnet" "$(date +%s%N)")
    fi
    if [ -n "$ms_server" ] && [ -n "$ms_dotnet" ]; then break; fi
    sleep 0.05
  done

  if [ -z "$ms_server" ] || [ -z "$ms_dotnet" ]; then
    echo "services did not both become healthy within 30 s (server: ${ms_server:-no}, dotnet: ${ms_dotnet:-no})" >&2
    return 1
  fi
  printf '{"server": {"ms": %s}, "dotnet": {"ms": %s}}\n' "$ms_server" "$ms_dotnet" >"$RUN/cold-start.json"
}

stop_services() { # safe to call twice; stops only the PIDs this shell started
  local pid
  for pid in "$SERVER_PID" "$DOTNET_PID"; do
    [ -n "$pid" ] || continue
    if kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
      sleep 1
      kill -9 "$pid" 2>/dev/null || true
    fi
    wait "$pid" 2>/dev/null || true
  done
  SERVER_PID=""
  DOTNET_PID=""
}

# Full cycle used by test.sh and bench.sh: new run directory, fresh seed, both
# services, one Python program, services stopped on every exit path.
run_python_against_services() { # prefix, python program path, extra args...
  local prefix="$1" program="$2"
  shift 2
  new_run_dir "$prefix" || return 1
  trap stop_services EXIT
  seed_fresh_db || return 1
  start_services || return 1
  python "$ROOT/$program" \
    --server "$SERVER_URL" \
    --dotnet "$DOTNET_URL" \
    --db "$(winpath "$DB")" \
    --fee-lib "$(winpath "$ROOT/target/debug/quarry_fees.dll")" \
    --wasm "$(winpath "$ROOT/target/wasm32-unknown-unknown/release/quarry_fees.wasm")" \
    --out "$(winpath "$RUN")" \
    "$@"
}
