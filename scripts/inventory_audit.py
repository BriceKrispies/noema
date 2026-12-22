"""Authenticate the fixed Git inventory, stored census and reader traces independently."""
from collections import Counter
import hashlib
import json
import re
import subprocess

from inventory_regions import template_writer
from inventory_store import Reader, digest, encode, fields_of, require, source_id, string

LEVELS = ("bytes", "syntax", "semantics", "meaning")
REGULAR_MODES = ("100644", "100755")


def parse(data):
    def unique(items):
        obj = dict(items)
        require(len(items) == len(obj), "duplicate JSON member")
        return obj
    return json.loads(data, object_pairs_hook=unique)


def git_sources(repo, commit, exclusions):
    require(re.fullmatch("[0-9a-f]{40}", commit), "expected a full pinned commit")
    git = ["git", "--no-replace-objects", "-C", repo]
    tree = subprocess.check_output(git + ["rev-parse", commit + "^{tree}"]).decode().strip()
    listing = subprocess.check_output(git + ["ls-tree", "-rz", commit])
    files, counts = {}, Counter()
    require(len(set(exclusions)) == len(exclusions) and all(
        re.fullmatch(r"[^./\\][^/\\]*/", d) for d in exclusions), "pin distinct root directories")
    for item in listing.rstrip(b"\0").split(b"\0"):
        head, path = item.decode().split("\t", 1)
        mode, kind, oid = head.split()
        skip = next((d for d in exclusions if path.startswith(d)), None)
        if skip:
            counts[skip] += 1
            continue
        require(kind == "blob" and path not in files, "invalid Git entry " + path)
        files[path] = mode, oid
    require(files, "empty inventory")
    blobs = {}
    with subprocess.Popen(git + ["cat-file", "--batch"], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        for _, oid in files.values():
            if oid in blobs:
                continue
            proc.stdin.write(oid.encode() + b"\n")
            proc.stdin.flush()
            found, kind, size = proc.stdout.readline().decode().split()
            data = proc.stdout.read(int(size))
            require(found == oid and kind == "blob" and proc.stdout.read(1) == b"\n" and
                    hashlib.sha1(b"blob " + size.encode() + b"\0" + data).hexdigest() == oid,
                    "Git blob mismatch")
            blobs[oid] = data
        proc.stdin.close()
        require(proc.wait() == 0, "Git blob reader failed")
    sources = {p: blobs[oid] for p, (_, oid) in files.items()}
    rules = sources.get(".noemaignore", b"").decode().splitlines()
    require(sorted(rules) == sorted(exclusions), "ignore policy differs from independent pin")
    return tree, files, sources, dict(counts)


def check_read(read, regular, walks):
    ty, tag, values = read
    require(ty == "ingest.Read" and tag in (0, 1), "invalid input trace")
    a, b, c = values
    if tag == 0:
        require(regular.get(a, ("", "")) == (b, c), "different Git trace input")
        return dict(kind="blob", path=a, mode=b, gitBlob=c)
    require(b == "**", "unknown walk filter")
    if a not in walks:
        walks[a] = digest("".join(sorted(f"{p}\t{m}\n" for p, (m, _) in regular.items()
                                         if p.startswith(a))).encode())
    require(c == walks[a], "directory trace mismatch")
    return dict(kind="walk", prefix=a, filter=b, digest=c)


def check_steps(ids, get, steps, tool_sha, files):
    by_path, walks = {}, {}
    regular = {p: v for p, v in files.items() if v[0] in REGULAR_MODES}
    last = ("", "")
    for key in steps:
        name, tool, path, mode, blob, reads, outputs, level, reason = Reader(get(key)).value("ingest.Step")
        require(last < (path, name) and tool == tool_sha and files[path] == (mode, blob)
                and level in LEVELS, "wrong, duplicate or unordered reader")
        last = path, name
        identity = digest("\0".join((name, tool, path, mode, blob)).encode())
        trace = "".join(("w" if i else "b") + "\0" + "\0".join(v) + "\n" for _, i, v in reads)
        require(key == "ingest.step:" + identity + ":" + digest(trace.encode()), "incorrect step key")
        actual_reads = [check_read(read, regular, walks) for read in reads]
        out = []
        for obj in outputs:
            target, cid = fields_of(obj, "ingest.Out")
            require(ids[target] == cid, "stale step output")
            out.append(dict(id=target, content=cid))
        by_path.setdefault(path, []).append(dict(id=key, content=ids[key], plugin=name, level=level,
                                                   reason=reason, reads=actual_reads, outputs=out))
    return by_path


def verified_result(response):
    require(type(response) is dict and set(response) == {"id", "jsonrpc", "result"} and
            response["jsonrpc"] == "2.0" and encode(response["id"]) == b"1" and
            type(response["result"]) is dict, "invalid verification envelope")
    return response["result"]


def active_writer(steps, writer):
    # This auditor accepts only a fresh two-revision store. Post-ingest
    # reconstruction requires its own evidence and a different history.
    return type(writer) is str and writer != "independent" and any(
        s["plugin"] == writer and s["level"] != "bytes" and s["outputs"] for s in steps)


def fixture_writer(step, path, sources, get):
    """Match the traced sibling to both stored identities, even for empty fixtures.

    check_steps has authenticated each read and output. The native writer
    remains responsible for replaying the program, its schema and row layout.
    """
    require(path.lower().endswith(".expected") and step["level"] == "syntax", "wrong fixture route")
    sibling = path[:-len(".expected")] + ".dl"
    read, = step["reads"]
    require(read["kind"] == "blob" and read["path"] == sibling and read["gitBlob"] and sibling in sources,
            "wrong fixture read")
    sha = digest(sources[sibling])
    key = f"datalog.fixture:{digest(sources[path])}:{path}"
    companion = "datalog.fixture.companion:" + sibling
    ty = "datalog.fixture.Companion"
    outputs = [o["id"] for o in step["outputs"]]
    require(all(outputs.count(k) == 1 for k in (key, companion, ty, "datalog.program:" + sha)),
            "incomplete fixture outputs")
    require(get(ty) == b"\0\0\1" + string("RuleSource") + b"\2\2\2" and
            Reader(get(companion)).value(ty) == [sibling, sha], "wrong typed fixture companion")
    file, rule_sha, table = Reader(get(key)).value("datalog.fixture.Binding")
    heads, rows = fields_of(table, "datalog.fixture.Table")
    require((file, rule_sha) == (sibling, sha) and type(heads) is list and type(rows) is list,
            "wrong fixture binding")
    return key


def authenticate(report, *, repo, commit, tree, files, sources, exclusions, tool_hashes, ids, get):
    """Cross-check every RPC claim that can affect census membership or stored evidence.

    Exact writer results are operational measurements, never proof certificates.
    """
    require(tool_hashes and all(h == "absent" or re.fullmatch("[0-9a-f]{64}", h) for h in tool_hashes)
            and tool_hashes[0] != "absent", "invalid tool pins")
    sha = tool_hashes[0] if len(tool_hashes) == 1 else digest("\n".join(tool_hashes).encode())
    root = f"ingest.root:{repo}:{tree}:{sha}"
    tool = "ingest.tool:" + sha
    require(Reader(get("ingest.head:" + repo)).value("ingest.Head") == [root], "wrong ingest head")
    owner, path, key, census, worker, steps = Reader(get(root)).value("ingest.Root")
    require((owner, path, key, worker) == (repo, "", tree, tool), "different root")
    require(census == f"census:{repo}:{ids[census]}", "different census")
    exe, lean = Reader(get(tool)).value("ingest.Tool")
    require(exe == sha, "wrong tool")
    who, which, rows = Reader(get(census)).census()
    require((who, which) == (repo, tree) and len(rows) == len(files) > 0 and
            {p for p, *_ in rows} == set(files), "census membership differs from Git")
    by_path = check_steps(ids, get, steps, sha, files)
    expected = dict(repo=repo, gitCommit=commit, commit=commit, tree=tree, root=root, rootContent=ids[root],
                    tool=tool, toolHashes=tool_hashes, leanVersion=lean, toolContent=ids[tool], census=census,
                    censusContent=ids[census], depth="meaning", files=len(files), requiredFiles=len(files),
                    exclusions=sorted(exclusions), problems=[])
    levels, exact, unmet = dict.fromkeys(LEVELS, 0), 0, []
    for (path, source, level, reason), row in zip(rows, report["entries"], strict=True):
        mode, oid = files[path]
        sid, cid = source_id(repo, path, mode, oid, sources[path])
        require(source == sid and ids[sid] == cid and level in levels, "invalid source or level " + path)
        steps = by_path.get(path, [])
        writer = row["writer"]
        if path.lower().endswith(".in"):
            if level != "bytes" or writer is not None or any(s["outputs"] for s in steps):
                require(level == "syntax" and writer == "elaborator:syntax" and len(steps) == 1,
                        "ambiguous template claim")
                template_writer(steps[0], path, sources[path], get)
        else:
            require(not any(o["id"].startswith("syn.template:") for s in steps for o in s["outputs"]),
                    "template binding on direct source")
        if writer is not None:
            require(active_writer(steps, writer), "unknown or inactive writer")
            if writer == "elaborator:datalog-fixture":
                fixture_writer(next(s for s in steps if s["plugin"] == writer), path, sources, get)
            exact += 1
            if level == "bytes":
                level = "syntax"
                reason += "; verified exact writer from stored source model"
        levels[level] += 1
        measured = dict(path=path, level=level, reason=reason, exactWrite=writer is not None)
        if level != "meaning" or writer is None:
            unmet.append(measured)
        full = dict(measured, mode=mode, gitBlob=oid, source=sid, sourceContent=cid,
                    sha256=digest(sources[path]), writer=writer, steps=steps)
        require(encode(row) == encode(full), "report disagrees with authenticated object for " + path)
    # git_sources accepts only blobs. A reported submodule would add an
    # unauthenticated root to this inventory, even if its files looked valid.
    expected.update(exactWrites=exact, levels=levels, belowDepth=unmet, ok=not unmet, submodules=[])
    require(set(report) == set(expected) | {"entries", "snapshot", "revision"}, "unexpected report fields")
    for key, val in expected.items():
        require(encode(report[key]) == encode(val), "different inventory " + key)
    return by_path
