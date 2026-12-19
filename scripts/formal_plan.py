"""Plan the proof obligations of an independently pinned formal inventory.

This is a structural diagnostic, never a certificate importer. The immutable
V2 rows remain authoritative. A reader projection requires a separate proof
that the recorded trace suffices. A joint group requires a theorem for every
member under its external premises. Neither is inferred from reachability.
"""
import argparse
import re
from collections import Counter, defaultdict
from hashlib import sha256
from pathlib import Path

from formal_scoring import _grounded
from inventory_audit import REGULAR_MODES, check_read, parse
from inventory_compare import _pinned
from inventory_evidence import key_of, reader_sources, root_key
from inventory_native import _Inventory
from inventory_store import digest, encode, require


SCOPE = dict(diagnosticOnly=True, allLocalProofsAssumed=True, edges="explicit V2 inventory only",
             requires="Reopen the pinned rows and verify all subject and live object roles independently.")


def object_inputs(build, owner, deps, sources, roles):
    """Request a proof of the compile action independently of downstream linking.

    V2 records the object producer against the entire build owner. The recipe
    proof must cover the actual rule, tool, flags and transitive inputs.
    This projection does not infer them from the object digest. The build
    owner's full link, effects and runtime obligations remain on its root.
    """
    recipe = key_of(build, "buildDependency", "build and script inputs")
    if owner == build or deps != [root_key(build)] or roles.get(recipe) != "buildDependency":
        return None
    return sorted([sources[owner], sources[build], recipe])


def reader_inputs(reads, regular, walks, sources, owner, deps):
    """Validate every receipt in order. Only the dependency index deduplicates."""
    for r in reads:
        if r["kind"] == "blob":
            raw = 0, (r["path"], r["mode"], r["gitBlob"])
        else:
            raw = 1, (r["prefix"], r["filter"], r["digest"])
        require(check_read(("ingest.Read", *raw), regular, walks) == r, "invalid read")
    paths = reader_sources(reads)
    require(deps == sorted(root_key(p) for p in paths if p != owner), "different reader edges")
    # Also bind reads of the subject itself, which V2 omits as root edges.
    return sorted(sources[p] for p in paths)


def cycles(edges):
    """Iterative Kosaraju traversal. Include singleton self references."""
    reverse = defaultdict(list)
    for k, deps in edges.items():
        for d in deps:
            require(d in edges, "missing dependency " + d)
            reverse[d].append(k)
    seen, order = set(), []
    for k in edges:
        if k in seen:
            continue
        stack = [(k, iter(edges[k]))]
        seen.add(k)
        while stack:
            node, children = stack[-1]
            child = next(children, None)
            if child is None:
                order.append(node)
                stack.pop()
            elif child not in seen:
                seen.add(child)
                stack.append((child, iter(edges[child])))
    while order:
        k = order.pop()
        if k not in seen:
            continue
        seen.remove(k)
        group = [k]
        for node in group:
            for parent in reverse.get(node, ()):
                if parent in seen:
                    group.append(parent)
                    seen.remove(parent)
        if len(group) > 1 or k in edges[k]:
            yield sorted(group)


def joint_requests(edges, roles):
    """Only propose like-role declaration or behavior groups.

    Other cycles stay blocked. Keep exact internal edge ownership and all
    external premises. The verifier still has to check the joint theorem.
    """
    for members in cycles(edges):
        role = roles[members[0]]
        if role not in ("declaration", "executable") or any(roles[k] != role for k in members):
            continue
        boundary = sorted({d for k in members for d in edges[k]} - set(members))
        yield dict(role=role, members=members, external=boundary)


def reach(edges, roots):
    closed = _grounded({k: {"deps": ds} for k, ds in edges.items()}, edges)
    paths = sorted(path for k, path in roots.items() if k in closed)
    return dict(rows=len(closed), files=len(paths), leanFiles=sum(p.endswith(".lean") for p in paths),
                blockedPaths=sorted(set(roots.values()) - set(paths)))


def plan(summary, inventory, table, emit):
    paths = inventory["paths"]
    roots = {root_key(p): p for p in paths}
    regular = {p: (r["mode"], r["blob"]) for p, r in paths.items() if r["mode"] in REGULAR_MODES}
    require(summary["version"] == 2 and summary["files"] == len(paths) == len(roots) and
            summary["snapshot"] == inventory["snapshot"] and summary["root"] == inventory["root"] and
            summary["commit"] == inventory["policy"]["commit"], "different inventory")
    edges, roles, sources, readers, objects = {}, {}, {}, {}, {}
    unbound, unsupported = Counter(), 0
    owned = defaultdict(set)
    h = sha256()
    for line in table:
        h.update(line)
        r = parse(line)
        k, owner, role, deps = r["key"], r["owner"], r["role"], r["deps"]
        require(r["version"] == 2 and r["snapshot"] == summary["snapshot"] and
                k == key_of(owner, r["kind"], r["statement"]) and k not in edges and
                owner in paths and deps == sorted(set(deps)), "invalid obligation " + k)
        edges[k], roles[k] = deps, role
        if r["objectId"] is None:
            unbound[role] += 1
        unsupported += r["kind"] == "unsupported"
        if (role == r["kind"] == "buildDependency" and re.fullmatch(
                r"object .+ sha256 [a-f0-9]{64} symbols [0-9]+ sha256 [a-f0-9]{64}", r["statement"])):
            objects[k] = owner
        if role == "file":
            require(roots.get(k) == owner, "unexpected root")
        else:
            owned[owner].add(k)
        # Other source obligations include unresolved command origins.
        if role == "source" and r["statement"].startswith("Git source [0,"):
            p = paths[owner]
            expected = f'source:{inventory["policy"]["repo"]}:{p["mode"]}:{p["blob"]}:{owner}'
            require(owner not in sources and r["kind"] == "source" and r["objectId"] == expected,
                    "ambiguous source " + owner)
            sources[owner] = k
        if role == "reader":
            require(r["kind"] == "buildDependency" and r["objectId"], "unbound reader")
            readers[k] = owner, r["details"]["reads"]
    require(h.hexdigest() == summary["graphSha256"] and len(edges) == summary["obligations"] and
            paths.keys() == sources.keys() and all(roles.get(k) == "file" and
            set(edges[k]) == owned[p] for k, p in roots.items()), "graph or root mismatch")
    require(all(d in edges for ds in edges.values() for d in ds), "dangling edge")
    original = reach(edges, roots)
    walks = {}
    for k, (owner, reads) in readers.items():
        direct = reader_inputs(reads, regular, walks, sources, owner, edges[k])
        emit(dict(reader=k, original=edges[k], sources=direct, traceSha256=digest(encode(reads)),
                  occurrences=len(reads)))
        edges[k] = direct
    observed = reach(edges, roots)
    build = _Inventory(paths).build
    projected = 0
    for k, owner in objects.items():
        inputs = object_inputs(build, owner, edges[k], sources, roles)
        if inputs is not None:
            emit(dict(compileAction=k, original=edges[k], inputs=inputs))
            projected += 1
            edges[k] = inputs
    compiled = reach(edges, roots)
    counts = Counter()
    largest = 0
    # Enumerate against the unmodified projected graph before scheduling any group.
    groups = list(joint_requests(edges, roles))
    for g in groups:
        emit(dict(g, original={k: edges[k] for k in g["members"]}))
        counts[g["role"]] += 1
        largest = max(largest, len(g["members"]))
        for k in g["members"]:
            edges[k] = g["external"]
    return dict(**SCOPE, graphSha256=h.hexdigest(), recordedClosed=summary["formallyClosed"],
                unboundByRole=dict(unbound), unsupportedRows=unsupported,
                readers=len(readers), compileActions=projected, jointRequests=dict(counts), largestGroup=largest,
                hypothetical=dict(local=original, withReaderProofs=observed,
                                  withCompileProofs=compiled, withJointProofs=reach(edges, roots)))


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--formal", type=Path, required=True, help="directory with formal.json and formal.jsonl")
    cli.add_argument("--pin", required=True, help="independent SHA-256 of formal.json")
    cli.add_argument("--inventory", type=Path, required=True, help="retained report.json")
    cli.add_argument("--requests", type=Path, help="new file for reader and group requests")
    args = cli.parse_args()
    raw = (args.formal / "formal.json").read_bytes()
    require(digest(raw) == args.pin, "different formal pin")
    summary = parse(raw)
    inventory = _pinned(args.inventory, summary["inventorySha256"])
    requests = []
    with (args.formal / "formal.jsonl").open("rb") as table:
        result = plan(summary, inventory, table, requests.append)
    bundle = encode(dict(**SCOPE, formalSha256=args.pin, requests=requests))
    result["requestsSha256"] = digest(bundle)
    if args.requests:
        with args.requests.open("xb") as stream:
            stream.write(bundle)
    print(encode(result).decode())


if __name__ == "__main__":
    try:
        main()
    except (ValueError, TypeError, KeyError, OSError) as exc:
        raise SystemExit("proof plan refused: " + str(exc)[:500])
