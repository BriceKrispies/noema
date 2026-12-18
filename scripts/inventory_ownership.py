"""Versioned, occurrence-preserving observations for a pinned generation.

The graph is a deterministic projection of authenticated inputs. Edge identity
is (origin, ordinal), including when two adjacent reads have equal endpoints.
Registrations, compiler inputs and archive offers are not executions. Role
assertions must come from a separately pinned, exhaustive source manifest.
Without it we still report observations, but cannot certify a release scope.
"""
from pathlib import Path, PureWindowsPath
import re
import unicodedata

from inventory_audit import REGULAR_MODES, encode, parse
from inventory_link_ownership import append_selection
from inventory_roles import authority, check_live, check_projection, declarations, role_summary
from inventory_store import digest, require


RELATIONS = {
    "declared-generator": ("source", "source"), "declared-input": ("source", "source"),
    "build-recorder": ("artifact", "source"),
    "build-config": ("artifact", "source"), "toolchain-pin": ("artifact", "source"),
    "compiler-walk": ("artifact", "directory"),
    "parsed-as": ("source", "object"), "registered-image": ("tool", "artifact"),
    "built-by": ("artifact", "build-unit"), "build-input": ("build-unit", "build-unit"),
    "subject": ("reader", "source"), "read": ("reader", "source"),
    "miss": ("reader", "absent"),
    "walk": ("reader", "directory"), "output": ("reader", "object"),
    "registration": ("generation", "tool"), "uses": ("reader", "tool"),
    "image": ("generation", "artifact"), "link-input": ("artifact", "artifact"),
    "archive-member": ("artifact", "artifact"), "compiled-from": ("artifact", "source"),
    "generated-from": ("artifact", "artifact"), "initializer": ("artifact", "artifact"),
    "direct-object": ("artifact", "artifact"), "extracted-member": ("artifact", "artifact"),
    "unextracted-member": ("artifact", "artifact"), "discarded-object": ("artifact", "artifact"),
    "selected-provider": ("artifact", "artifact"),
    "selected-image": ("artifact", "artifact"),
    "include": ("artifact", "source"), "embedded": ("artifact", "source"),
    "uses-compiler": ("artifact", "tool"), "system-include": ("artifact", "external"),
    "launch": ("process", "process"), "load": ("process", "artifact"),
    "runs": ("process", "artifact"), "stages": ("process", "source"),
    "present-at-start": ("process", "staged"), "mapped": ("process", "staged"),
    "same-sha256": ("staged", "source"),
    "named-in-argv": ("process", "staged"),
    "exited": ("process", "exit"),
}


def _sha(s):
    return type(s) is str and re.fullmatch(r"[0-9a-f]{64}", s)


def _path(path):
    require(type(path) is str and path and not any(c in path for c in "\\:\0") and
            all(part and part[-1] not in ". " and not PureWindowsPath(part).is_reserved()
                for part in path.split("/")), "ambiguous generation path")
    return unicodedata.normalize("NFC", path).casefold()


def _paths(names, *, probes=()):
    """Only real files occupy leaves. All observed paths must agree on spelling."""
    spellings, leaves = {}, set()

    def record(name):
        parts = name.split("/")
        for i in range(1, len(parts) + 1):
            prefix = "/".join(parts[:i])
            key = _path(prefix)
            require(spellings.setdefault(key, prefix) == prefix, "aliased path " + name)
        return key

    for name in names:
        key = record(name)
        require(key not in leaves, "duplicate path " + name)
        leaves.add(key)
    for key in spellings:
        require(key.rpartition("/")[0] not in leaves, "file used as a directory")
    for name in probes:
        record(name)


class Graph:
    def __init__(self):
        self.nodes = {}
        self.events = {}
        self.crossings = []

    def node(self, kind, name, content, **fields):
        require(type(name) is str and name and _sha(content), "missing generation binding")
        key = kind + ":" + name
        value = dict(kind=kind, content=content, **fields)
        require(self.nodes.setdefault(key, value) == value, "conflicting generation binding " + key)
        return key

    def edge(self, origin, index, relation, parent, child):
        require(_sha(origin) and type(index) is int and index == len(self.events.get(origin, [])),
                "missing or duplicate occurrence")
        require(parent in self.nodes and child in self.nodes and
                RELATIONS.get(relation) == (self.nodes[parent]["kind"], self.nodes[child]["kind"]),
                "missing endpoint or incorrect relation")
        self.events.setdefault(origin, []).append([relation, parent, child])

    def append(self, origin, relation, parent, child):
        self.edge(origin, len(self.events.get(origin, [])), relation, parent, child)

    def runtime(self, events, pin):
        """Import one independently pinned, ordered process trace. A process
        identity is its start occurrence, never a reusable operating-system PID.
        All artifact and staging identities must resolve in this generation.
        """
        require(type(events) is list and events and digest(encode(events)) == pin and
                pin not in self.events, "missing, repeated or stale process trace")
        processes = {}
        for index, event in enumerate(events):
            require(type(event) is dict and set(event) == {"index", "operation", "process", "target", "content"}
                    and type(event["index"]) is int and event["index"] == index,
                    "missing or duplicate process occurrence")
            operation, parent, target = event["operation"], event["process"], event["target"]
            require(type(parent) is int and type(target) is str and target in self.nodes and
                    self.nodes[target]["content"] == event["content"], "unbound process target")
            if operation == "start":
                require((parent == -1 and index == 0) or parent in processes, "unknown parent process")
                process = self.node("process", f"{pin}/{index}", digest(encode(event)))
                processes[index] = process
                if index:
                    self.append(pin, "launch", processes[parent], process)
                self.append(pin, "runs", process, target)
            else:
                require(operation in ("load", "stages") and parent in processes, "unknown runtime edge")
                self.append(pin, operation, processes[parent], target)


def _readers(g, rpc, tool, excluded):
    # Lookups are against the filtered Git tree. A miss is an observation
    # about that view, never a claim that the host or full tree lacks a file.
    # Excluded roots do not occur among the source nodes. Keep their
    # spellings in the same namespace as positive and negative observations.
    probes = {rule.removesuffix("/") for rule in excluded}
    for row in rpc["entries"]:
        for step in row["steps"]:
            origin = step["content"]
            require(origin not in g.events, "duplicate reader origin")
            reader = g.node("reader", step["id"], origin, plugin=step["plugin"])
            g.append(origin, "uses", reader, tool)
            g.append(origin, "subject", reader, "source:" + row["path"])
            for read in step["reads"]:
                if read["kind"] == "blob":
                    require(set(read) == {"kind", "path", "mode", "gitBlob"},
                            "incomplete blob lookup evidence")
                    path = read["path"]
                    _path(path)
                    source = "source:" + path
                    observed = (read["mode"], read["gitBlob"])
                    node = g.nodes.get(source)
                    if node is not None and node["mode"] in REGULAR_MODES:
                        require(observed == (node["mode"], node["gitBlob"]) and all(observed),
                                "stale or missing blob lookup for present source")
                        g.append(origin, "read", reader, source)
                    else:
                        require(observed == ("", ""), "missing endpoint for positive blob lookup")
                        probes.add(path)
                        target = g.node("absent", path, digest(encode(["blob", path, "", ""])))
                        g.append(origin, "miss", reader, target)
                        for rule in excluded:
                            if path == rule or (rule.endswith("/") and path.startswith(rule)):
                                g.crossings.append([origin, len(g.events[origin]) - 1, rule])
                else:
                    require(read["kind"] == "walk" and read["filter"] == "**", "unknown read")
                    prefix = read["prefix"]
                    if prefix:
                        probes.add(prefix.removesuffix("/"))
                    directory = g.node("directory", "**/" + prefix, read["digest"], prefix=prefix)
                    g.append(origin, "walk", reader, directory)
                    for exclusion in excluded:
                        if prefix.startswith(exclusion) or exclusion.startswith(prefix):
                            g.crossings.append([origin, len(g.events[origin]) - 1, exclusion])
            for output in step["outputs"]:
                target = g.node("object", output["id"], output["content"])
                g.append(origin, "output", reader, target)
    _paths((row["path"] for row in rpc["entries"]), probes=sorted(probes))


def _build_crossings(g, observations, excluded):
    """Keep each crossing at its link origin as well as at the reader."""
    for origin in sorted(pin for pin, rows in observations.items() if rows[0][0] == "image"):
        rows = observations[origin]
        for i, (relation, _, endpoint) in enumerate(rows):
            if relation == "compiler-walk":
                prefix = g.nodes[endpoint]["prefix"]
                for rule in excluded:
                    if prefix.startswith(rule) or rule.startswith(prefix):
                        g.crossings.append([origin, i, rule])


def _build(g, root, images, files, expected, *, historical_inputs=False):
    owners = {record["module"]: path for path, record in expected.items() if record["module"]}
    memberships = {}
    # Every image refers to the same build tree. An identical artifact
    # name can recur across link jobs, an alternate spelling cannot.
    _paths(sorted({path for image in images.values() for path in image["artifactHashes"]}))
    for label, image in sorted(images.items()):
        origin = digest(encode([label, image]))
        rows = image["artifactHashes"]
        for path, row in rows.items():
            require(not path.startswith("runtime/"), "runtime occurrence in build evidence")
            g.node("artifact", path, row["sha256"], trace=row["traceSha256"])
        exe = "artifact:" + image["exe"]
        require(g.nodes[exe]["content"] == image["sha256"], "stale image")
        g.append(origin, "image", root, exe)
        for job in image["jobs"]:
            kind = "link-input" if job["path"] == image["exe"] else "archive-member"
            for path in job["inputs"]:
                g.append(origin, kind, "artifact:" + job["path"], "artifact:" + path)
        append_selection(g, origin, image)
        selected = {m["module"] for m in image["modules"]}
        for member in image["modules"] + image["unselectedModules"]:
            c = member["generatedC"]["path"]
            for candidate in member["objectCandidates"]:
                g.append(origin, "generated-from", "artifact:" + candidate["object"], "artifact:" + c)
            if member["module"] in selected:
                # The compiler owner was checked by linked_modules. Preserve
                # exactly that relative path, not a basename or suffix guess.
                owner = owners[member["module"]]
                g.append(origin, "compiled-from", "artifact:" + c, "source:" + owner)
                # The validated catalog binds these Git inputs for every
                # selected module. Neither is a claim that a compiler ran.
                if not historical_inputs:
                    for relation, path in (("build-config", "lakefile.lean"), ("toolchain-pin", "lean-toolchain")):
                        require(path in files and files[path]["mode"] in REGULAR_MODES,
                                "missing or nonregular build input " + path)
                        g.append(origin, relation, "artifact:" + c, "source:" + path)
                # Grammar and imported modules may also walk directories in
                # this step. Consume one matching read per catalog occurrence.
                walks = (read for step in files[owner]["steps"]
                         if step["plugin"] == "elaborator:lean-compiler-syntax"
                         for read in step["reads"] if read["kind"] == "walk")
                for kind, tag, data in expected[owner]["compilerInputs"]:
                    if (kind, tag) == ("Input", 0):
                        require(data[1] == g.nodes["source:" + data[0]]["sha256"], "stale embedded input")
                        g.append(origin, "embedded", "artifact:" + c, "source:" + data[0])
                    else:
                        require((kind, tag) == ("Walk", 0), "unsupported compiler input")
                        if historical_inputs:
                            continue
                        prefix, paths = data
                        if prefix not in memberships:
                            names = sorted(p for p in files if p.startswith(prefix))
                            require(prefix.endswith("/") and prefix != "/" and
                                    all(files[p]["mode"] in REGULAR_MODES for p in names),
                                    "irregular compiler directory " + prefix)
                            listing = sorted(f"{p}\t{files[p]['mode']}\n" for p in names)
                            memberships[prefix] = names, digest("".join(listing).encode())
                        names, membership = memberships[prefix]
                        require(names == paths, "stale compiler directory " + prefix)
                        require(any(r["prefix"] == prefix and r["digest"] == membership for r in walks),
                                "unobserved compiler directory " + prefix)
                        g.append(origin, "compiler-walk", "artifact:" + c, "directory:**/" + prefix)
        for member in image["objects"]:
            obj = member["object"]
            if obj.startswith("ir/"):
                continue
            source = rows[obj]["nativeSource"]
            target = "source:" + source["path"]
            require(source["mode"] == files[source["path"]]["mode"] and
                    source["sha256"] == g.nodes[target]["sha256"], "stale compilation source")
            g.append(origin, "compiled-from", "artifact:" + obj, target)
            build = rows[obj]["nativeCompilation"]
            recorder = "source:" + build["recorderPath"]
            require(g.nodes[recorder]["sha256"] == build["recorderSha256"], "stale build recorder")
            g.append(origin, "build-recorder", "artifact:" + obj, recorder)
            compiler = build["compiler"]
            cc = g.node("tool", compiler["path"], compiler["sha256"])
            g.append(origin, "uses-compiler", "artifact:" + obj, cc)
            # Indexes deduplicate repeated headers, the production depfile does not.
            for item in build["inputs"][1:]:
                name, sha = item["path"], item["sha256"]
                if name in build["systemInputs"]:
                    require(build["systemInputs"][name] == sha, "stale system header")
                    header = g.node("external", name, sha)
                    g.append(origin, "system-include", "artifact:" + obj, header)
                else:
                    path = Path(name).relative_to(build["cwd"]).as_posix()
                    require(build["gitInputs"][path]["mode"] == files[path]["mode"] and
                            sha == g.nodes["source:" + path]["sha256"], "stale native input")
                    g.append(origin, "include", "artifact:" + obj, "source:" + path)


def _ingest(policy, rpc, role_pin):
    """The part of a generation recoverable from its authenticated store and policy."""
    require(policy["root"] == rpc["root"] and rpc["toolHashes"] == policy["toolHashes"]
            and policy["tools"]["executable"] == rpc["toolHashes"][0], "generation tool or root mismatch")
    entries = rpc["entries"]
    files = {row["path"]: row for row in entries}
    require(len(entries) == len(files) == policy["files"] > 0, "wrong generation membership")
    subject = dict(policy=digest(encode(policy)), commit=policy["commit"], tree=policy["tree"],
                   revision=rpc["revision"], snapshot=rpc["snapshot"], root=rpc["root"],
                   rootContent=rpc["rootContent"], toolContent=rpc["toolContent"])
    identity = digest(encode(subject))
    g = Graph()
    root = g.node("generation", rpc["root"], identity)
    tool = g.node("tool", rpc["tool"], rpc["toolContent"])
    for slot, content in enumerate(rpc["toolHashes"]):
        if content != "absent":
            registered = g.node("tool", "registered/" + str(slot), content)
            g.append(identity, "registration", root, registered)
    roles = authority(policy, {p: (e["mode"], e["sha256"]) for p, e in files.items()}, role_pin)
    for path, row in files.items():
        require(not any(path.startswith(p) for p in policy["exclusions"]), "excluded source in generation")
        require(row["mode"] in (*REGULAR_MODES, "120000"), "invalid Git blob mode")
        g.node("source", path, row["sourceContent"], mode=row["mode"], gitBlob=row["gitBlob"],
               source=row["source"], sha256=row["sha256"], classification=roles[path] if roles else None)
    for edge in declarations(roles):
        g.append(role_pin, *edge)
    _readers(g, rpc, tool, policy["exclusions"])
    return g, subject, files, root, identity


def checked_ingest(raw, doc, rpc, role_pin=None, *, runtime_images=None):
    """Bind imported store facts to the authenticated RPC, even without a role manifest.

    Other observers must still replay their own evidence. They cannot add
    store endpoints, move a reader edge to another origin or change a crossing.
    """
    policy, summary = doc["policy"], doc["ownership"]
    require(digest(raw) == summary["sha256"], "ownership graph digest mismatch")
    graph = parse(raw)
    require(type(graph) is dict and set(graph) == {"schema", "subject", "nodes", "observations", "crossings"}
            and encode(graph["schema"]) == b"1" and encode(graph) == raw, "invalid ownership graph")
    g, subject, _, root, identity = _ingest(policy, rpc, role_pin)
    require(encode(graph["subject"]) == encode(subject) and summary["generation"] == identity and
            subject["policy"] == doc["policySha256"] and subject["snapshot"] == doc["snapshot"] and
            subject["root"] == doc["root"] and rpc["toolHashes"] == doc["toolHashes"],
            "foreign ownership generation")
    nodes, observations = graph["nodes"], graph["observations"]
    require(type(nodes) is dict and type(observations) is dict and
            g.nodes.keys() <= nodes.keys() and g.events.keys() <= observations.keys(),
            "missing ownership endpoint or origin")
    runtime = policy["runtimeTrace"]
    trace = runtime["sha256"] if runtime is not None else None
    require(runtime is None or (_sha(trace) and trace in observations and trace not in g.events),
            "missing or conflicting runtime origin")
    for key, node in nodes.items():
        kind, _, name = key.partition(":")
        require(name and type(node) is dict and node["kind"] == kind and _sha(node["content"]),
                "invalid ownership endpoint " + key)
        if key in g.nodes:
            require(node == g.nodes[key], "stale ownership endpoint " + key)
        else:
            require(kind in ("artifact", "external", "process", "staged", "exit", "tool") and
                    not key.startswith(("tool:registered/", "tool:ingest.tool:")), "foreign ownership endpoint " + key)
    for origin, rows in observations.items():
        require(_sha(origin) and type(rows) is list and rows, "invalid ownership origin")
        if origin in g.events:
            require(rows == g.events[origin], "different ordered ownership occurrences")
            continue
        for index, edge in enumerate(rows):
            require(type(edge) is list and len(edge) == 3 and all(type(s) is str for s in edge),
                    "invalid ownership occurrence")
            relation, parent, child = edge
            require(parent in nodes and child in nodes and RELATIONS.get(relation) ==
                    (nodes[parent]["kind"], nodes[child]["kind"]), "missing endpoint or incorrect relation")
            if relation == "selected-image":
                require(origin == trace and runtime.get("schema") == 4, "unbound selected runtime image")
            elif origin == trace:
                require(nodes[parent]["kind"] in ("process", "staged"), "foreign runtime occurrence")
            else:
                require(not parent.startswith("artifact:runtime/") and not child.startswith("artifact:runtime/"),
                        "runtime occurrence in build evidence")
                require((relation == "image" and parent == root) if index == 0 else
                        nodes[parent]["kind"] == "artifact", "foreign ownership occurrence")
    if runtime is not None and "schema" in runtime:
        from inventory_runtime import replay
        # Reconstruct rather than trusting an asserted mapping in a re-pinned
        # graph. Build evidence is supplied by the external link report reader.
        before = Graph()
        measured = {key for key, node in nodes.items() if node["kind"] in ("process", "staged", "exit")
                    or key.startswith("artifact:runtime/")}
        before.nodes = {key: node for key, node in nodes.items() if key not in measured}
        before.events = {k: rows for k, rows in observations.items() if k != trace}
        historical = "registrationsWithoutMapping" in summary.get("runtimeObservation", {})
        observed = replay(before, runtime, policy, generation=rpc, images=runtime_images, historical=historical)
        require(encode(observed) == encode(summary.get("runtimeObservation")) and
                before.events[trace] == observations[trace] and before.nodes.keys() == nodes.keys() and
                all(encode(before.nodes[key]) == encode(nodes[key]) for key in measured),
                "different runtime projection")
    else:
        require("runtimeObservation" not in summary, "unbound runtime summary")
    _build_crossings(g, observations, policy["exclusions"])
    require(encode(graph["crossings"]) == encode(g.crossings), "different exclusion crossings")
    require(encode([summary[k] for k in ("nodes", "occurrences", "crossingEdges", "runtimeTracePinned")]) ==
            encode([len(nodes), sum(map(len, observations.values())), len(g.crossings), runtime is not None]),
            "wrong ownership counts or trace status")
    check_projection(policy, graph, summary, role_pin)
    return graph


def generation(policy, rpc, images, expected, role_pin=None, *, historical_inputs=False):
    """Derive stable nodes and ordered evidence. Caller authenticates the data first."""
    g, subject, files, root, identity = _ingest(policy, rpc, role_pin)
    _build(g, root, images, files, expected, historical_inputs=historical_inputs)
    _build_crossings(g, g.events, policy["exclusions"])
    trace = policy["runtimeTrace"]
    observed = {}
    if type(trace) is dict and "schema" in trace:
        from inventory_runtime import replay
        observed["runtimeObservation"] = replay(g, trace, policy, generation=rpc, images=images,
                                                historical=historical_inputs)
    elif trace is not None:
        require(type(trace) is dict and set(trace) == {"root", "events", "sha256"} and
                trace["root"] == rpc["root"], "foreign process trace")
        g.runtime(trace["events"], trace["sha256"])
        require(trace["events"][0]["content"] == policy["tools"]["executable"], "wrong process root")
    check_live(policy["sourceRoles"], g.events)
    raw = encode(dict(schema=1, subject=subject, nodes=g.nodes, observations=g.events,
                      crossings=g.crossings))
    summary = dict(sha256=digest(raw), generation=identity, nodes=len(g.nodes),
                   occurrences=sum(map(len, g.events.values())), crossingEdges=len(g.crossings),
                   runtimeTracePinned=trace is not None, **role_summary(policy["sourceRoles"], role_pin), **observed)
    return raw, summary
