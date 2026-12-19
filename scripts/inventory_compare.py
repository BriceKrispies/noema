"""Compare separately retained formal inventories (WG-7156).

The external pins bind the reports. Independently reopen their evidence before
computing any delta. Replaying all readers and proof producers is a separate
operation. The pair digest covers the scope and the original report pins in
before/after order. Distinct files and capture IDs do not prove separate ingests.
"""
from collections import Counter, defaultdict
from contextlib import contextmanager
from hashlib import sha256
from pathlib import Path
import re

from inventory_audit import LEVELS, authenticate, encode, git_sources, parse, verified_result
from inventory_evidence import (declaration_id, key_of, native_members, needs_behavior, rank_blockers,
                                reader_sources, root_key, visible_paths)
import inventory_graph_delta
from inventory_lean import command_bindings, command_owner, compare_graph, family_origins
from inventory_receipts import stored_receipts
from inventory_store import capture_history, digest, require, snapshot
from inventory_ownership import checked_ingest
from inventory_roles import check_roles

MEMBERS = ("sourceProofs", "agreements", "allInputProofs")
REPORT = set("""policy policySha256 snapshot root toolHashes files levels exactWrites pluginMeaning ownership
                reportSha256 graphSha256 paths importsSha256 evidence obligationsByKind obligations
                openFiles formallyClosed replayedAllInputProofs blockers captureId""".split())
POLICY = set("""repo repositoryPath commit tree exclusions files excludedCounts root toolHashes foundation sourceRoles runtimeTrace
                assumptions target environment observers models checker tools""".split())
PATH = {"blob", "mode", "level", "exactWrite", "open", *MEMBERS}
ITEM = {"key", "owner", "kind", "statement", "objectId", "content", "deps", "openReason"}
KINDS = {"source", "reconstruction", "semantics", "buildDependency", "effect",
         "foreignSymbol", "allInputs", "unsupported"}
ARTIFACTS = ("report.json", "response.json", "obligations.jsonl", "store.db", "ownership.json")


def _hash(value):
    return type(value) is str and re.fullmatch("[0-9a-f]{64}", value) is not None


def _strings(items):
    return type(items) is list and all(type(x) is str and x for x in items) and len(set(items)) == len(items)


def compare(a, b, identical):
    """Compute differences on shared paths only. Additions and removals stand alone."""
    if identical:
        left, right = ({k: v for k, v in report.items() if k != "captureId"} for report in (a, b))
        require(encode(left) == encode(right), "clean inventory reports disagree")
        return dict(identical=True, sha256=digest(encode(left)), files=a["files"])
    before, after = a["paths"], b["paths"]
    shared = sorted(before.keys() & after.keys())
    out = dict(added=sorted(after.keys() - before.keys()), removed=sorted(before.keys() - after.keys()),
               changed=[p for p in shared if any(before[p][k] != after[p][k] for k in ("blob", "mode"))])
    for label, predicate in (("formal", lambda r: r["open"] == 0),
                             ("meaning", lambda r: r["level"] == "meaning" and r["exactWrite"]),
                             ("exactWrite", lambda r: r["exactWrite"])):
        out[label] = dict(gained=[p for p in shared if predicate(after[p]) and not predicate(before[p])],
                          lost=[p for p in shared if predicate(before[p]) and not predicate(after[p])])
    out["levelChanges"] = {p: [before[p]["level"], after[p]["level"]] for p in shared
                           if before[p]["level"] != after[p]["level"]}
    roles = [doc.get("policy", {}).get("sourceRoles") for doc in (a, b)]
    if any(roles):
        out["roleAuthorities"] = [digest(encode(m)) if m else None for m in roles]
        out["roleChanges"] = {p: [m["sources"][p]["roles"] if m else None for m in roles]
                              for p in shared if not all(roles) or
                              roles[0]["sources"][p]["roles"] != roles[1]["sources"][p]["roles"]}
        if all(roles):
            old, new = (set(m["release"]) for m in roles)
            out["releaseChanges"] = dict(gained=sorted(new - old), lost=sorted(old - new))
    for key, field in (("policy", "assumptions"), ("evidence", "recordedAssumptions")):
        old, new = (set(report.get(key, {}).get(field, [])) for report in (a, b))
        out[field] = dict(gained=sorted(new - old), lost=sorted(old - new))
    for label in MEMBERS:
        gained, lost = {}, {}
        for p in shared:
            old, new = (set(row.get(label, [])) for row in (before[p], after[p]))
            if new - old:
                gained[p] = sorted(new - old)
            if old - new:
                lost[p] = sorted(old - new)
        out[label] = dict(gained=gained, lost=lost)
    return out


def _separate(before, after, pins):
    files = []

    def check(path):
        require(path.is_file() and not path.is_symlink() and
                not any(path.samefile(other) for other in files), "missing or aliased artifact " + path.name)
        files.append(path)

    require(not before.parent.samefile(after.parent), "separate capture directories required")
    docs = []
    for report, pin in zip((before, after), pins, strict=True):
        require(report.name == "report.json", "expected report.json in a capture directory")
        for name in ARTIFACTS:
            check(report.parent / name)
        doc = _pinned(report, pin)
        if any(k.startswith(LINK_PREFIX) for k in doc["policy"]["observers"]):
            check(report.parent / "link-images.json")
        docs.append(doc)
    return docs


def _pinned(path, pin):
    data = path.read_bytes()
    require(_hash(pin) and digest(data) == pin, "external report pin mismatch")
    doc = parse(data)
    require(type(doc) is dict and set(doc) in (REPORT, REPORT | {"captureHistorySha256"})
            and data == encode(doc), "invalid report schema")
    capture_history(doc)
    require(all(_hash(doc[k]) for k in ("captureId", "snapshot", "policySha256", "importsSha256",
                                        "graphSha256", "reportSha256")), "invalid report digest or capture ID")
    policy = doc["policy"]
    require(type(policy) is dict and set(policy) == POLICY and digest(encode(policy)) == doc["policySha256"],
            "invalid policy schema or digest")
    for k in ("environment", "target", "observers", "models", "checker", "tools"):
        require(type(policy[k]) is dict and policy[k], "missing policy " + k)
    tools = policy["tools"]
    require(set(tools) == {"executable", "compiler", "catalog"} and all(_hash(h) for h in tools.values())
            and all(_hash(h) for h in policy["checker"].values()) and _hash(policy["foundation"]),
            "unbound tool, checker or foundation")
    require(all(_hash(h) for h in policy["environment"].values()) and
            all(_hash(h) or h == "absent" for h in policy["observers"].values()), "invalid observer pin")
    require(_strings(policy["assumptions"]) and all(a.strip() for a in policy["assumptions"])
            and _strings(policy["exclusions"]), "invalid policy lists")
    hashes = policy["toolHashes"]
    require(type(hashes) is list and hashes and all(_hash(h) or h == "absent" for h in hashes)
            and hashes[0] == tools["executable"] and tools["catalog"] in hashes
            and doc["toolHashes"] == hashes and doc["root"] == policy["root"], "tool or root mismatch")
    return doc


def _summary(doc, rpc):
    paths = doc["paths"]
    require(type(paths) is dict and paths and type(doc["files"]) is int and
            len(paths) == doc["files"] and encode(doc["files"]) == encode(doc["policy"]["files"]),
            "empty or inconsistent file cohort")
    require(type(doc["obligations"]) is int and doc["obligations"] > 0 and
            type(doc["openFiles"]) is int and doc["openFiles"] == len(paths)
            and encode(doc["formallyClosed"]) == b"0" and encode(doc["replayedAllInputProofs"]) == b"0",
            "unsupported formal credit")
    levels = dict.fromkeys(LEVELS, 0)
    exact = 0
    for p, row in paths.items():
        require(set(row) == PATH and row["level"] in levels and type(row["exactWrite"]) is bool
                and type(row["open"]) is int and row["open"] > 0, "invalid path verdict " + p)
        require(all(_strings(row[k]) for k in MEMBERS) and not row["allInputProofs"],
                "duplicate evidence or unsupported all-input proof")
        levels[row["level"]] += 1
        exact += int(row["exactWrite"])
    require(encode(doc["levels"]) == encode(levels) and encode(doc["exactWrites"]) == encode(exact)
            and doc["pluginMeaning"] is (levels["meaning"] == exact == len(paths)), "invalid level counts")
    require(len(rpc["entries"]) == len(paths) and {r["path"] for r in rpc["entries"]} == paths.keys(),
            "RPC file membership mismatch")
    for entry in rpc["entries"]:
        row = paths[entry["path"]]
        require((entry["gitBlob"], entry["mode"], entry["level"], entry["exactWrite"]) ==
                (row["blob"], row["mode"], row["level"], row["exactWrite"]), "file verdict mismatch")


LINK_PREFIX = "lake-image/"


def link_pins(images):
    return {name: digest(encode(image)) for name, image in images.items()}


def _link_images(folder, policy):
    pins = {k: v for k, v in policy["observers"].items() if k.startswith(LINK_PREFIX)}
    if not pins:
        return {}
    path = folder / "link-images.json"
    require(not path.is_symlink(), "aliased link evidence")
    raw = path.read_bytes()
    images = parse(raw)
    require(type(images) is dict and raw == encode(images) and link_pins(images) == pins,
            "unbound link evidence")
    return images


def runtime_images(folder, policy):
    """Supply the original link preimages only for installation-bound runtime joins."""
    if (policy.get("runtimeTrace") or {}).get("schema") == 4:
        return _link_images(folder, policy)
    return None


def _linked_rows(folder, policy):
    images = _link_images(folder, policy)
    if not images:
        return {}
    pins = policy["observers"]
    rows = {}
    for label, image in images.items():
        for member in image["modules"]:
            statement = f"linked module {label} {member['module']}"
            require(statement not in rows, "duplicate linked module")
            rows[statement] = (pins[label], member)
        for statement, source, member in native_members(label, image):
            require(statement not in rows, "duplicate native input")
            rows[statement] = (pins[label], source, member)
    require(rows, "empty link evidence")
    return rows


def _lean_edges(expected, items, roots, members, behaviors, resolutions):
    """Reconstruct dependency sets from the pinned compiler and parser replay.

    An existing edge target and a complete file root do not imply that a
    declaration names every dependency or that its behavior row even exists.
    """
    modules, owners, executable = {}, defaultdict(set), set()
    for path, file in expected.items():
        if file["module"]:
            require(file["module"] not in modules, "duplicate compiler module")
            modules[file["module"]] = path
        for d in file["declarations"]:
            owners[d["name"]].add(path)
            if needs_behavior(d):
                executable.add((path, d["name"]))

    for path, file in expected.items():
        imported = {root_key(modules[m]) for m in file["imports"] if m in modules and modules[m] != path}
        require(all(set(items[k]["deps"]) == imported for k, _, _ in roots[path]),
                "different Lean command imports")
        visible = visible_paths(path, modules, expected)
        claims = {d["name"]: d for d in members[path]}
        for d in file["declarations"]:
            name = d["name"]
            claim = claims[name]
            key = declaration_id(path, name)
            dependencies = {claim["link"] or key_of(path, "source", "command origin " + name)}
            refs = {ref: owners.get(ref, set()) & visible for ref in set(d["typeUses"]) | set(d["uses"])}
            dependencies.update(declaration_id(p, ref) for ref, paths in refs.items() for p in paths)
            external = sorted(ref for ref, paths in refs.items() if len(paths) != 1)
            require(claim["external"] == external, "different unresolved Lean references")
            if external:
                resolution = key_of(path, "buildDependency", "resolve references " + name)
                require(resolutions.pop(resolution, None) == external, "missing or wrong Lean resolution")
                dependencies.add(resolution)
            require(set(items[key]["deps"]) == dependencies, "different Lean declaration dependencies")
            if (path, name) in executable:
                behavior = key_of(path, "allInputs", "behavior " + name)
                calls = {key_of(p, "allInputs", "behavior " + ref)
                         for ref in d["uses"] for p in refs[ref] if (p, ref) in executable}
                require(behavior in behaviors and set(items[behavior]["deps"]) == calls | {key},
                        "missing or wrong Lean behavior dependencies")
                behaviors.remove(behavior)
    require(not behaviors and not resolutions, "unexpected Lean behavior or resolution")


def _graph(path, doc, ids, rpc, sources=None, get=None, expected=None):
    """Stream the graph, retaining only the data needed for closure and evidence counts."""
    by_owner, items, kinds = defaultdict(set), {}, Counter()
    proofs, agreements, axioms = defaultdict(list), defaultdict(list), set()
    lean = {p for p in doc["paths"] if p.endswith(".lean")}
    unmatched, uncovered = set(), {}
    syntax, roots, members = defaultdict(list), defaultdict(list), defaultdict(list)
    stored_only = defaultdict(set)
    behaviors, resolutions = set(), {}
    commands, containing, missing, unresolved = set(), set(), set(), set()
    counts = Counter(recordedSourceProofs=0, recordedAgreements=0)
    readers = {key_of(row["path"], "buildDependency", "reader " + step["plugin"]): step
               for row in rpc["entries"] for step in row["steps"]}
    linked = _linked_rows(path.parent, doc["policy"])
    entries = {row["path"]: row for row in rpc["entries"]}
    graphs = {row["path"]: [o["id"] for step in row["steps"] for o in step.get("outputs", [])
                            if o["id"].startswith("lean.resolved:")] for row in rpc["entries"]}
    last = ""
    h = sha256()
    with path.open("rb") as stream:
        for line in stream:
            h.update(line)
            item = parse(line)
            require(set(item) in (ITEM, ITEM | {"details"}) and line == encode(item) + b"\n",
                    "unexpected graph row")
            key, owner, kind = item["key"], item["owner"], item["kind"]
            statement, reason = item["statement"], item["openReason"]
            require(owner in doc["paths"] and kind in KINDS and type(statement) is str and statement
                    and type(reason) is str and reason and key == key_of(owner, kind, statement) and key > last,
                    "invalid, duplicate or unordered obligation")
            last = key
            require(ids[item["objectId"]] == item["content"], "stale obligation object")
            if kind == "buildDependency" and statement.startswith("linked module "):
                require(statement in linked and graphs[owner] == [item["objectId"]],
                        "unbound linked module")
                pin, member = linked.pop(statement)
                require(item["details"]["observationSha256"] == pin and
                        encode(member) == encode(item["details"]["member"]), "mismatched linked module")
            if kind == "buildDependency" and statement.startswith("native object input "):
                require(statement in linked, "unexpected native input")
                pin, source, member = linked.pop(statement)
                require(owner == source["path"] and source["mode"] == entries[owner]["mode"] and
                        item["objectId"] == entries[owner]["source"] and
                        encode(item.get("details")) == encode(dict(observationSha256=pin,
                                                                  source=source, member=member)),
                        "mismatched native input")
            if key in readers:
                step = readers.pop(key)
                require(item["objectId"] == step["id"] and
                        item["deps"] == sorted(map(root_key, reader_sources(step["reads"]) - {owner})) and
                        encode(item.get("details")) == encode(dict(reads=step["reads"], outputs=step["outputs"])),
                        "reader obligation differs from stored trace")
            deps = item["deps"]
            require(_strings(deps) and deps == sorted(deps), "invalid obligation edges")
            kinds[kind] += 1
            by_owner[owner].add(key)
            items[key] = dict(owner=owner, openReason=reason, deps=deps)
            if owner not in lean:
                continue
            source = entries[owner]["source"]
            if kind == "unsupported" and reason == "compiler inventory mismatch":
                unmatched.add(owner)
                syntax[owner].append(statement)
            elif kind == "unsupported" and reason == "unmatched compiler member":
                require(statement.startswith("unmatched declaration "), "invalid unmatched declaration")
                stored_only[owner].add(statement.removeprefix("unmatched declaration "))
            elif kind == "source" and statement == "complete command ownership":
                require(not deps and item["objectId"] == source and reason == "uncovered commands",
                        "invalid Lean command blocker")
                uncovered[owner] = item["details"]
            elif kind == "source" and statement.startswith("source command "):
                require(statement == "source command " + digest(encode(item["details"])) and
                        reason == "source command verification", "wrong command identity")
                roots[owner].append((key, item["objectId"], item["details"]))
                commands.add((owner, key))
                counts["commands"] += 1
            elif kind == "source" and statement.startswith("command origin "):
                require(not deps and item["objectId"] == source and reason == "unresolved command origin"
                        and "details" not in item, "invalid Lean command origin obligation")
                unresolved.add((owner, key))
            elif kind == "allInputs":
                require(statement.startswith("behavior ") and reason == "universal execution proof" and
                        item["objectId"] == (graphs[owner] or [source])[0] and "details" not in item,
                        "invalid Lean behavior")
                behaviors.add(key)
            elif kind == "buildDependency" and statement.startswith("resolve references "):
                require(not deps and item["objectId"] == source and reason == "external or ambiguous binding",
                        "invalid Lean resolution")
                resolutions[key] = item["details"]
            elif kind == "source" and statement.startswith("declaration "):
                compiler, receipt = item["details"]["compiler"], item["details"]["receipt"]
                name = compiler["name"]
                require(type(item["details"].get("commandOrigin")) is dict and
                        reason == "declaration correspondence", "missing Lean command origin")
                members[owner].append(dict(name=name, range=compiler["range"],
                                           compilerHash=digest(encode(compiler)), receipt=receipt,
                                           graph=item["objectId"],
                                           external=item["details"].get("unresolvedOrExternal"),
                                           origin=item["details"]["commandOrigin"],
                                           link=item["details"].get("containingCommand")))
                require(statement == "declaration " + name, "wrong declaration identity")
                counts["declarations"] += 1
                counts["withoutSourceRange"] += int(not compiler["range"])
                if "containingCommand" in item["details"]:
                    command = item["details"]["containingCommand"]
                    require(compiler["range"] and command in deps, "unbound command origin")
                    containing.add((owner, command))
                    counts["declarationsInCommands"] += 1
                else:
                    origin = key_of(owner, "source", "command origin " + name)
                    require(origin in deps, "missing command origin obligation")
                    missing.add((owner, origin))
                    counts["unresolvedCommandOrigins"] += 1
                if receipt is not None:
                    require(_hash(receipt["typeHash"]) and type(receipt["role"]) is int and
                            type(receipt["linkedMembers"]) is int and receipt["linkedMembers"] >= 0
                            and _strings(receipt["assumptions"]), "invalid source receipt")
                    axioms.update(receipt["assumptions"])
                    if receipt["role"] == 0:
                        proofs[owner].append(name + ":" + receipt["typeHash"])
                    if receipt["linkedMembers"]:
                        agreements[owner].append(name)
    require(h.hexdigest() == doc["graphSha256"], "graph digest mismatch")
    require(not readers, "missing reader obligation")
    require(not linked, "missing linked module obligation or native input")
    require(len(items) == doc["obligations"] and encode(dict(kinds)) == encode(doc["obligationsByKind"]),
            "graph totals mismatch")
    for owner, row in doc["paths"].items():
        root = root_key(owner)
        require(len(by_owner[owner]) == row["open"] and root in items and
                set(items[root]["deps"]) == by_owner[owner] - {root} and
                key_of(owner, "reconstruction", "exact writer") in by_owner[owner],
                "incomplete file obligation set")
        require(row["sourceProofs"] == sorted(proofs[owner]) and row["agreements"] == sorted(agreements[owner]),
                "evidence membership differs from graph")
        counts["recordedSourceProofs"] += len(proofs[owner])
        counts["recordedAgreements"] += len(agreements[owner])
    if lean:
        require(containing <= commands and missing == unresolved, "invalid command ownership")
        require(sources is not None and get is not None, "missing Lean ownership inputs")
        require(type(expected) is dict and expected.keys() == lean, "missing independent Lean inventory")
        require(doc["importsSha256"] == digest(encode({p: f["imports"] for p, f in expected.items()})),
                "different Lean import inventory")
        reported = 0
        for owner in lean:
            rows = sorted(roots[owner], key=lambda row: row[2]["normalizedStart"])
            file = expected[owner]
            source = sources[owner]
            require(file["path"] == owner and file["sha256"] == digest(source), "wrong Lean inventory source")
            require(encode(file["commands"]) == encode([r[2] for r in rows]), "different Lean parser roots")
            # A report pin fixes the submitted rows, including any omissions.
            # Reopen the compiler outputs independently before counting them.
            recorded, actual, flag, _, _, proof = stored_receipts(
                owner, entries[owner]["steps"], ids, get, rpc["leanVersion"], sources)
            stored = {d["name"]: d for d in actual["declarations"]} if actual else {}
            names = {d["name"] for d in members[owner]}
            require(stored_only[owner] == stored.keys() - names, "missing or extra stored Lean member")
            catalog = {d["name"]: d for d in file["declarations"]}
            require(names == catalog.keys() and
                    all(d["compilerHash"] == digest(encode(catalog[d["name"]])) for d in members[owner]),
                    "Lean declarations differ from compiler graph")
            blockers = set(file["blockers"] + compare_graph(file, actual))
            if proof:
                require(proof == file.get("receiptId"), "different Lean catalog receipt")
            elif actual and file.get("receiptId"):
                blockers.add("lean/stored-mismatch/receiptId")
            require(blockers == set(syntax[owner]), "different Lean compiler blockers")
            if owner in unmatched:
                recorded, flag = {}, False
            binding = graphs[owner][0] if actual else entries[owner]["source"]
            require(all(d["graph"] == binding and encode(d["receipt"]) == encode(recorded.get(d["name"]))
                        for d in members[owner]), "unbound Lean declaration or receipt")
            positions = command_bindings(source, file["commands"], members[owner])
            tree, gap = command_owner(source, file, entries[owner]["steps"], ids, get, rpc["leanVersion"])
            require(all(obj == (tree or entries[owner]["source"]) for _, obj, _ in rows),
                    "unbound Lean command tree")
            families = {}
            if actual and not blockers and tree:
                families = family_origins(file.get("catalogRolesSha256"), binding,
                                          actual["declarations"], file["commands"],
                                          [r[0] for r in rows], positions, entries[owner]["steps"], ids, get)
            for d in members[owner]:
                i = positions.get(d["name"])
                require(d["link"] == (None if i is None else rows[i][0]), "wrong containing command")
                origin = dict(kind="range") if i is not None else families.get(d["name"], dict(kind="unknown"))
                require(encode(d["origin"]) == encode(origin), "wrong Lean command origin")
                if i is None:
                    counts["familyCommandOrigins" if d["name"] in families else "unknownCommandOrigins"] += 1
            absent = len(members[owner]) - len(positions)
            if not flag or gap or absent:
                require(owner in uncovered, "missing Lean command blocker")
                detail = uncovered[owner]
                require(encode(detail) == encode(dict(reportedByCompiler=flag, syntaxBlocker=gap,
                                                      unresolvedMembers=absent)),
                        "inconsistent Lean command blocker")
            else:
                require(owner not in uncovered, "spurious Lean command blocker")
            reported += int(flag)
        _lean_edges(expected, items, roots, members, behaviors, resolutions)
        counts["commandsWithoutRangedMembers"] = len(commands - containing)
        counts["matchingModules"] = len(lean - unmatched)
        counts["reportedCommandCoverage"] = reported
        counts["reconciledCommandCoverage"] = len(lean) - len(uncovered)
    require(encode(doc["evidence"]) == encode(dict(counts, recordedAssumptions=sorted(axioms))),
            "evidence totals disagree with graph")
    require(all(d in items for item in items.values() for d in item["deps"]), "dangling obligation")
    require(encode(doc["blockers"]) == encode(rank_blockers(items, doc["paths"])), "blocker ranking mismatch")


@contextmanager
def authenticated_inventory(folder, doc, role_pin, *, copy_to=None):
    """Authenticate the census and source objects of a pinned capture.

    Callers checking obligations or ownership must still verify those artifacts.
    The yielded object reader is valid only inside the snapshot transaction.
    """
    response = parse((folder / "response.json").read_bytes())
    rpc = verified_result(response)
    require(digest(encode(rpc)) == doc["reportSha256"] and rpc["snapshot"] == doc["snapshot"]
            and encode(rpc["revision"]) == b"2" and rpc["root"] == doc["root"],
            "unbound verification result")
    _summary(doc, rpc)
    policy = doc["policy"]
    assumptions = doc["evidence"]["recordedAssumptions"]
    require(_strings(assumptions) and set(assumptions) <= set(policy["assumptions"]),
            "recorded proof assumptions exceed policy")
    repo = Path(policy["repositoryPath"])
    require(repo.is_absolute() and repo.resolve(strict=True).name == policy["repo"]
            and (repo / ".git").exists(), "wrong Git repository")
    tree, files, sources, skipped = git_sources(repo, policy["commit"], policy["exclusions"])
    require(tree == policy["tree"] and len(files) == doc["files"] and
            encode(skipped) == encode(policy["excludedCounts"]), "Git cohort differs from policy")
    check_roles(policy, files, sources, role_pin)
    with snapshot(folder / "store.db", 2, doc["snapshot"], policy["foundation"],
                  history_pin=capture_history(doc), copy_to=copy_to) as (ids, get):
        authenticate(rpc, repo=policy["repo"], commit=policy["commit"], tree=tree, files=files,
                     sources=sources, exclusions=policy["exclusions"], tool_hashes=policy["toolHashes"],
                     ids=ids, get=get)
        yield rpc, sources, ids, get


def _verify(folder, doc, role_pin, expected, *, delta_pin=None):
    with authenticated_inventory(folder, doc, role_pin) as (rpc, sources, ids, get):
        graph = checked_ingest((folder / "ownership.json").read_bytes(), doc, rpc, role_pin,
                               runtime_images=runtime_images(folder, doc["policy"]))
        projection = inventory_graph_delta.index(graph, doc, rpc, delta_pin) if delta_pin else None
        del graph
        _graph(folder / "obligations.jsonl", doc, ids, rpc, sources, get, expected)
        return projection


def bundles(before, after, pins, identical, role_pins=(None, None), *, replay=None):
    """The caller supplies separate pins and, for Lean, an independent replay of each capture."""
    pins = tuple(pins)
    require(len(pins) == 2 and all(_hash(pin) for pin in pins), "two external SHA-256 pins required")
    a, b = _separate(before, after, pins)
    require(a["captureId"] != b["captureId"], "capture ID reused")
    projections = []
    for i, (path, doc, role_pin) in enumerate(zip((before, after), (a, b), role_pins, strict=True)):
        # Keep just one replay in memory. Never derive a compiler path from a submitted report.
        projections.append(_verify(path.parent, doc, role_pin, replay(i, path, doc, role_pin) if replay else None,
                                   delta_pin=None if identical else pins[i]))
    result = compare(a, b, identical)
    # The equality digest omits each capture ID. Preserve which reports were checked.
    pair = dict(scope="separately retained reports", reportPins=list(pins))
    result["pair"] = dict(pair, sha256=digest(encode(pair)))
    result["captureHistorySha256"] = [capture_history(a), capture_history(b)]
    if not identical:
        result["ownership"] = inventory_graph_delta.delta(*projections)
    return result
