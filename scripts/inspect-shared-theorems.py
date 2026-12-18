"""Check a shared theorem observation against a retained formal inventory.

Supply a trusted report pin from check-formal-inventory.py and a separate
observation pin from the compiler's v3 --shared-theorems export. --diagnostic
is the original JSON-RPC reply (id 1) to lean.inspectDependencies for the
given module and name. The reply is untrusted. Reconstruct its full indexed
closure from authenticated objects before attaching any compiler selections.
The observation supplies the external import graph, private project order,
and compiler owners of references outside the project. Even a unique
external owner remains a compiler observation without a local proof receipt.
The indexed diagnostic remains unchanged. privateImpact also follows project
callers across observed external imports. It lists the consumer scopes without
direct compiler observations and any missing headers. External declaration
bodies remain outside both traversals. The private projection lists callers
with a visible project path under possibleDeclarations. unresolvedEdges and
unresolvedCallers track additional possibilities across missing headers.

Reads the Git blobs and captured database directly. Does not run the subject
or import its modules. Checks consistency with those inputs only. No proof,
history beyond the named capture, ownership or edit claim follows.
"""
import argparse
from pathlib import Path
import sys

from inventory_audit import parse, verified_result
from inventory_compare import _pinned, authenticated_inventory
from inventory_store import capture_history, encode, require
from shared_theorem_join import join_shared_theorems


def inspect(args):
    report = args.report.resolve(strict=True)
    require(report.name == "report.json", "expected a retained inventory report")
    doc = _pinned(report, args.report_pin)
    history = capture_history(doc)
    require(history is not None, "a history-bound inventory is required")
    diagnostic = verified_result(parse(args.diagnostic.read_bytes()))
    with authenticated_inventory(report.parent, doc, args.role_pin) as (rpc, sources, ids, get):
        joined = join_shared_theorems(
            observation=args.observation.read_bytes(), observation_sha256=args.observation_pin,
            catalog=args.catalog.read_bytes(), catalog_sha256=doc["policy"]["tools"]["catalog"],
            diagnostic=diagnostic, root=doc["root"], target=(args.module, args.name),
            consumers=args.consumer, inventory=rpc, sources=sources, ids=ids, get=get)
    return dict(joined, reportSha256=args.report_pin, captureHistorySha256=history,
                commit=doc["policy"]["commit"], tree=doc["policy"]["tree"])


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("report", type=Path)
    for name in ("catalog", "observation", "diagnostic"):
        p.add_argument("--" + name, type=Path, required=True)
    for name in ("module", "name", "report-pin", "observation-pin"):
        p.add_argument("--" + name, required=True)
    p.add_argument("--consumer", required=True, action="append")
    p.add_argument("--role-pin")
    args = p.parse_args()
    try:
        result = inspect(args)
    except (ValueError, OSError, KeyError, TypeError) as exc:
        p.error(str(exc))
    sys.stdout.buffer.write(encode(result) + b"\n")


if __name__ == "__main__":
    main()
