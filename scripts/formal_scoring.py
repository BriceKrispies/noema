"""Replay the version 2 role table over one authenticated inventory (WG-7170).

The caller has reopened Git, the store and compiler inputs and regenerated
inventory_evidence.inventory. Only the table on disk is a submission. It has
no influence on enumeration, proof selection, dependency edges or verdicts.
"""
from collections import Counter, defaultdict, deque
from hashlib import sha256

from inventory_audit import active_writer, encode
from inventory_evidence import key_of, rank_blockers, root_key
from inventory_receipts import CALL, GRAPH, _hashed
from inventory_regions import LAYOUT
from inventory_store import digest, require


def _unique(keys):
    choices = set(keys)
    return next(iter(choices)) if len(choices) == 1 else None


def _writer(step, sha, version, path, sources):
    """Identify the actual writer input. Never fall back to a stored SourceDecl."""
    if not step:
        return None
    plugin = step["plugin"]
    outputs = {o["id"] for o in step["outputs"]}
    if plugin == "elaborator:datalog-fixture":
        key = "datalog.fixture:" + sha + ":" + path
        sibling = path[:-len(".expected")] + ".dl"
        if not path.lower().endswith(".expected") or sibling not in sources:
            return None
        # check_steps already matched each read against Git. Bind this writer
        # to the sibling's exact program even when multiple fixtures are empty.
        reads = step["reads"]
        if (len(reads) != 1 or reads[0]["kind"] != "blob" or
                reads[0]["path"] != sibling or not reads[0]["gitBlob"]):
            return None
        program = "datalog.program:" + digest(sources[sibling])
        return key if {key, "datalog.fixture.companion:" + sibling, program} <= outputs else None
    if plugin == "elaborator:data":
        return _unique(layout + ":" + sha for fmt, layout in LAYOUT.items()
                       if layout + ":" + sha in outputs and "data.value:" + fmt + ":" + sha in outputs)
    if plugin == "elaborator:syntax":
        trees = [k for k in outputs if k.startswith("syn.tree:") and k.endswith(":" + sha)]
        if not trees and "c.source.raw-tokens:" + sha in outputs:
            return "c.source.raw-tokens:" + sha
        return _unique(trees)
    prefixes = {
        "elaborator:repository-ignore": "ingest.ignore",
        "elaborator:lean-toolchain": "lean.toolchain.selection:" + version,
        "elaborator:lean-compiler-syntax": "lean.grammar.source",
        "elaborator:lean-expected-audit": "lean.source.syntax",
        "elaborator:noema-program": "nl.source.file",
        "elaborator:nl-negative-fixture": "nl.source.file",
        "elaborator:syntax-archive": "syn.archive",
        "elaborator:datalog": "datalog.program",
        "elaborator:rust-model": "model.sx",
    }
    prefix = "lean.source.syntax" if plugin.startswith("elaborator:lean-checked:") else prefixes.get(plugin)
    if prefix and prefix + ":" + sha in outputs:
        return prefix + ":" + sha
    return None


def _roles(report, sources, original, ids, get):
    """Keep v1 statements and edges, replacing its diagnostic object fallbacks.

    Unresolved roles have no target. Each reference to another role is via
    its key, so a blocked declaration does not poison unrelated declarations.
    """
    entries = {e["path"]: e for e in report["entries"]}
    require(len(entries) == len(report["entries"]) == report["files"] > 0 and
            entries.keys() == sources.keys(), "different scoring cohort")
    items, by_owner, bindings = dict(original), defaultdict(set), {}
    for key, row in original.items():
        owner, deps = row["owner"], row["deps"]
        require(owner in entries and key == key_of(owner, row["kind"], row["statement"]) and
                ids.get(row["objectId"]) == row["content"] and deps == sorted(set(deps)) and
                all(d in original for d in deps), "invalid regenerated obligation " + key)
        by_owner[owner].add(key)

    native_values = {k for k in ids if k.startswith(("nl.program:", "nl.analysis:"))}
    attached = set()
    for path, entry in entries.items():
        local = by_owner[path]
        root = root_key(path)
        src, sha = entry["source"], digest(sources[path])
        source = key_of(path, "source", f"Git source [0,{len(sources[path])}) {sha}")
        writer = key_of(path, "reconstruction", "exact writer")
        require({root, writer, source} <= local and set(items[root]["deps"]) == local - {root} and
                sha == entry["sha256"] and items[source]["objectId"] == src and
                ids[src] == entry["sourceContent"], "incomplete file inventory " + path)
        steps = {s["plugin"]: s for s in entry["steps"]}
        require(len(steps) == len(entry["steps"]), "duplicate reader")
        outputs, calls = set(), {}
        for plugin, step in steps.items():
            reader = key_of(path, "buildDependency", "reader " + plugin)
            require(reader in local and items[reader]["objectId"] == step["id"] and
                    ids[step["id"]] == step["content"] and
                    items[reader]["details"] == dict(reads=step["reads"], outputs=step["outputs"]),
                    "missing or stale reader " + plugin)
            bindings[reader] = ("reader", step["id"])
            native = [o["id"] for o in step["outputs"] if o["id"] in native_values]
            if plugin == "elaborator:noema-program":
                expected = native_values.intersection({"nl.program:" + sha, "nl.analysis:" + sha})
                require(set(native) == expected and len(native) == len(expected) <= 1
                        and (native or step["level"] == "bytes"), "incomplete native program projection")
                attached.update(native)
            else:
                require(not native, "native program from a different reader")
            for output in step["outputs"]:
                obj = output["id"]
                require(ids[obj] == output["content"], "stale reader output " + obj)
                outputs.add(obj)
                if obj.startswith(CALL):
                    # read_receipts already checked the catalog, full member
                    # closure and object kind. A graph is never an executable.
                    name, target, _, _ = _hashed(obj, CALL, get)[2]
                    require(name not in calls, "multiple program entries for one declaration")
                    calls[name] = target
                if obj.startswith("nl.program:"):
                    require(plugin == "elaborator:noema-program" and obj == "nl.program:" + sha,
                            "wrong checked program owner")
                    statement = "checked program " + obj
                    key = key_of(path, "allInputs", statement)
                    require(key not in items, "duplicate checked program")
                    items[key] = dict(owner=path, kind="allInputs", statement=statement,
                                      deps=sorted([source, reader]), openReason="universal execution proof")
                    bindings[key] = ("executable", obj)
                    local.add(key)

        step = steps.get(entry["writer"])
        target = _writer(step, sha, report["leanVersion"], path, sources)
        bindings[source] = ("source", src)
        bindings[writer] = ("writer", target)
        if step:
            reader = key_of(path, "buildDependency", "reader " + step["plugin"])
            items[writer] = dict(items[writer], deps=sorted(set(items[writer]["deps"]) | {source, reader}))
        items[root] = dict(items[root], deps=sorted(local - {root}))
        bindings[root] = ("file", step["id"] if step else None)
        compiler = steps.get("elaborator:lean-compiler-syntax", {})
        compiler_outputs = {o["id"] for o in compiler.get("outputs", [])}
        graph = _unique(k for k in compiler_outputs if k.startswith(GRAPH))
        # A receipt can describe a different set of declarations from the
        # pinned compiler. Its members cannot witness this source's roles.
        if any(items[k]["kind"] == "unsupported" and
               items[k]["openReason"] == "compiler inventory mismatch" for k in local):
            graph, calls = None, {}
        for key in local:
            if key in bindings:
                continue
            row = items[key]
            kind, claim, obj = row["kind"], row["statement"], row["objectId"]
            role, target = kind, None
            if kind == "source" and claim.startswith("source command "):
                role = "command"
                command = "lean.grammar.source:" + sha
                require(claim == "source command " + digest(encode(row["details"])), "wrong command")
                # The inventory attaches the tree only after checking the
                # complete sequence of parser roots and physical spans.
                if obj == command and command in compiler_outputs:
                    target = command
            elif kind == "source" and claim.startswith("declaration "):
                role = "declaration"
                if graph and graph == obj:
                    target = graph
            elif kind == "allInputs" and claim.startswith("behavior "):
                role = "executable"
                target = calls.get(claim.removeprefix("behavior "))
                require(target is None or target in compiler_outputs, "detached executable")
            elif kind == "buildDependency" and claim == "build and script inputs" and step and (
                    step["plugin"] == "elaborator:lean-toolchain"):
                role, target = "toolchain", report["tool"]
                require(ids[target] == report["toolContent"], "stale tool")
                items[key] = dict(row, deps=sorted(set(row["deps"]) | {reader}))
            elif kind in ("source", "semantics") and obj in outputs:
                if claim.startswith(("data value ", "data layout ")):
                    role = "value" if kind == "semantics" else "layout"
                    require(claim == "data " + role + " " + obj, "wrong data role")
                else:
                    role = "region"
                target = obj
            bindings[key] = (role, target)
    require(attached == native_values, "detached native program")
    return entries, items, bindings


def _grounded(items, proofs):
    """Least fixed point. A cycle of promises cannot license its own use."""
    reverse, missing, closed = defaultdict(list), {}, set()
    for key in proofs:
        deps = items[key]["deps"]
        missing[key] = len(deps)
        for dep in deps:
            reverse[dep].append(key)
    ready = deque(k for k, count in missing.items() if not count)
    while ready:
        key = ready.popleft()
        closed.add(key)
        for parent in reverse.get(key, ()):
            missing[parent] -= 1
            if not missing[parent]:
                ready.append(parent)
    return closed


def _blockers(items, entries, closed, proofs):
    # Project away closed edges before using the v1 reason propagation.
    # A replayed rule waiting for another rule is not itself a missing rule.
    waiting = "waiting for dependencies"
    remaining = {k: dict(owner=row["owner"], deps=[d for d in row["deps"] if d not in closed],
                         openReason=waiting if k in proofs else row["openReason"])
                 for k, row in items.items() if k not in closed}
    pending = proofs.keys() - closed
    # Remove every vertex reachable backwards from a genuine missing
    # premise. What remains can only depend on ungrounded cycles.
    reverse, work = defaultdict(list), deque()
    for key in pending:
        for dep in remaining[key]["deps"]:
            if dep in pending:
                reverse[dep].append(key)
            else:
                work.append(key)
    while work:
        key = work.popleft()
        if key in pending:
            pending.remove(key)
            work.extend(reverse.get(key, ()))
    for key in pending:
        remaining[key]["openReason"] = "ungrounded recursive dependencies"
    counts = Counter(row["openReason"] for row in remaining.values())
    ranked = rank_blockers(remaining, [p for p in entries if root_key(p) not in closed])
    return [dict(row, directRoles=counts[row["reason"]]) for row in ranked if row["reason"] != waiting]


def score(report, sources, items, ids, get, table, *, replay=False, claims=None):
    """Write or independently reproduce every canonical row under one store read."""
    from formal_replay import replay_files

    entries, items, bindings = _roles(report, sources, items, ids, get)
    proofs = {}
    for owner, results in replay_files(report, sources, ids, get, claims=claims).items():
        require(owner in entries, "proof for unknown file")
        for key, proof in results.items():
            require(key in items and items[key]["owner"] == owner and key != root_key(owner) and
                    bindings[key][1] is not None and items[key]["kind"] != "unsupported" and
                    type(proof) is dict and proof, "unbound replay result " + key)
            proofs[key] = proof
    for path, entry in entries.items():
        if (entry["level"] == "meaning" and entry["exactWrite"] is True and
                active_writer(entry["steps"], entry["writer"])):
            # The root is a conjunction, not another independent certificate.
            # Its premises include every reader (including the meaningful
            # interpretation), the exact writer and the authoritative source.
            proofs[root_key(path)] = None
    closed = _grounded(items, proofs)
    paths = sorted(p for p in entries if root_key(p) in closed)
    h = sha256()
    with table.open("rb" if replay else "xb") as stream:
        for key in sorted(items):
            role, obj = bindings[key]
            row = items[key]
            state = ("closed" if key in closed else "blocked" if key in proofs else
                     "unresolved" if obj is None else "open")
            reason = None if key in closed else ("unclosed dependencies" if key in proofs else row["openReason"])
            record = dict(row, version=2, snapshot=report["snapshot"], key=key, role=role, objectId=obj,
                          content=ids[obj] if obj else None, proof=proofs.get(key), state=state, openReason=reason)
            line = encode(record) + b"\n"
            if replay:
                require(stream.read(len(line)) == line, "different role or evidence " + key)
            else:
                stream.write(line)
            h.update(line)
        if replay:
            require(not stream.read(1), "trailing role or evidence")
    kinds = Counter(row["kind"] for row in items.values())
    return dict(version=2, snapshot=report["snapshot"], graphSha256=h.hexdigest(), files=len(entries),
                obligations=len(items), obligationsByKind=dict(kinds), closedRoles=len(closed),
                formallyClosed=len(paths), closedPaths=paths, openFiles=len(entries) - len(paths),
                replayedAllInputProofs=sum(items[k]["kind"] == "allInputs" for k in closed),
                blockers=_blockers(items, entries, closed, proofs))
