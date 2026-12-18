"""Versioned, occurrence-preserving observations for a pinned generation.

The graph is a deterministic projection of authenticated inputs. Edge identity
is (origin, ordinal), including when two adjacent reads have equal endpoints.
Registrations, compiler inputs and archive offers are not executions. Role
assertions must come from a separately pinned, exhaustive source manifest.
Without it we still report observations, but cannot certify a release scope.
"""
from collections import Counter
from pathlib import Path, PureWindowsPath
import re
import unicodedata

from inventory_audit import REGULAR_MODES, encode
from inventory_link_ownership import append_selection
from inventory_store import digest, require


ROLES = {"authored", "generated", "vendored", "tool", "contract", "oracle", "fixture", "catalog-only"}
RELATIONS = {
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


def check_roles(roles, files, sources):
    if roles is None:
        return
    require(type(roles) is dict and roles.keys() == files.keys(), "incomplete source role manifest")
    for path, record in roles.items():
        require(type(record) is dict and set(record) == {"mode", "sha256", "roles", "basis"} and
                files[path][0] == record["mode"] and digest(sources[path]) == record["sha256"],
                "stale source role " + path)
        labels = record["roles"]
        require(type(labels) is list and labels and all(type(k) is str and k in ROLES for k in labels)
                and labels == sorted(set(labels)) and type(record["basis"]) is str and record["basis"].strip(),
                "unknown or duplicate source role " + path)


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
    missing = set()
    for row in rpc["entries"]:
        for step in row["steps"]:
            origin = step["content"]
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
                        missing.add(path)
                        target = g.node("absent", path, digest(encode(["blob", path, "", ""])))
                        g.append(origin, "miss", reader, target)
                        for rule in excluded:
                            if path == rule or (rule.endswith("/") and path.startswith(rule)):
                                g.crossings.append([origin, len(g.events[origin]) - 1, rule])
                else:
                    require(read["kind"] == "walk" and read["filter"] == "**", "unknown read")
                    prefix = read["prefix"]
                    if prefix:
                        _path(prefix.removesuffix("/"))
                    directory = g.node("directory", "**/" + prefix, read["digest"], prefix=prefix)
                    g.append(origin, "walk", reader, directory)
                    for exclusion in excluded:
                        if prefix.startswith(exclusion) or exclusion.startswith(prefix):
                            g.crossings.append([origin, len(g.events[origin]) - 1, exclusion])
            for output in step["outputs"]:
                target = g.node("object", output["id"], output["content"])
                g.append(origin, "output", reader, target)
    if missing:
        _paths((row["path"] for row in rpc["entries"]), probes=sorted(missing))


def _build(g, root, images, files, expected):
    owners = {record["module"]: path for path, record in expected.items() if record["module"]}
    for label, image in sorted(images.items()):
        origin = digest(encode([label, image]))
        rows = image["artifactHashes"]
        _paths(rows)
        for path, row in rows.items():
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
                classification = g.nodes["source:" + owner]["classification"]
                require(not classification or "catalog-only" not in classification["roles"],
                        "linked module classified as catalog-only")
                g.append(origin, "compiled-from", "artifact:" + c, "source:" + owner)
                for kind, _, data in expected[owner]["compilerInputs"]:
                    if kind == "Input":
                        g.append(origin, "embedded", "artifact:" + c, "source:" + data[0])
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


def generation(policy, rpc, images, expected):
    """Derive stable nodes and ordered evidence. Caller authenticates the data first."""
    require(policy["root"] == rpc["root"] and rpc["toolHashes"] == policy["toolHashes"]
            and policy["tools"]["executable"] == rpc["toolHashes"][0], "generation tool or root mismatch")
    entries = rpc["entries"]
    files = {row["path"]: row for row in entries}
    require(len(entries) == len(files) == policy["files"] > 0, "wrong generation membership")
    _paths(files)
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
    roles = policy["sourceRoles"]
    for path, row in files.items():
        require(not any(path.startswith(p) for p in policy["exclusions"]), "excluded source in generation")
        require(row["mode"] in (*REGULAR_MODES, "120000"), "invalid Git blob mode")
        g.node("source", path, row["sourceContent"], mode=row["mode"], gitBlob=row["gitBlob"],
               source=row["source"], sha256=row["sha256"], classification=roles[path] if roles else None)
    _readers(g, rpc, tool, policy["exclusions"])
    _build(g, root, images, files, expected)
    trace = policy["runtimeTrace"]
    observed = {}
    if type(trace) is dict and "schema" in trace:
        from inventory_runtime import replay
        observed["runtimeObservation"] = replay(g, trace, policy)
    elif trace is not None:
        require(type(trace) is dict and set(trace) == {"root", "events", "sha256"} and
                trace["root"] == rpc["root"], "foreign process trace")
        g.runtime(trace["events"], trace["sha256"])
        require(trace["events"][0]["content"] == policy["tools"]["executable"], "wrong process root")
    raw = encode(dict(schema=1, subject=subject, nodes=g.nodes, observations=g.events,
                      crossings=g.crossings))
    summary = dict(sha256=digest(raw), generation=identity, nodes=len(g.nodes),
                   occurrences=sum(map(len, g.events.values())), crossingEdges=len(g.crossings),
                   runtimeTracePinned=trace is not None, classified=len(roles or {}),
                   roles=dict(Counter(r for x in (roles or {}).values() for r in x["roles"])), **observed)
    return raw, summary
