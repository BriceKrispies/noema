"""Enumerate open proof obligations and separately count stored evidence.

A recorded agreement or compiler witness never becomes an all-input replay.
Only a verifier proved sound for a particular role can close that obligation.
"""
from collections import Counter, defaultdict

from inventory_audit import REGULAR_MODES, encode
from inventory_selection import validate_selection
from inventory_store import digest, require


def needs_behavior(d):
    return d["kind"] in (0, 1, 3, 4, 6, 7) or d["unsafe"]


def visible_paths(path, modules, expected):
    seen, work = {path}, [path]
    while work:
        for name in expected[work.pop()]["imports"]:
            target = modules.get(name)
            if target is not None and target not in seen:
                seen.add(target)
                work.append(target)
    return seen


def linked_modules(images, modules, expected):
    """Resolve each observed module to one compiler owner, independent of source layout."""
    by_path = defaultdict(list)
    for label, image in sorted(images.items()):
        seen = set()
        if "exe" in image:
            validate_selection(image, image.get("entryModule"))
        pin = digest(encode(image))
        for member in image["modules"]:
            name = member["module"]
            require(name not in seen and name in modules,
                    f"{label}: missing or duplicate compiler owner for {name}")
            seen.add(name)
            owner = modules[name]
            generated = image["artifactHashes"][member["generatedC"]["path"]]
            source = generated["sourcePath"].replace("\\", "/")
            require((source == owner or source.endswith("/" + owner)) and
                    generated["sourceLakeHash"] == expected[owner]["lakeHash"],
                    f"{label}: generated C and compiler source disagree for {owner}")
            by_path[owner].append((label, pin, member))
        require(seen, f"{label}: empty linked module inventory")
    return by_path


def native_members(label, image):
    """Archive membership gives a candidate input, not a selected definition."""
    for member in image.get("objects", []):
        obj = member["object"]
        if obj.startswith("ir/"):
            continue
        row = image["artifactHashes"][obj]
        source = row.get("nativeSource")
        require(source and source["lakeHash"] == row["sourceLakeHash"] and
                row["sha256"] == member["sha256"], f"unbound native input {obj}")
        yield f"native object input {label} {obj}", source, member


def native_rows(images, entries, sources, emit):
    for label, image in sorted(images.items()):
        pin = digest(encode(image))
        for statement, source, member in native_members(label, image):
            owner = source["path"]
            require(owner in entries and source["mode"] == entries[owner]["mode"] and
                    source["sha256"] == digest(sources[owner]), f"stale native owner {owner}")
            reason = ("native code equivalence and execution unchecked" if "selection" in image
                      else "headers, compilation and native provider selection unchecked")
            emit(owner, "buildDependency", statement, reason,
                 details=dict(observationSha256=pin, source=source, member=member))


def lean_rows(sources, expected, entries, ids, get, compiler, emit, assumptions, images=()):
    from inventory_receipts import read_receipts
    from inventory_lean import command_bindings, command_owner, compare_graph, family_origins

    owners = defaultdict(list)
    modules = {}
    members = {}
    executable = set()
    counts = Counter(recordedSourceProofs=0, recordedAgreements=0)
    axioms = set()
    for path, file in expected.items():
        if file["module"]:
            require(file["module"] not in modules, "duplicate compiler module")
            modules[file["module"]] = path
        for d in file["declarations"]:
            owners[d["name"]].append(path)
            if needs_behavior(d):
                executable.add((path, d["name"]))
    linked = linked_modules(images, modules, expected) if images else {}
    for path, file in sorted(expected.items()):
        deps = {modules[m] for m in file["imports"] if m in modules}
        visible = visible_paths(path, modules, expected)
        steps = entries[path]["steps"]
        graphs = [o["id"] for step in steps for o in step["outputs"] if o["id"].startswith("lean.resolved:")]
        recorded, actual, commands, used, agreements = read_receipts(
            path, file, steps, ids, get, compiler, sources)
        require(set(used) <= set(assumptions), "unapproved receipt assumptions in " + path)
        axioms.update(used)
        proofs = sorted(name + ":" + r["typeHash"] for name, r in recorded.items() if r["role"] == 0)
        counts["recordedSourceProofs"] += len(proofs)
        counts["recordedAgreements"] += len(agreements)
        members[path] = dict(sourceProofs=proofs, agreements=agreements, allInputProofs=[])
        blockers = sorted(set(file["blockers"] + compare_graph(file, actual)))
        for label, pin, member in linked.get(path, []):
            # A parser gap stays open. It does not change the identity of a
            # separately authenticated compiler graph. Reject all binding gaps.
            require(len(graphs) == 1 and all(b.startswith("lean/syntax/") for b in blockers),
                    f"{label}: missing or stale stored compiler graph for {path}: {blockers}")
            emit(path, "buildDependency", f"linked module {label} {member['module']}",
                 "source to linked code equivalence unchecked", objectId=graphs[0],
                 details=dict(observationSha256=pin, member=member, compilerBlockers=blockers))
        counts["matchingModules"] += int(not blockers)
        for reason in blockers:
            emit(path, "unsupported", reason, "compiler inventory mismatch")
        positions = command_bindings(sources[path], file["commands"], file["declarations"])
        tree, gap = command_owner(sources[path], file, steps, ids, get, compiler)
        complete = commands and tree is not None and len(positions) == len(file["declarations"])
        counts["reportedCommandCoverage"] += int(commands)
        counts["reconciledCommandCoverage"] += int(complete)
        if not complete:
            emit(path, "source", "complete command ownership", "uncovered commands",
                 details=dict(reportedByCompiler=commands, syntaxBlocker=gap,
                              unresolvedMembers=len(file["declarations"]) - len(positions)))
        command_keys = []
        for c in file["commands"]:
            counts["commands"] += 1
            label = "source command " + digest(encode(c))
            command_keys.append(key_of(path, "source", label))
            emit(path, "source", label, "source command verification",
                 objectId=tree, deps=deps, details=c)
        counts["commandsWithoutRangedMembers"] += len(command_keys) - len(set(positions.values()))
        families = {}
        if not blockers and tree and len(graphs) == 1:
            families = family_origins(file.get("catalogRolesSha256"), graphs[0], file["declarations"],
                                      file["commands"], command_keys, positions, steps, ids, get)
        indexed = {d["name"]: d for d in file["declarations"]}
        # Keep every stored-only declaration visible even if its catalog source is stale.
        if actual:
            for d in actual["declarations"]:
                if d["name"] not in indexed:
                    emit(path, "unsupported", "unmatched declaration " + d["name"], "unmatched compiler member")
        for name, d in indexed.items():
            counts["declarations"] += 1
            counts["withoutSourceRange"] += int(not d["range"])
            references = set(d["typeUses"]) | set(d["uses"])
            resolved = {n: [p for p in owners.get(n, ()) if p in visible] for n in references}
            edges = [declaration_id(p, n) for n, paths in resolved.items() for p in paths]
            externals = sorted(n for n, paths in resolved.items() if len(paths) != 1)
            if externals:
                edges.append(key_of(path, "buildDependency", "resolve references " + name))
            detail = dict(compiler=d, receipt=recorded.get(name), unresolvedOrExternal=externals)
            if name in positions:
                detail["commandOrigin"] = dict(kind="range")
                detail["containingCommand"] = command_keys[positions[name]]
                edges.append(detail["containingCommand"])
                counts["declarationsInCommands"] += 1
            else:
                # A family edge explains provenance only. The range is
                # still missing and the same origin obligation stays open.
                detail["commandOrigin"] = families.get(name, dict(kind="unknown"))
                counts["familyCommandOrigins" if name in families else "unknownCommandOrigins"] += 1
                missing = "command origin " + name
                edges.append(key_of(path, "source", missing))
                emit(path, "source", missing, "unresolved command origin")
                counts["unresolvedCommandOrigins"] += 1
            emit(path, "source", "declaration " + name, "declaration correspondence",
                 objectId=graphs[0] if graphs else None, edges=edges, details=detail)
            if needs_behavior(d):
                # Classification is conservative. A proof-only exemption needs
                # a checked derivation, never a name or an absence of samples.
                emit(path, "allInputs", "behavior " + name, "universal execution proof",
                     edges=[declaration_id(path, name)] + [
                         key_of(p, "allInputs", "behavior " + n)
                         for n in d["uses"] for p in resolved[n] if (p, n) in executable],
                     objectId=graphs[0] if graphs else None)
            if externals:
                emit(path, "buildDependency", "resolve references " + name, "external or ambiguous binding",
                     details=externals)
    return dict(counts, recordedAssumptions=sorted(axioms)), members


def key_of(owner, kind, statement):
    return digest(encode([owner, kind, statement]))


def declaration_id(owner, name):
    return key_of(owner, "source", "declaration " + name)


def root_key(owner):
    return key_of(owner, "semantics", "complete file meaning")


def reader_sources(reads):
    """Only authenticated regular-file hits depend on a source's contents.

    A miss can share a path with a symlink in the census. Misses and walks
    remain ordered observations in the reader's trace.
    """
    return {r["path"] for r in reads if r["kind"] == "blob" and r["mode"] in REGULAR_MODES}


def rank_blockers(items, entries):
    # Propagate reason bits only along actual obligation edges. A reference to
    # one declaration must not pull in unrelated failures from its owner.
    from collections import deque
    direct, bits, reverse = defaultdict(set), {}, defaultdict(list)
    for key, row in items.items():
        reason = row["openReason"]
        if reason not in direct:
            bit = 1 << len(direct)
            direct[reason] = set()
            bits[reason] = bit
        direct[reason].add(row["owner"])
        for target in row["deps"]:
            reverse[target].append(key)
    masks = {k: bits[v["openReason"]] for k, v in items.items()}
    pending = set(reverse)
    work = deque(pending)
    while work:
        key = work.popleft()
        pending.remove(key)
        mask = masks[key]
        for caller in reverse.get(key, ()):
            more = masks[caller] | mask
            if more != masks[caller]:
                masks[caller] = more
                if caller in reverse and caller not in pending:
                    work.append(caller)
                    pending.add(caller)
    roots = [masks[root_key(owner)] for owner in entries]
    ranked = [dict(reason=reason, directFiles=len(owners),
                   affectedFiles=sum(bool(mask & bits[reason]) for mask in roots))
              for reason, owners in direct.items()]
    ranked.sort(key=lambda r: (-r["affectedFiles"], -r["directFiles"], r["reason"]))
    return ranked


def inventory(report, sources, expected, native, regions, ids, get, assumptions=(), images=()):
    entries = {r["path"]: r for r in report["entries"]}
    items, by_owner = {}, defaultdict(list)

    def emit(owner, kind, statement, reason, deps=(), objectId=None, edges=(), details=None):
        require(owner in entries and reason and statement and kind in {
            "source", "reconstruction", "semantics", "buildDependency", "effect",
            "foreignSymbol", "allInputs", "unsupported"}, "invalid obligation")
        key = key_of(owner, kind, statement)
        require(key not in items, "duplicate obligation " + owner + " " + statement[:100])
        obj = objectId or entries[owner]["source"]
        links = set(edges)
        for path in deps:
            require(path in entries, "unknown dependency " + str(path))
            if path != owner:
                links.add(root_key(path))
        items[key] = dict(owner=owner, kind=kind, statement=statement, objectId=obj,
                          content=ids[obj], deps=sorted(links), openReason=reason)
        if details is not None:
            items[key]["details"] = details
        by_owner[owner].append(key)

    for path, row in entries.items():
        emit(path, "reconstruction", "exact writer", "writer correspondence proof" if row["exactWrite"]
             else "no exact writer")
        if row["level"] != "meaning":
            emit(path, "unsupported", "plugin depth", "below meaning/" + row["level"])
        if not row["steps"]:
            emit(path, "unsupported", "reader inventory", "no registered reader evidence")
        for step in row["steps"]:
            reads = step["reads"]
            emit(path, "buildDependency", "reader " + step["plugin"], "reader replay/" + step["plugin"],
                 deps=reader_sources(reads), objectId=step["id"], details=dict(reads=reads, outputs=step["outputs"]))

    evidence, members = lean_rows(sources, expected, entries, ids, get, report["leanVersion"], emit, assumptions, images)
    if images:
        native_rows(images, entries, sources, emit)
    for group in (native, regions):
        for row in group:
            emit(**row)
    for path in entries:
        emit(path, "semantics", "complete file meaning", "file correspondence proof", edges=by_owner[path])
    require(all(set(item["deps"]) <= items.keys() for item in items.values()), "dangling dependency")
    ranked = rank_blockers(items, entries)
    require(set(by_owner) == set(sources) and items, "missing file obligations")
    # This inventory has no trusted certificate importer yet. In particular,
    # neither a source proof nor an agreement in a plugin is a formal-file verdict.
    open_files = {i["owner"] for i in items.values() if i.get("openReason")}
    return items, dict(evidence=evidence, members=members, obligationsByKind=dict(Counter(i["kind"] for i in items.values())),
                       obligations=len(items), openFiles=len(open_files), formallyClosed=len(entries)-len(open_files),
                       replayedAllInputProofs=0, blockers=ranked)
