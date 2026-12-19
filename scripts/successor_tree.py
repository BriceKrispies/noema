"""Make a build input tree from a pinned Noema source census (WG-7179).

stage reads a fresh ingest, verifies it against the base Git pin, and submits
only the proposed delta plus a bytes-only census to a *copy* via txn.commit.
Git supplies proposed edits and an independent check, never a missing input.
For --insert paths require the original exact writer via checkout.print,
then apply a single insertion to its output. Other --change paths are whole
file edits. emit needs only the child store and a separately pinned receipt.
Use trusted local inputs and a private destination. The census alone confers
neither proof authorization nor semantic coverage of the new generation.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

from inventory_audit import git_sources, REGULAR_MODES
from inventory_store import (Reader, digest, encode, nat, require, snapshot_hash,
                             snapshot_view, source_id, string)


def safe(path):
    for part in path.split("/"):
        require(part and part == part.rstrip(". ") and
                not re.search(r'[\\:<>"|?*\x00-\x1f]', part) and
                part.casefold() != ".git" and not re.fullmatch(
                    r"(?i)(?:aux|prn|con|nul|com[0-9¹²³]|lpt[0-9¹²³])(?:\..*)?", part),
                "unsafe source path " + path)


def check_paths(names):
    paths, directories = set(), {}
    for path in names:
        safe(path)
        parts = path.split("/")
        for i in range(1, len(parts)):
            parent = "/".join(parts[:i])
            key = parent.casefold()
            require(key not in paths and directories.setdefault(key, parent) == parent,
                    "path collision " + path)
        require(path.casefold() not in paths and path.casefold() not in directories,
                "path collision " + path)
        paths.add(path.casefold())


def read_tree(get, repo, tree, census):
    owner, key, entries = Reader(get(census)).census()
    require((owner, key) == (repo, tree) and entries, "wrong or empty census")
    check_paths(row[0] for row in entries)
    files = {}
    for path, source, _, _ in entries:
        r = Reader(get(source))
        require(r.number() == 15, "expected source")
        who, name, mode, blob, sha = (r.text() for _ in range(5))
        n = r.number()
        data = re.sub(rb"[\x80-\xff]\x01", lambda m: m[0][:1], r.raw[r.pos:])
        git_id = hashlib.sha1(b"blob %d\0" % n + data).hexdigest()
        require(mode in REGULAR_MODES and n == len(data) and
                (who, name, blob, sha) == (repo, path, git_id, digest(data)) and
                source_id(repo, path, mode, blob, data) == (source, digest(r.raw)),
                "invalid source " + path)
        files[path] = (mode, blob, data)
    return files


def manifest(files):
    return digest(encode(sorted((path, mode, blob, digest(data))
                                for path, (mode, blob, data) in files.items())))


def insert(original, proposal):
    """Derive a single insertion and apply it to the authenticated parent bytes."""
    n = len(proposal) - len(original)
    i = next((i for i, (x, y) in enumerate(zip(original, proposal)) if x != y), len(original))
    require(n > 0 and proposal[i + n:] == original[i:], "expected a single insertion")
    return original[:i] + proposal[i:i + n] + original[i:]


def render(a, ids, get, root, steps, files, tree):
    """Reconstruct insertion targets through the original generation's exact writers."""
    require(a.plan and a.writer, "insertions require --plan and --writer")
    plan = json.loads(a.plan.read_bytes())["result"]
    require(plan["root"] == root and plan["gitCommit"] == a.base, "wrong ingest plan")
    selected = {}
    for step in steps:
        writer, _, path, mode, blob, _, _, _, _ = Reader(get(step)).value("ingest.Step")
        if writer == a.writer and path in a.insert:
            require(path not in selected and files[path][:2] == (mode, blob), "ambiguous writer input")
            selected[path] = dict(path=path, mode=mode, gitBlob=blob, sha256=digest(files[path][2]),
                                  writer=writer, step=step)
    require(sorted(selected) == sorted(a.insert), "missing writer step")
    raw = encode(dict(snapshot=a.snapshot, root=root, rootContent=ids[root],
                      toolHashes=plan["toolHashes"], entries=list(selected.values())))
    with tempfile.TemporaryDirectory() as tmp:
        selection, dest = Path(tmp) / "selection.json", Path(tmp) / "output"
        selection.write_bytes(raw)
        subprocess.run([a.exe.resolve(), "--db", a.db.resolve(), "checkout", tree, dest,
                        "--selection", selection, "--selection-sha256", digest(raw)],
                       stdout=subprocess.PIPE, check=True)
        bodies = {path: (dest / path).read_bytes() for path in selected}
        require(all(data == files[p][2] for p, data in bodies.items()), "writer differs from parent")
    return bodies, digest(raw)


def stage(a):
    base_tree, base, _, _ = git_sources(a.git, a.base, a.exclude)
    tree, target, edits, _ = git_sources(a.git, a.target, a.exclude)
    check_paths(target)
    changed = sorted(p for p in base.keys() | target.keys() if base.get(p) != target.get(p))
    require(changed and changed == sorted(a.change), "unexpected change set " + repr(changed))
    require(set(a.insert) <= set(changed) & base.keys() & target.keys(), "invalid insertion paths")
    with snapshot_view(a.db, 2, a.snapshot, a.foundation, copy_to=a.child) as (ids, get, _):
        root, = Reader(get("ingest.head:" + a.repo)).value("ingest.Head")
        owner, prefix, key, census, tool, steps = Reader(get(root)).value("ingest.Root")
        require((owner, prefix, key) == (a.repo, "", base_tree) and
                root == f"ingest.root:{owner}:{key}:{tool.removeprefix('ingest.tool:')}" and
                census == f"census:{owner}:{ids[census]}", "wrong origin")
        files = read_tree(get, owner, key, census)
        require({p: row[:2] for p, row in files.items()} == base, "base tree mismatch")
        rendered, selection = render(a, ids, get, root, steps, files, key) if a.insert else ({}, None)
    ops, expected, rows = [], dict(ids), []
    for path, (mode, blob) in sorted(target.items()):
        require(mode in REGULAR_MODES, "unsupported source mode")
        if path in changed:
            data = insert(rendered[path], edits[path]) if path in a.insert else edits[path]
            sid, cid = source_id(owner, path, mode, blob, data)
            require(sid not in expected, "source already bound")
            expected[sid] = cid
            obj = dict(repo=owner, path=path, mode=mode, gitBlob=blob, sha256=digest(data), hex=data.hex())
            ops.append({"put": [sid, {"source": obj}]})
        else:
            sid, cid = source_id(owner, path, mode, blob, files[path][2])
            require(ids[sid] == cid, "inherited source mismatch")
        rows.append(dict(path=path, source=sid, level="bytes", reason="source snapshot"))
    raw = b"\x10" + string(owner) + string(tree) + nat(len(rows)) + b"".join(
        string(field) for row in rows for field in row.values())
    key = f"census:{owner}:{digest(raw)}"
    require(key not in ids, "census already bound")
    expected[key] = digest(raw)
    ops.append({"put": [key, {"census": dict(repo=owner, tree=tree, entries=rows)}]})
    request = dict(jsonrpc="2.0", id=1, method="txn.commit",
                   params=dict(base=2, message="Stage source snapshot " + tree, ops=ops))
    result = subprocess.run([a.exe.resolve(), "--db", a.child.resolve(), "rpc"],
                            input=json.dumps(request, separators=(",", ":")).encode() + b"\n",
                            stdout=subprocess.PIPE, check=True)
    response = json.loads(result.stdout)
    require(response.get("id") == 1 and response.get("result", {}).get("committed") is True,
            "store refused edit " + str(response)[:500])
    rev = response["result"]
    pin = snapshot_hash(sorted(expected.items()))
    require(rev["rev"] == 3 and rev["revision"]["snapshot"] == pin, "unexpected transaction")
    return dict(repo=owner, base=a.base, root=root, parent=a.snapshot, foundation=a.foundation,
                commit=a.target, tree=tree, census=key, snapshot=pin, revision=3,
                files=len(target), changed=changed, inserted=a.insert, selectionSha256=selection,
                writer=a.writer if a.insert else None, manifest=manifest(
                    {p: (*row, edits[p]) for p, row in target.items()}))


def emit(a):
    raw = a.receipt.read_bytes()
    require(digest(raw) == a.sha256, "wrong receipt digest")
    r = json.loads(raw)
    require(r["revision"] == 3 and isinstance(r["parent"], str) and
            re.fullmatch("[0-9a-f]{64}", r["parent"]), "invalid successor revision or parent")
    with snapshot_view(a.db, r["revision"], r["snapshot"], r["foundation"],
                       parent_pin=r["parent"]) as (ids, get, _):
        require(r["census"] == "census:" + r["repo"] + ":" + ids[r["census"]], "wrong census")
        files = read_tree(get, r["repo"], r["tree"], r["census"])
        require(len(files) == r["files"] and manifest(files) == r["manifest"], "wrong output manifest")
    a.out.mkdir()
    for path, (mode, _, data) in files.items():
        dest = a.out / path
        dest.parent.mkdir(parents=True, exist_ok=True)
        with dest.open("xb") as f:
            f.write(data)
        if os.name != "nt":
            dest.chmod(int(mode, 8) & 0o777)
        require(dest.read_bytes() == data, "different output " + path)
    return dict(files=len(files), manifest=r["manifest"], unixModes=os.name != "nt")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    s, e = sub.add_parser("stage"), sub.add_parser("emit")
    for p in (s, e):
        p.add_argument("--db", type=Path, required=True)
        p.add_argument("--receipt", type=Path, required=True)
    for name in ("exe", "git", "child"):
        s.add_argument("--" + name, type=Path, required=True)
    for name in ("repo", "base", "target", "snapshot", "foundation"):
        s.add_argument("--" + name, required=True)
    s.add_argument("--change", action="append", required=True)
    s.add_argument("--insert", action="append", default=[], help="require a single insertion at this path")
    s.add_argument("--plan", type=Path, help="original ingest.plan JSON-RPC reply for insertion targets")
    s.add_argument("--writer", help="exact step writer to regenerate all insertion targets")
    s.add_argument("--exclude", action="append", default=[])
    e.add_argument("--sha256", required=True)
    e.add_argument("--out", type=Path, required=True)
    a = parser.parse_args()
    if a.action == "stage":
        raw = encode(stage(a)) + b"\n"
        with a.receipt.open("xb") as f:
            f.write(raw)
        print(digest(raw))
    else:
        print(json.dumps(emit(a)))


if __name__ == "__main__":
    main()
