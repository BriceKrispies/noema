"""Explain dependencies reported by noema-rust-translate account (WG-7275).

This read-only query follows only recorded edges. An empty answer cannot
establish that a program links, typechecks, runs, or is equivalent.
"""
import argparse
from collections import deque
import hashlib
import json
from pathlib import Path
import sys


def require(ok, message):
    if not ok:
        raise ValueError(message)


def unique_object(pairs):
    obj = dict(pairs)
    require(len(obj) == len(pairs), "duplicate JSON key")
    return obj


def name(value):
    require(isinstance(value, str) and value.strip(), "missing identity")
    return value


def inventory(data):
    """Reconcile the local decisions and index the unique producer of every definition."""
    raw = json.loads(data, object_pairs_hook=unique_object)
    require(raw["schema"] == "noema.rust.account.v1" and raw["scope"] == "local-translation",
            "unsupported accounting scope")
    rows, owners = {}, {}
    refused = unselected = 0
    require(isinstance(raw["rows"], list), "expected rows")
    for row in raw["rows"]:
        path = name(row["path"])
        require(path not in rows, f"duplicate body {path}")
        name(row["crate"])
        require(row["kind"] in ("body", "instance", "promoted"), f"invalid kind at {path}")
        for key in ("dependencies", "items", "traits", "definitions", "references"):
            values = row[key]
            require(isinstance(values, list) and len({name(x) for x in values}) == len(values),
                    f"invalid {key} at {path}")
        reasons = row["refusals"]
        require(isinstance(reasons, list), f"invalid refusals at {path}")
        require(row["status"] == ("refused" if reasons else "translated")
                and bool(row["definitions"]) != bool(reasons), f"inconsistent status at {path}")
        refused += bool(reasons)
        for reason in reasons:
            name(reason["name"])
            require(isinstance(reason["detail"], str), f"invalid refusal at {path}")
        if any(r["name"] == "account:instance-not-selected" for r in reasons):
            require(row["kind"] == "instance", f"non-instance at {path}")
            unselected += 1
        rows[path] = row
        for definition in row["definitions"]:
            require(definition not in owners, f"duplicate definition {definition}")
            owners[definition] = path
    for key, expected in (("bodies", len(rows)), ("refused", refused),
                          ("translated", len(rows) - refused), ("unselected_instances", unselected)):
        n = raw["totals"][key]
        require(type(n) is int and n == expected, f"incorrect {key} total")
    return rows, owners


def explain(data, root):
    """One shortest witness per distinct blocker, with deterministic tie breaking."""
    rows, owners = inventory(data)
    require(root in rows, f"unknown root {root}")
    parent = {root: None}
    todo = deque([root])
    blockers = {}

    def record(path, kind, target, detail=""):
        key = kind, target, detail
        if key in blockers:
            return
        chain = []
        while path is not None:
            chain.append(path)
            path = parent[path]
        blockers[key] = dict(kind=kind, target=target, detail=detail, via=chain[::-1])

    while todo:
        path = todo.popleft()
        row = rows[path]
        for reason in row["refusals"]:
            record(path, "refused", path, reason["name"] + ": " + reason["detail"])
        next_paths = set(row["dependencies"])
        for definition in row["references"]:
            if definition in owners:
                next_paths.add(owners[definition])
            else:
                record(path, "unresolved-definition", definition)
        # A possible dispatch or foreign item is an obligation, even if a
        # similarly named body exists. Never guess how a trait was resolved.
        for key, kind in (("items", "unresolved-item"), ("traits", "unresolved-trait")):
            for symbol in row[key]:
                record(path, kind, symbol)
        for dep in sorted(next_paths):
            if dep not in rows:
                record(path, "missing-body", dep)
            elif dep not in parent:
                parent[dep] = path
                todo.append(dep)
    return dict(scope="reported-dependencies", root=root, inventory_sha256=hashlib.sha256(data).hexdigest(),
                reached=sorted(parent), blockers=[blockers[k] for k in sorted(blockers)])


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("report", type=Path, help="JSON from noema-rust-translate account")
    cli.add_argument("root", help="exact Rust body path")
    args = cli.parse_args()
    try:
        result = explain(args.report.read_bytes(), args.root)
    except (KeyError, TypeError, ValueError, OSError) as exc:
        sys.exit(f"invalid translation query: {exc}")
    print(json.dumps(result, sort_keys=True, indent=2))
