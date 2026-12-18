"""Replay a pinned Win32 process observation (WG-7192).

The independent observer supplies the event stream. Job accounting is a
second process count. File creation order and an exhaustive launch-time
walk are different observations. Only an image handle establishes a load.
Neither a registered tool nor presence in the walk establishes execution.
"""
from pathlib import PureWindowsPath
import re

from inventory_audit import encode
from inventory_store import digest, require


def _fields(row, keys):
    require(type(row) is dict and set(row) == set(keys.split()), "invalid observation fields")


def _sha(value):
    return type(value) is str and re.fullmatch("[0-9a-f]{64}", value) is not None


def _components(parts):
    """Only ordinary Win32 components have an unambiguous replay spelling.

    A recorded string cannot tell us whether a short name denotes another
    entry. Refuse candidate DOS aliases even if a literal name was intended.
    """
    for part in parts:
        stem, _, suffix = part.partition(".")
        require(part and part[-1] not in ". " and not re.search(r'[\x00-\x1f<>:"/\\|?*]', part)
                and not PureWindowsPath(part).is_reserved()
                and not (len(stem) <= 8 and len(suffix) <= 3 and "." not in suffix
                         and re.fullmatch(r"[^ ]+~[0-9]+", stem)), "ambiguous observed path")


def _absolute(path):
    require(type(path) is str and path and "\0" not in path, "missing observed path")
    p = PureWindowsPath(path)
    require(p.is_absolute() and re.fullmatch("[A-Za-z]:", p.drive) and str(p) == path,
            "ambiguous observed path")
    _components(p.parts[1:])
    return p


def argument(value):
    return digest(encode(value))


def invocation(exe, db, repo, commit):
    return [str(exe), "--db", str(db), "ingest", str(repo), "--rev", commit, "--json"]


def _staged_paths(names):
    from inventory_ownership import _paths

    for name in names:
        _components(name.split("/"))
    _paths(names)


def _stage(event, temporary):
    stage = event["stage"]
    cwd = _absolute(event["cwd"])
    if stage is None:
        require(not cwd.is_relative_to(temporary), "missing private staging walk")
        return []
    _fields(stage, "created files")
    created, files = stage["created"], stage["files"]
    require(cwd.is_relative_to(temporary) and cwd != temporary and type(files) is dict and
            type(created) is list and all(type(s) is str for s in created) and
            sorted(created) == sorted(files) and all(_sha(h) for h in files.values()),
            "staging notifications and directory walk disagree")
    _staged_paths(created)
    return [(cwd / name, files[name]) for name in created]


def _refresh(current, cwd, files, index):
    """Invalidate earlier file bindings contradicted by this walk.

    A later walk can contradict a still-running parent's snapshot too. Keep
    the first sighting of each uninterrupted digest so that recreating the
    same bytes after an observed gap cannot revive an old mapping.
    """
    # Even an empty walk proves every ancestor of cwd is now a directory.
    for directory in cwd.parents:
        current.pop(directory, None)
    observed = dict(files)
    for path in tuple(current):
        if path.is_relative_to(cwd) and observed.get(path) != current[path][0]:
            del current[path]
    # Notifications enumerate surviving creations in insertion order. If
    # two files first seen together exchange order, the one displaced
    # behind its former successor cannot still be that original creation.
    # It may have been removed and recreated with byte-identical contents.
    latest = {}
    for rank, (path, sha) in enumerate(files):
        if path in current:
            _, first, position = current[path]
            if position > latest.get(first, -1):
                latest[first] = position
                continue
        current[path] = (sha, index, rank)


def recipes(table):
    """Independent staging specifications, keyed by executable SHA-256."""
    require(type(table) is dict, "invalid recipe table")
    for sha, rows in table.items():
        require(_sha(sha) and type(rows) is list and
                all(type(r) is list and len(r) == 2 and type(r[0]) is str and _sha(r[1]) for r in rows),
                "invalid staging recipe")
        _staged_paths([r[0] for r in rows])
    return table


def replay(g, trace, policy, *, generation=None):
    """Project only observed occurrences. Return open edges alongside the graph."""
    from inventory_ownership import Graph

    # A late error (including a job count mismatch) invalidates the entire
    # observation. Never leave its earlier launch or mapping edges behind.
    pending = Graph()
    pending.nodes.update(g.nodes)
    bound = type(trace) is dict and trace.get("schema") == 3
    _fields(trace, "schema root observer temporary db events accounting recipes sha256" +
            (" store" if bound else ""))
    if bound:
        store = trace["store"]
        _fields(store, "foundation snapshot rootContent")
        require(all(_sha(h) for h in store.values()) and store["foundation"] == policy["foundation"]
                and generation is not None and all(store[k] == generation[k] for k in ("snapshot", "rootContent")),
                "runtime store differs from the authenticated generation")
    pin = trace["sha256"]
    require(_sha(pin) and pin not in g.events, "invalid or repeated runtime observation")
    result = _project(pending, trace, policy)
    g.nodes.update(pending.nodes)
    g.events[pin] = pending.events[pin]
    return result


def _project(g, trace, policy):
    pin = trace["sha256"]
    require(type(trace["schema"]) is int and trace["schema"] in (2, 3) and
            trace["root"] == policy["root"] and
            digest(encode({k: v for k, v in trace.items() if k != "sha256"})) == pin,
            "stale, repeated or foreign runtime observation")
    observer = trace["observer"]
    _fields(observer, "module python psutil")
    require(all(_sha(v) for v in observer.values()) and
            observer["module"] == policy["checker"]["inventory_runtime_win.py"] and
            observer["python"] == policy["observers"]["python"], "unbound runtime observer")
    temporary, db = _absolute(trace["temporary"]), _absolute(trace["db"])
    # The observer creates these siblings under one fresh output directory.
    # The DB is pinned by the root argv. An unrelated TEMP would let a
    # private launch masquerade as an external one with no required walk.
    require(db.name == "store.db" and db.parent.name and
            str(db.parent / "temp") == str(temporary) and
            not db.parent.is_relative_to(_absolute(policy["repositoryPath"])),
            "invalid private runtime layout")
    plans = recipes(trace["recipes"])
    matches = {}
    for name, node in g.nodes.items():
        if node["kind"] == "source":
            matches.setdefault(node["sha256"], []).append(name)
    events = trace["events"]
    require(type(events) is list and events, "missing debug events")
    live, processes, stages, exits, loaded = {}, {}, {}, {}, set()
    current = {}
    seen, starts, unchecked = set(), set(), []
    count = 0
    for index, row in enumerate(events):
        require(type(row) is dict and type(row.get("index")) is int and row["index"] == index
                and type(row.get("pid")) is int and 0 < row["pid"] < 2**32,
                "missing or invalid runtime occurrence")
        op, pid = row.get("operation"), row["pid"]
        require(op in ("start", "load", "exit"), "unknown runtime event")
        if op != "exit":
            require(_sha(row.get("sha256")), "invalid runtime image digest")
        if op == "start":
            _fields(row, "index operation pid parent path sha256 argv cwd environment stage")
            parent, args = row["parent"], row["argv"]
            require(pid not in live and type(parent) is int and
                    (parent == -1 if index == 0 else parent in live.values()),
                    "invalid process ancestry")
            require(type(args) is list and args and all(_sha(x) for x in args)
                    and _sha(row["environment"]), "missing launch context")
            if not index:
                require(row["sha256"] == policy["tools"]["executable"] and
                        args == list(map(argument, invocation(row["path"], db,
                                                              policy["repositoryPath"], policy["commit"]))),
                        "wrong runtime subject or ingest arguments")
            live[pid] = index
            starts.add(row["sha256"])
            process = g.node("process", f"{pin}/{index}", digest(encode(row)), start=row)
            processes[index] = process
            if index:
                g.append(pin, "launch", processes[parent], process)
            staged = dict(stages[parent]) if index else {}
            files = _stage(row, temporary)
            if row["sha256"] in plans:
                actual = [[p.relative_to(row["cwd"]).as_posix(), h] for p, h in files]
                require(row["stage"] is not None and actual == plans[row["sha256"]],
                        "changed staging order or payload")
            elif files:
                unchecked.append(index)
            if row["stage"] is not None:
                _refresh(current, PureWindowsPath(row["cwd"]), files, index)
            for i, (path, sha) in enumerate(files):
                key = g.node("staged", f"{pin}/{index}/{i}", sha, path=str(path))
                g.append(pin, "present-at-start", process, key)
                # The observed argument names the staged path. This alone
                # does not imply the interpreter opened it.
                rel = path.relative_to(row["cwd"])
                spellings = {argument(s) for s in (str(path), path.as_posix(), str(rel), rel.as_posix())}
                for value in args:
                    if value in spellings:
                        g.append(pin, "named-in-argv", process, key)
                for source in sorted(matches.get(sha, ())):
                    g.append(pin, "same-sha256", key, source)
                staged[path] = (current[path], key)
            stages[index] = staged
        else:
            require(pid in live, "orphan or post-exit runtime event")
            process = processes[live[pid]]
            staged = stages[live[pid]]
            if op == "exit":
                _fields(row, "index operation pid code")
                require(type(row["code"]) is int and 0 <= row["code"] < 2**32, "invalid exit status")
                exits[live.pop(pid)] = row["code"]
                end = g.node("exit", f"{pin}/{index}", digest(encode(row)), status=row["code"])
                g.append(pin, "exited", process, end)
                continue
            _fields(row, "index operation pid path sha256")
            count += 1
        path, sha = _absolute(row["path"]), row["sha256"]
        require(path.name, "missing runtime image name")
        if not index and "subjectDirectory" in policy["observers"]:
            require(path.name == "noema.exe" and
                    digest(encode(str(path.parent))) == policy["observers"]["subjectDirectory"],
                    "runtime executable outside authorized subject directory")
        target = g.node("artifact", f"runtime/{pin}/{index}", sha, path=str(path))
        seen.add(sha)
        g.append(pin, "runs" if op == "start" else "load", process, target)
        if path in staged:
            binding, key = staged[path]
            require(current.get(path) == binding, "stale staging observation for mapped image")
            require(binding[0] == sha, "loaded bytes differ from staged bytes")
            g.append(pin, "mapped", process, key)
            loaded.add(key)
        else:
            require(not path.is_relative_to(temporary), "private image without staging observation")
            require(all(p.name.casefold() != path.name.casefold() for p in staged),
                    "shadowed staged image")
    accounting = trace["accounting"]
    _fields(accounting, "total active")
    require(not live and encode(accounting) == encode(dict(total=len(processes), active=0))
            and 0 in exits, "unfinished or missing descendant process")
    if trace["schema"] == 3:
        require(exits[0] == 0, "runtime ingest failed")
    # A mapping does not prove a non-image file was read. Preserve each
    # occurrence even if two staged files hashed to identical content.
    present = {key for table in stages.values() for _, key in table.values()}
    return dict(processes=len(processes), loads=count, staged=len(present), mapped=len(loaded),
                failures={str(i): code for i, code in exits.items() if code},
                uncheckedRecipes=unchecked, unobservedRecipes=sorted(plans.keys() - starts),
                registrationsWithoutMapping=[i for i, sha in enumerate(policy["toolHashes"]) if sha not in seen],
                unobservedReads=sorted(present - loaded),
                unobserved=["non-image file reads and generated payload derivations",
                            "worker requests, warm reuse, skipped and fallback decisions",
                            "external toolchain walks and launches outside the observed job"],
                complete=False)
