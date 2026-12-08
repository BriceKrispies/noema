#!/usr/bin/env bash
# The named example queries over the Quarry store (WG-6596), each answered from the store only. Their outputs are committed in
# plugins/query/expected/ and were checked by hand against the Quarry sources (the sites name file, line and column).
#   plugins/query/examples.sh DB            compare every answer with its expected file (exit 1 on a difference)
#   plugins/query/examples.sh DB --update   rewrite the expected files
set -euo pipefail
cd "$(dirname "$0")/../.."
DB="$1"; MODE="${2:-check}"
EX=plugins/query/expected
mkdir -p "$EX"
bad=0
ex() { # name, args...
  local name="$1"; shift
  local got; got="$(bash scripts/noema-query.sh "$DB" "$@" | tr -d '\r')"
  if [ "$MODE" = "--update" ]; then printf '%s\n' "$got" > "$EX/$name.txt"
  elif ! diff -u "$EX/$name.txt" <(printf '%s\n' "$got") > /dev/null; then echo "DIFFERS: $name"; bad=1; else echo "ok: $name"; fi
}
ex callers-list-tools callers quarry_server::routes::list_tools --depth 3
ex callers-run-maintenance callers MaintenanceRunner.RunAsync --depth 4
ex callers-cancel-reservation callers quarry_server::routes::cancel_reservation --depth 3
ex users-audit-events users audit_events
ex users-fee-ledger-amount users fee_ledger.amount_cents
ex users-members-tier users members.tier
ex readers-weekend-days readers fees.weekend_days
ex readers-app-title readers app.title
ex readers-maintenance-rules readers maintenance.rules
ex effects-routes-settings effects quarry_server::routes::settings
ex effects-cancel-reservation effects quarry_server::routes::cancel_reservation
ex effects-get-json effects ts-syntax:web/src/api.ts:getJson
ex effects-python-seed-main effects tools/seed.py:main
ex callers-python-seed callers tools/seed.py:apply_schema_and_migrations --depth 2
ex users-sql-ddl-tools users tools
exit $bad
