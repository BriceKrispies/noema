#!/usr/bin/env bash
# Negative test of noema-audit: the fixture library must trip every violation class.
set -euo pipefail
cd "$(dirname "$0")/.."
lake build NoemaAuditFixture noemaaudit
lake exe noemaaudit --root NoemaAuditFixture.Bad --manifest-dir /nonexistent \
  --expect-violations sorry,axiom,unsafe,partial,io,panic,concurrency,dialect > /dev/null
echo "audit fixture: all expected violation classes detected"
# Cut-over rule (WG-6471): a file naming a nyn checkout is refused when it has no allowlist entry.
lake exe noemaaudit --cutover-list NoemaAuditFixture/cutover-list.txt --cutover-allowlist /nonexistent \
  --expect-violations cutover-reference > /dev/null
echo "audit fixture: cut-over reference refused"
# Framework-name rule (NM-33): an exporter or Lean plugin file naming a framework namespace is refused when it has no
# allowlist entry.
lake exe noemaaudit --framework-list NoemaAuditFixture/framework-list.txt --framework-allowlist /nonexistent \
  --expect-violations framework-name > /dev/null
echo "audit fixture: framework namespace refused"
