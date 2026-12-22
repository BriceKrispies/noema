#!/usr/bin/env bash
# WG-7326. Compare fresh TypeScript execution and native evaluation against
# the same pinned result AND ordered host requests for each module entry.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?pass a new output directory}"
export PROJECT=plugins/typescript/adversarial/optional-host
export CASES="$PROJECT/cases.tsv"
export NODEREC="$PROJECT/node.tsv"
bash scripts/ts-coverage.sh "$out"

dir=$(cygpath -m "$(realpath "$out")")
src=$(cygpath -m "$(realpath "$PROJECT")")
bash plugins/syntax/scripts/sandboxed.sh noema-ts --ro "$out" --rw "$out" --ro "$PROJECT" -- \
  js-census "$dir/web.tsx1" "$src" "$dir/validated.tsv" --validate-reuse > "$out/validated.log"
cmp "$out/up.tsv" "$out/validated.tsv"
bash plugins/syntax/scripts/sandboxed.sh noema-ts --ro "$out" --ro "$PROJECT" -- \
  js-observe "$dir/web.tsx1" "$src" "$src/refusals.tsv" > "$out/negative.jsonl"
python - "$out" "$PROJECT" <<'PY'
import json
from pathlib import Path
import sys

out, project = map(Path, sys.argv[1:])

def lines(p):
    return p.read_text(encoding="utf8").splitlines()

cases = [line.split("\t") for line in lines(project / "cases.tsv")]
fresh = lines(out / "web.node.fresh.tsv")
if not cases or len(cases) != len(fresh) or len({r[0] for r in cases}) != len(cases):
    raise SystemExit("Missing or duplicate host cases")
if fresh != lines(project / "node.tsv"):
    raise SystemExit("Fresh TypeScript results or host requests differ from the pinned observations")
for case, line in zip(cases, fresh):
    result = line.split("\t")
    if case[0] != result[0] or not result[1].startswith("num:"):
        raise SystemExit(f"Invalid completion for {case[0]}")
    tape = case[2].removeprefix("host:").split("|") if len(case) == 3 else []
    requests = result[2].split(";") if len(result) == 3 else []
    if len(tape) != len(requests):
        raise SystemExit(f"Missing host requests or unused replies for {case[0]}")
report = lines(out / "js-census.txt")
if lines(out / "tsc.txt") or any(s.startswith(("UNTYPED ", "ENTRY-BLOCKED ")) for s in report):
    raise SystemExit("Invalid compiler output, native type failure or blocked entry")
if not any(s.startswith("HOST-RELATIVE src/module.ts:#stmt") for s in report):
    raise SystemExit("The module registration must retain its host dependency")
if "TRANSLATED src/shadow.ts:local" not in report:
    raise SystemExit("A local globalThis binding must not require a provider")
validated = lines(out / "validated.log")
if not any(s.startswith("JS-CENSUS-OK ") for s in validated) or not any(
        s.startswith("EXIT 0 timedOut=false mem=false cpu=false ") for s in validated):
    raise SystemExit("Native replay failed")
negative = lines(out / "negative.jsonl")
if not any(s.startswith("EXIT 0 timedOut=false mem=false cpu=false ") for s in negative):
    raise SystemExit("Custom iterator control failed to execute")
[custom] = [json.loads(s) for s in negative if s.startswith("{")]
[skipped] = [s.split("\t")[2] for s in fresh if s.startswith("skipCustom\t")]
if (custom["id"] != "custom" or custom["key"] != "src/spread.ts:customIterator"
        or custom["outcome"] != "fail:js.refused.pattern-iterator\t" + skipped):
    raise SystemExit(f"Custom iterator was not refused before application: {custom}")
print(f"Verified {len(cases)} optional host outcomes, complete request sequences and a custom iterator refusal")
PY
