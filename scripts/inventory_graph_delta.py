"""Occurrence deltas for two authenticated schema-1 ownership graphs.

The original coordinates are (graph pin, origin pin, zero-based ordinal).
Logical names only align the two sides. Match equal edges in occurrence
order, then compare replacements at still-unmatched ordinals. A move and
a changed endpoint are independent facts. A Git edit is reported only for
an observed source whose blob, mode or bytes changed, never inferred from
an origin pin, changed role, matching digest or build dependency.

Added and removed rows are [ordinal, edge]. Moves are [old, new] ordinals.
Changed rows name the previous edge, its replacement if different, and any
changed node bindings. Crossing changes carry both ordinals and both rule
lists, with a null ordinal for a missing side.
"""
from collections import defaultdict, deque
from dataclasses import dataclass

from inventory_audit import encode
from inventory_store import digest, require


@dataclass
class Index:
    capture: dict
    nodes: dict
    sources: dict
    origins: dict
    crossings: dict


def index(graph, doc, rpc, report_pin):
    """Keep the checked projection, without reopening files after verification."""
    summary = doc["ownership"]
    capture = dict(reportPin=report_pin, graphSha256=summary["sha256"], generation=summary["generation"],
                   subject=graph["subject"])
    readers = {"reader:" + step["id"]: ("reader", row["path"], step["plugin"])
               for row in rpc["entries"] for step in row["steps"]}
    trace = (doc["policy"]["runtimeTrace"] or {}).get("sha256")
    names, nodes, sources = {}, {}, {}
    for key, node in graph["nodes"].items():
        kind, _, name = key.partition(":")
        if kind == "reader":
            stable = readers[key]
        elif kind == "generation":
            stable = ("generation",)
        elif key == "tool:" + rpc["tool"]:
            stable = ("toolchain",)
        elif trace and kind in ("process", "staged", "exit") and name.startswith(trace + "/"):
            stable = (kind, name[len(trace) + 1:])
        elif trace and kind == "artifact" and name.startswith("runtime/" + trace + "/"):
            stable = ("runtime-image", name.removeprefix("runtime/" + trace + "/"))
        else:
            stable = (kind, name)
        require(stable not in nodes, "ambiguous ownership node alignment")
        names[key] = stable
        nodes[stable] = digest(encode(node))
        if kind == "source":
            sources[name] = (node["mode"], node["gitBlob"], node["sha256"])

    origins = {}
    for pin, rows in graph["observations"].items():
        relation, parent, child = rows[0]
        if pin == summary["generation"]:
            key = ("registration",)
        elif pin == summary["roleAuthoritySha256"]:
            key = ("declarations",)
        elif pin == trace:
            key = ("runtime",)
        elif relation == "uses" and parent in readers:
            key = readers[parent]
        else:
            require(relation == "image" and names[child][0] == "artifact", "unknown ownership origin")
            key = ("image", names[child][1])
        require(key not in origins, "ambiguous ownership origin alignment")
        origins[key] = pin, [(rel, names[a], names[b]) for rel, a, b in rows]
    crossings = defaultdict(list)
    for pin, ordinal, rule in graph["crossings"]:
        crossings[pin, ordinal].append(rule)
    return Index(capture, nodes, sources, origins, crossings)


def _occurrences(left, right, key, bindings, edits):
    old, before = left.origins.get(key, (None, []))
    new, after = right.origins.get(key, (None, []))
    available = defaultdict(deque)
    for j, edge in enumerate(after):
        available[edge].append(j)
    paired, missing = {}, set()
    for i, edge in enumerate(before):
        if available[edge]:
            paired[i] = available[edge].popleft()
        else:
            missing.add(i)
    extra = set(range(len(after))) - set(paired.values())
    for i in missing & extra:
        paired[i] = i
    removed = [[i, before[i]] for i in sorted(missing - extra)]
    added = [[j, after[j]] for j in sorted(extra - missing)]
    moved, changed, crossings = [], [], []
    for i, j in sorted(paired.items()):
        if i != j:
            moved.append([i, j])
        a, b = before[i], after[j]
        if a != b or a[1] in bindings or a[2] in bindings:
            changed.append(dict(before=i, after=j, edge=a, replacement=b if a != b else None,
                                bindings=sorted((set(a[1:]) | set(b[1:])) & bindings)))
        previous, current = left.crossings.get((old, i), []), right.crossings.get((new, j), [])
        if previous != current:
            crossings.append([i, j, previous, current])
    for i, _ in removed:
        if previous := left.crossings.get((old, i)):
            crossings.append([i, None, previous, []])
    for j, _ in added:
        if current := right.crossings.get((new, j)):
            crossings.append([None, j, [], current])
    if not (added or removed or moved or changed or crossings):
        return None
    direct = {node[1] for rows in (before, after) for edge in rows for node in edge[1:] if node[0] == "source"}
    return dict(key=key, before=old, after=new, added=added, removed=removed, moved=moved, changed=changed,
                crossingChanges=crossings, sourceEdits=sorted(direct & edits))


def delta(left, right):
    """Compare only checked indices. Observed changes confer no release authority."""
    a, b = left.nodes, right.nodes
    # These names route to their origin or generation. A fresh revision,
    # reader receipt or toolchain changes its pin once, not every incident edge.
    changed = {k for k in a.keys() & b.keys() if a[k] != b[k]}
    bindings = {k for k in changed if k[0] not in ("generation", "reader", "toolchain")}
    edits = {p for p in left.sources.keys() & right.sources.keys() if left.sources[p] != right.sources[p]}
    origins, occurrences = [], []
    for key in sorted(left.origins.keys() | right.origins.keys()):
        old = left.origins.get(key, (None,))[0]
        new = right.origins.get(key, (None,))[0]
        if old != new:
            origins.append(dict(key=key, before=old, after=new))
        change = _occurrences(left, right, key, bindings, edits)
        if change is not None:
            occurrences.append(change)
    return dict(schema=1, before=left.capture, after=right.capture, sourceEdits=sorted(edits),
                nodes=dict(added=sorted(b.keys() - a.keys()), removed=sorted(a.keys() - b.keys()),
                           changed=sorted(changed)),
                origins=origins, occurrences=occurrences)
