#!/usr/bin/env bash
# Negative test of noema-audit: the fixture library must trip every violation class.
set -euo pipefail
cd "$(dirname "$0")/.."
lake build NoemaAuditFixture noemaaudit
lake exe noemaaudit --root NoemaAuditFixture.Bad --manifest-dir /nonexistent \
  --expect-violations sorry,axiom,unsafe,partial,io,panic,concurrency > /dev/null
echo "audit fixture: all expected violation classes detected"
