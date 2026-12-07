#!/usr/bin/env bash
# Quick smoke check. Creates a fresh run directory and a fresh seeded database,
# starts both services, checks a sample of their endpoints, the whole fee table
# through both services and wasm, one booking with its cancellation, the
# deliberate ledger mismatch and the maintenance run. Prints PASS or FAIL per
# check and exits non-zero on any FAIL. Services are stopped on every exit path.
#
# The acceptance suite (scripts/test.sh) and the benchmark (scripts/bench.sh) are
# separate; this file stays small on purpose.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ROOT
source "$ROOT/scripts/lib/services.sh"

PASS_COUNT=0
FAIL_COUNT=0
pass() { echo "PASS $*"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { echo "FAIL $*"; FAIL_COUNT=$((FAIL_COUNT + 1)); }

# jcheck <json file> <python expression over j>: exit 0 when the expression is true.
jcheck() {
  python - "$1" "$2" <<'PY'
import json, sys
j = json.load(open(sys.argv[1], encoding="utf-8"))
sys.exit(0 if eval(sys.argv[2], {"j": j}) else 1)
PY
}

# req <method> <url> <out file> [json body] -> prints the HTTP status (000 if no answer)
req() {
  local method="$1" url="$2" out="$3" body="${4:-}"
  if [ -n "$body" ]; then
    curl -sS -o "$out" -w '%{http_code}' -X "$method" -H 'Content-Type: application/json' --data "$body" "$url" || true
  else
    curl -sS -o "$out" -w '%{http_code}' -X "$method" "$url" || true
  fi
}

# expect <name> <status wanted> <status got> <json file> [python expression]
expect() {
  local name="$1" want="$2" got="$3" file="$4" expr="${5:-True}"
  if [ "$got" != "$want" ]; then
    fail "$name (HTTP $got, wanted $want)"
  elif jcheck "$file" "$expr" 2>/dev/null; then
    pass "$name"
  else
    fail "$name (body check failed: $expr)"
  fi
}

dbq() { sqlite3 "$(winpath "$DB")" "$1"; }

# ---------------------------------------------------------------------------
new_run_dir smoke || exit 1
trap stop_services EXIT
echo "run directory: $RUN"
seed_fresh_db || exit 1
start_services || { echo "FAIL services did not start (see $RUN/server.log, $RUN/dotnet.log)"; exit 1; }
pass "services healthy"

T="$RUN/t.json"
# --- Rust server -----------------------------------------------------------
s=$(req GET "$SERVER_URL/api/health" "$T")
expect "rust health" 200 "$s" "$T" "j['ok'] is True and j['service']=='server' and j['feeVersion']=='quarry-fees 1.0.0'"

s=$(req GET "$SERVER_URL/api/tools" "$T")
expect "rust tools (retired excluded, by id)" 200 "$s" "$T" "[t['id'] for t in j]==sorted(t['id'] for t in j) and len(j)==10 and all(t['id']!=10 for t in j)"

s=$(req GET "$SERVER_URL/api/tools/5" "$T")
expect "rust tool 5 keeps its missing widget name" 200 "$s" "$T" "j['widget']=='ghost-widget'"

s=$(req GET "$SERVER_URL/api/tools/999" "$T")
expect "rust unknown tool is 404" 404 "$s" "$T" "j['code']==-14"

s=$(req GET "$SERVER_URL/api/members/1" "$T")
expect "rust member 1 prefs parsed" 200 "$s" "$T" "j['prefs']=={'theme':'dark','units':'metric'}"

s=$(req GET "$SERVER_URL/api/settings" "$T")
expect "rust settings: five keys" 200 "$s" "$T" "sorted(j)==sorted(['app.title','ui.widgets.default','maintenance.rules','fees.weekend_days','feature.flags'])"

s=$(req GET "$SERVER_URL/api/tools/1/availability?day=2026-01-06" "$T")
expect "rust availability skips the booked 09:00 slot" 200 "$s" "$T" "'09:00' not in j['freeSlots'] and '08:45' in j['freeSlots']"

s=$(req GET "$SERVER_URL/api/members/4/balance" "$T")
expect "rust member 4 balance is a number" 200 "$s" "$T" "isinstance(j['balanceCents'], int)"

s=$(req GET "$SERVER_URL/pages/dashboard" "$T")
if [ "$s" = 200 ] && python - "$T" <<'PY'
import json, re, sys
html = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r'<script type="application/json" id="bootstrap">(.*?)</script>', html, re.S)
b = json.loads(m.group(1))
sys.exit(0 if "settings" in b and "tools" in b else 1)
PY
then pass "rust dashboard page renders with bootstrap JSON"
else fail "rust dashboard page (HTTP $s, bootstrap JSON missing or invalid)"
fi

code=$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' "$SERVER_URL/" || true)
case "$code" in
  30[1278]\ *"/app/index.html") pass "rust root redirects to /app/index.html" ;;
  *) fail "rust root redirect (got: $code)" ;;
esac

# --- C# service ------------------------------------------------------------
s=$(req GET "$DOTNET_URL/health" "$T")
expect "dotnet health" 200 "$s" "$T" "j['ok'] is True and j['service']=='dotnet' and j['feeVersion']=='quarry-fees 1.0.0'"

s=$(req GET "$DOTNET_URL/reports/utilization" "$T")
expect "dotnet utilization is a list" 200 "$s" "$T" "isinstance(j, list) and all({'toolId','name','reservations','minutes'} <= set(r) for r in j)"

MIS=$(dbq "SELECT l.reservation_id FROM fee_ledger l JOIN reservations r ON r.id = l.reservation_id \
  WHERE l.source = 'server' AND l.amount_cents <> r.fee_cents ORDER BY 1;" | paste -sd, -)
s=$(req GET "$DOTNET_URL/reports/fees/4" "$T")
expect "dotnet fee report shows the seeded mismatch (member 4)" 200 "$s" "$T" "j['mismatches']==[$MIS] and j['mismatches']!=[]"

BEFORE_M=$(dbq "SELECT COUNT(*) FROM maintenance_logs;")
s=$(req POST "$DOTNET_URL/maintenance/run" "$T")
AFTER_M=$(dbq "SELECT COUNT(*) FROM maintenance_logs;")
expect "dotnet maintenance run answers both rules" 200 "$s" "$T" "len(j)==2 and all('rule' in r and 'written' in r for r in j)"
if [ "$AFTER_M" -gt "$BEFORE_M" ]; then pass "maintenance wrote rows ($BEFORE_M -> $AFTER_M)"; else fail "maintenance wrote no rows"; fi

# --- Fee table through both services ---------------------------------------
# class minutes tier flags expected-cents (negative = fee error code)
FEE_ROWS=(
  "0 15 0 0 25" "1 16 0 0 150" "2 60 1 0 720" "3 90 2 1 1890" "1 45 1 1 243"
  "0 1440 2 0 1800" "2 10 0 2 0" "1 7 1 1 81" "0 15 2 0 18" "1 15 2 1 67"
  "0 0 0 0 -1" "3 1441 0 0 -1" "7 15 0 0 -2" "0 15 5 0 -3" "0 15 0 4 -4"
)
for row in "${FEE_ROWS[@]}"; do
  read -r c m t f e <<<"$row"
  q="class=$c&minutes=$m&tier=$t&flags=$f"
  if [ "$e" -ge 0 ]; then want="j['feeCents']==$e"; wstatus=200; else want="j['code']==$e"; wstatus=422; fi
  s=$(req GET "$SERVER_URL/api/quote?$q" "$T")
  expect "rust quote $q" "$wstatus" "$s" "$T" "$want"
  s=$(req GET "$DOTNET_URL/quote?$q" "$T")
  expect "dotnet quote $q" "$wstatus" "$s" "$T" "$want"
done

if node "$ROOT/tools/wasm_fee_table.mjs" "$ROOT/target/wasm32-unknown-unknown/release/quarry_fees.wasm" >"$RUN/wasm.log" 2>&1; then
  pass "wasm fee table (see $RUN/wasm.log)"
else
  fail "wasm fee table (see $RUN/wasm.log)"
fi

# --- One booking and its cancellation --------------------------------------
# Member 3 (tier 2) books tool 2 for 30 minutes in 2027: 2 units x 75 x 75% = 112.
BODY='{"toolId":2,"memberId":3,"startsAt":"2027-03-01T10:00:00Z","endsAt":"2027-03-01T10:30:00Z","flags":0}'
s=$(req POST "$SERVER_URL/api/reservations" "$T" "$BODY")
expect "booking creates a reservation at 112 cents" 201 "$s" "$T" "j['feeCents']==112 and j['minutes']==30 and j['cancelled'] is False"
RID=$(python -c "import json,sys; print(json.load(open(sys.argv[1]))['id'])" "$T")

s=$(req GET "$SERVER_URL/api/members/3/balance" "$T")
expect "balance after booking is 112" 200 "$s" "$T" "j['balanceCents']==112"

s=$(req POST "$SERVER_URL/api/reservations/$RID/cancel" "$T")
expect "cancel answers cancelled true" 200 "$s" "$T" "j['cancelled'] is True"

REFUND=$(dbq "SELECT COALESCE(SUM(amount_cents), 0) FROM fee_ledger WHERE reservation_id = $RID AND source = 'trigger';")
if [ "$REFUND" = "-112" ]; then pass "trigger wrote the refund row (-112)"; else fail "trigger refund row (got $REFUND)"; fi

s=$(req GET "$SERVER_URL/api/members/3/balance" "$T")
expect "balance back to 0 after cancel" 200 "$s" "$T" "j['balanceCents']==0"

echo
echo "smoke: $PASS_COUNT passed, $FAIL_COUNT failed"
[ "$FAIL_COUNT" -eq 0 ]
