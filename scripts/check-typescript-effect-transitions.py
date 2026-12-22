"""Explain exact -> host effect changes from two complete checked census captures.

The markers in JsCensus.dispatchReport are positive, structural evidence.
A request in an allocated closure need never run. A conditional handler can
dispatch entirely internally. Absence of either says nothing about a dynamic
target. A newly host-typed method sharing a name is a witness for the
program-wide JsHost.Reach.props approximation, not a resolved call edge.

Inputs are matched exactly, including compiler exports. This script neither
runs target code nor modifies the store. Use --changes to cross-check a
previously recorded dispatch ledger.
"""

import argparse
from collections import Counter, defaultdict, deque
import csv
import hashlib
import json
from pathlib import Path
import runpy

ledger = runpy.run_path(str(Path(__file__).with_name("check-typescript-dispatch-ledger.py")))
check = ledger["check"]
HOST = "HOST-RELATIVE"
EXACT = "TRANSLATED"
COLUMNS = ("program construct node path source_hash declaration before after barrier witness "
           "direct reachable request handler possible_propagation new_property_names "
           "property_candidates host_dependencies traversal_truncated").split()


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def decode(raw):
    return bytes.fromhex(raw.decode()).decode("utf-16-be", errors="surrogatepass")


def property_evidence(path, source, nodes, cohort, before):
    """Reconstruct the member-name arm of Reach.of and direct dotted calls.

    Read checked nodes in source-tree order. Track the nearest definition,
    excluding calls in separately emitted closures. Keep dynamic and private
    keys unclassified. Match the original TS symbol name, with checked UTF-16
    source for symbol-less identifiers as in JsTree.Tree.nameOf.
    """
    files, names, stack, positions, declarations = {}, {}, [], {}, {}
    methods, calls = defaultdict(list), defaultdict(list)
    content = {}

    def name():
        if symbol != b"0":
            return names[symbol]
        filename, sha = files[fi]
        if fi not in content:
            file = (source / filename).resolve()
            check(file.is_relative_to(source), f"file outside checked project: {filename}")
            raw = file.read_bytes()
            check(hashlib.sha256(raw).hexdigest() == sha, f"changed input: {filename}")
            content[fi] = raw.decode("utf-8").encode("utf-16-be")
        return content[fi][2 * int(start):2 * int(end)].decode("utf-16-be", errors="surrogatepass")

    with path.open("rb") as export:
        for line in export:
            if line.startswith(b"FILE "):
                _, idx, filename, sha, size = line.split()
                files[idx] = (decode(filename), sha.decode())
            elif line.startswith(b"SYM "):
                _, idx, spelling, _, declaration_file, offset = line.split()
                names[idx] = decode(spelling)
                declarations[idx] = declaration_file, offset
            elif line.startswith(b"NODE "):
                _, fi, raw_id, parent, kind, start, end, ln, col, _, symbol, _ = line.split()
                n = raw_id.decode()
                while stack and stack[-1][0] != parent:
                    stack.pop()
                check(stack or parent == b"0", f"non-preorder checked tree {path}/{n}")
                owner = stack[-1][2] if stack else None
                if n in nodes:
                    owner = n
                    positions[n] = (*files[fi], kind.decode(), int(start), int(end), int(ln), int(col))
                if stack:
                    parent_kind = stack[-1][1]
                    if stack[-1][3] is None:
                        stack[-1][3] = raw_id
                        if parent_kind in {b"MethodDeclaration", b"GetAccessor", b"SetAccessor"}:
                            if parent.decode() in nodes:
                                methods[name()].append((parent.decode(), symbol))
                        elif parent_kind == b"PropertyAssignment":
                            stack[-1][4] = (name(), symbol)
                    if (kind in {b"ArrowFunction", b"FunctionExpression"} and n in nodes
                            and parent_kind == b"PropertyAssignment" and stack[-1][4] is not None):
                        attr, sym = stack[-1][4]
                        methods[attr].append((n, sym))
                    if (owner in cohort and kind == b"Identifier" and parent_kind == b"PropertyAccessExpression"
                            and len(stack) > 1 and stack[-2][1] == b"CallExpression"
                            and stack[-2][3] == parent and stack[-1][3] != raw_id):
                        calls[owner].append((name(), n, symbol))
                stack.append([raw_id, kind, owner, None, None])
    check(positions.keys() == nodes.keys(), f"unlocated checked definitions {path}")
    def binding(sym):
        if sym == b"0":
            return None
        file, offset = declarations[sym]
        return dict(symbol=sym.decode(), path=files[file][0] if file in files else None,
                    start=int(offset))

    evidence = defaultdict(list)
    for caller, sites in calls.items():
        for key, site, call_sym in sites:
            members = dict(methods[key])
            prior = [m for m in members if before[nodes[m].key].status == HOST]
            current = [m for m in members if nodes[m].status == HOST]
            if current:
                evidence[caller].append(dict(key=key, site=site, call_binding=binding(call_sym),
                                             prior=prior, current=current,
                                             origins=[dict(node=m, key=nodes[m].key,
                                                           member_binding=binding(members[m]),
                                                           before=ledger["outcome"](before[nodes[m].key]),
                                                           site=ledger["location"](positions[m]))
                                                      for m in current if m not in prior]))
    return positions, evidence


def paths(start, nodes, edges):
    """Shortest path to each marker, deterministic even in dependency cycles."""
    todo = deque([(start, [start])])
    seen, result = {start}, {}
    while todo:
        n, path = todo.popleft()
        for kind in nodes[n].dispatch:
            result.setdefault(kind, path)
        for child in sorted(edges.get(n, ()), key=int):
            if child not in seen:
                seen.add(child)
                todo.append((child, path + [child]))
    return result


def evidence_rows(old_dir, new_dir, source):
    programs = ledger["program_ids"](old_dir)
    check(programs and programs == ledger["program_ids"](new_dir), "different checked programs")
    for name in ("plan.json", "units.tsv", "toolchain.json", "files.txt"):
        check(digest(old_dir / name) == digest(new_dir / name), f"changed inputs: {name}")
    for u in sorted(programs, key=int):
        file = f"export-{u}.tsx1"
        check(digest(old_dir / file) == digest(new_dir / file), f"changed checker input: {file}")
        before = ledger["read_report"](old_dir, u)[0]
        current, nodes, barriers, _, edges = ledger["read_report"](new_dir, u)
        check(before.keys() == current.keys(), f"construct set changed for program {u}")
        changed = [r for r in current.values() if r.status == HOST and before[r.key].status == EXACT]
        if not changed:
            continue
        check(all(r.node for r in current.values()), f"missing definition identities for program {u}")
        cohort = {row.node for row in changed}
        sites, evidence = property_evidence(new_dir / file, source, nodes, cohort, before)
        roles = defaultdict(list)
        with (new_dir / f"05-jscensus-{u}.out").open(encoding="utf8") as report:
            for line in report:
                if line.startswith("DEF-EDGE "):
                    _, left, right, role = line.split()
                    roles[left, right].append(role)

        def route(path):
            return [dict(node=m, key=nodes[m].key, via=roles[path[i - 1], m] if i else [],
                         before=ledger["outcome"](before[nodes[m].key]), after=nodes[m].status)
                    for i, m in enumerate(path)]

        for row in sorted(changed, key=lambda r: int(r.node)):
            n, key = row.node, row.key
            check(before[key].node in ("", n), f"changed node identity: {u}/{key}")
            found = paths(n, nodes, edges)
            hosts = sorted((m for m in edges.get(n, ()) if nodes[m].status == HOST), key=int)
            props = evidence[n]
            new_names = sorted({p["key"] for p in props if not p["prior"]})
            witness = ("request-reference" if "external" in found else
                       "conditional-handler-only" if "external-maybe" in found else "unknown")
            mechanism = ("new-property-name" if new_names else "preexisting-property-name" if props else "")
            if hosts:
                mechanism = (mechanism + "+" if mechanism else "") + "host-typed-dependency"
            file, sha = sites[n][:2]
            yield dict(program=u, construct=key, node=n, path=file, source_hash=sha,
                       declaration=ledger["location"](sites[n]), before=EXACT, after=HOST,
                       barrier=barriers.get(file, ("",))[0], witness=witness,
                       direct=",".join(sorted(row.dispatch)), reachable=",".join(sorted(found)),
                       request=route(found.get("external", [])), handler=route(found.get("external-maybe", [])),
                       possible_propagation=mechanism or "unresolved",
                       new_property_names=new_names, property_candidates=props,
                       host_dependencies=[route([n, m])[-1] for m in hosts],
                       traversal_truncated="incomplete" in found)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", type=Path, required=True)
    parser.add_argument("--candidate", type=Path, required=True)
    parser.add_argument("--source", type=Path, required=True, help="project root for checked UTF-16 spans")
    parser.add_argument("--changes", type=Path, help="changes.tsv from check-typescript-dispatch-ledger.py")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    rows = list(evidence_rows(args.baseline, args.candidate, args.source.resolve()))
    if args.changes:
        with args.changes.open(encoding="utf8", newline="") as archive:
            expected = Counter((r["program"], r["construct"]) for r in csv.DictReader(archive, delimiter="\t")
                               if r["before"] == EXACT and r["after"] == HOST)
        check(expected == Counter((r["program"], r["construct"]) for r in rows), "transition ledger differs")
    with args.out.open("x", encoding="utf8", newline="") as out:
        writer = csv.DictWriter(out, COLUMNS, delimiter="\t", lineterminator="\n")
        writer.writeheader()
        for r in rows:
            writer.writerow({k: json.dumps(v, sort_keys=True) if isinstance(v, list) else v for k, v in r.items()})
    print(json.dumps(dict(widened=len(rows), witnesses=Counter(r["witness"] for r in rows),
                          propagation=Counter(r["possible_propagation"] for r in rows),
                          truncated=sum(r["traversal_truncated"] for r in rows)), sort_keys=True))


if __name__ == "__main__":
    main()
