"""Coordinator controls for the rendered-only bare ingest bridge (WG-7198)."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from unittest.mock import patch

import rendered_root as bridge


HERE = Path(__file__).resolve().parent
EXE = HERE.parent / ".lake/build/bin" / ("noema.exe" if os.name == "nt" else "noema")


def run(*args, data=None):
    result = subprocess.run(args, input=data, capture_output=True)
    if result.returncode:
        raise AssertionError((args, result.returncode, result.stderr[-1000:]))
    return result.stdout


def sha(data):
    return hashlib.sha256(data).hexdigest()


def encode(doc):
    return json.dumps(doc, ensure_ascii=False).encode()


def refused(reason, action, *args, **kwargs):
    try:
        action(*args, **kwargs)
    except ValueError as exc:
        assert reason in str(exc), exc
    else:
        raise AssertionError("expected refusal: " + reason)


def check(work):
    # Git supplies an independent object-name and ordering oracle. The excluded
    # directory's object is deliberately missing, even from the predecessor.
    original = work / "predecessor" / "fixture"
    run("git", "init", "-q", "--bare", "--template=", original)
    git = ["git", "--git-dir", original, "-c", "user.name=Fixture", "-c", "user.email=f@example.invalid",
           "-c", "commit.gpgsign=false"]

    def tree(*entries):
        return run(*git, "mktree", "--missing", "-z", data=b"".join(
            f"{mode} {kind} {oid}\t{path}\0".encode() for path, mode, kind, oid in entries)).decode().strip()

    sources = {".noemaignore": b"# explicit exclusion\r\n/docs/\r\n/#cache/\r\n/!draft.txt\r\n", "a.txt": b"text\r\n",
               "a/dep.txt": "π\n".encode(), "run.txt": b"entry\n"}
    blobs = {p: run(*git, "hash-object", "-w", "--stdin", data=raw).decode().strip()
             for p, raw in sources.items()}
    modes = {p: "100755" if p == "run.txt" else "100644" for p in sources}
    selected = [(p, modes[p], "blob", blobs[p]) for p in sources if "/" not in p]
    selected.append(("a", "040000", "tree", tree(("dep.txt", "100644", "blob", blobs["a/dep.txt"]))))
    projected = tree(*selected)
    omitted_tree = "d" * 40
    old = tree(*selected, ("docs", "040000", "tree", omitted_tree))
    commit = run(*git, "commit-tree", old, "-m", "Predecessor").decode().strip()
    run(*git, "update-ref", "HEAD", commit)
    cmd = [EXE, "--db", work / "old.db"]
    assert json.loads(run(*cmd, "ingest", original))["tree"] == old
    inv = json.loads(run(*cmd, "ingest", original, "--verify", "--inventory"))
    doc = {k: inv[k] for k in ("snapshot", "root", "rootContent", "toolHashes")}
    rows = []
    for entry in inv["entries"]:
        row = {k: entry[k] for k in ("path", "mode", "gitBlob", "sha256", "writer")}
        row["step"] = next((s["id"] for s in entry["steps"] if s["plugin"] == entry["writer"]), None)
        p = row["path"]
        assert (row["mode"], row["gitBlob"], row["sha256"]) == (modes[p], blobs[p], sha(sources[p]))
        rows.append(row)
    assert {r["path"] for r in rows} == sources.keys()
    selection = encode(dict(doc, entries=rows))

    def included(names):
        return sha(b"".join(f"{p}\0{modes[p]}\0{sha(sources[p])}\n".encode() for p in sorted(names)))

    assert inv["exclusions"] == ["!draft.txt", "#cache/", "docs/"]
    policy = dict(repo="fixture", tree=old, scope="census", selectionSha256=sha(selection),
                  includedSha256=included(sources), exclusions=inv["exclusions"],
                  frontier=[dict(path="docs", mode="040000", oid=omitted_tree)])
    raw = encode(policy)
    inputs = raw, sha(raw), selection
    report = bridge.plan(*inputs)[0]
    assert report["projectedTree"] == projected != old and report["excluded"] == ["docs"]
    assert not report["sameGitTree"] and report["scope"] == "census" and not report["omitted"]
    refused("digest", bridge.plan, raw, "0" * 64, selection)
    refused("digest", bridge.plan, raw, sha(raw), selection + b" ")
    dup = b'{"repo":"fixture",' + raw[1:]
    refused("duplicate JSON", bridge.plan, dup, sha(dup), selection)
    for pair in [("src/a", "Src/b"), ("a", "A/b"), ("ß", "ss"), ("Å/x", "A\u030a/y"),
                 ("ss\u0301.txt", "ß\u0341.txt"), ("x", "x"), ("ß\u0301.txt", "sś.txt"),
                 ("ß\u0301/a", "sś/b"), ("sś/b", "ß\u0301")]:
        refused("path", bridge.layout, [(p, ("100644", blobs["a.txt"])) for p in pair])
    distinct = ["a/ß\u0301.txt", "b/sś.txt"]
    kept = bridge.layout([(p, ("100644", blobs["a.txt"])) for p in distinct])
    assert list(kept["a"]) == ["ß\u0301.txt"] and list(kept["b"]) == ["sś.txt"]
    for bad in ("../x", ".GIT/objects", "x/GIT~1", "AUX.txt", "x:stream", "a.",
                ".g\u200cit/objects", "nested/\ufeff.GiT\u202c", "src/.gi\u206ft/config"):
        refused("unsafe", bridge.components, bad)
    assert bridge.components("src/.g\u200citkeep") == ["src", ".g\u200citkeep"]
    # Test both ends of every ignored range and adjacent assigned
    # characters. Ordinary names must retain their exact spelling.
    for n in (*range(0x200C, 0x2010), *range(0x202A, 0x202F), *range(0x206A, 0x2070), 0xFEFF):
        for i in range(5):
            alias = ".GiT"[:i] + chr(n) + ".GiT"[i:]
            refused("unsafe", bridge.components, "src/" + alias)
            assert bridge.components("src/" + alias + "keep") == ["src", alias + "keep"]
    for n in (0x200B, 0x2010, 0x2029, 0x202F, 0x2069, 0x2070):
        ordinary = ".g" + chr(n) + "it"
        assert bridge.components("src/" + ordinary) == ["src", ordinary]

    def replan(entries, **changes):
        manifest = encode(dict(doc, entries=entries))
        boundary = encode(dict(policy, selectionSha256=sha(manifest), **changes))
        return bridge.plan(boundary, sha(boundary), manifest)[0]

    refused("normalized exclusion", replan, rows, exclusions=["docs/", "docs/"])

    # Even a re-pinned hash cannot disguise an included edit under the old
    # full tree. A genuine release omission must be classified separately.
    short = [r for r in rows if r["path"] != "a.txt"]
    frontier = policy["frontier"] + [dict(path="a.txt", mode="100644", oid=blobs["a.txt"])]
    shortened = included(sources.keys() - {"a.txt"})
    refused("included identity", replan, short)
    refused("unexplained census", replan, short, includedSha256=shortened, frontier=frontier)
    release = replan(short, includedSha256=shortened, frontier=frontier, scope="release")
    assert release["scope"] == "release" and release["omitted"] == ["a.txt"] and release["excluded"] == ["docs"]
    changed = [dict(r, gitBlob=blobs["a.txt"], step=None, writer="independent:fixture")
               if r["path"] == "a/dep.txt" else r for r in rows]
    refused("reconstruct predecessor", replan, changed)
    refused("reconstruct predecessor", replan, rows, frontier=[])
    refused("wrong generation", replan, rows, tree=projected)
    # A rule can match nothing. With no actual omitted objects the full tree
    # is unchanged, even though the synthetic commit has a different history.
    same = encode(dict(doc, root=doc["root"].replace(old, projected), entries=rows))
    plain = encode(dict(policy, tree=projected, frontier=[], selectionSha256=sha(same)))
    assert bridge.plan(plain, sha(plain), same)[0]["sameGitTree"]

    boundary, manifest = work / "boundary.json", work / "selection.json"
    boundary.write_bytes(raw)
    manifest.write_bytes(selection)
    base = [sys.executable, "-I", "-B", HERE / "rendered_root.py"]
    args = [boundary, sha(raw), manifest]
    assert json.loads(run(*base, "plan", *args)) == dict(report, modesCertified=False)
    if os.name != "posix":
        refused("cannot certify", bridge.build, *inputs, work / "absent", work / "fixture")
        return

    renders = [work / "first", work / "second"]
    for render in renders:
        receipt = json.loads(run(*cmd, "checkout", old, render, "--certify-modes",
                                 "--selection", manifest, "--selection-sha256", sha(selection)))
        assert receipt["modesCertified"] and receipt["selectionSha256"] == sha(selection)
    original.rename(work / "retired")
    (work / "old.db").rename(work / "retired.db")
    receipts = []
    for i, render in enumerate(renders):
        root = work / str(i) / "fixture"
        root.parent.mkdir()
        observed = json.loads(run(*base, "build", *args, render, root))
        receipts.append(observed)
        assert observed["tree"] == projected and observed["observedIncludedSha256"] == included(sources)
        assert observed["modesCertified"] and set(os.listdir(root)) == {"objects", "HEAD", "refs"}
        assert run("git", "--git-dir", root, "rev-list", "--parents", "HEAD").decode().split() == [observed["commit"]]
        run("git", "--git-dir", root, "fsck", "--strict", "--no-reflogs")
        fresh = [EXE, "--db", work / f"fresh{i}.db", "ingest", root]
        assert json.loads(run(*fresh))["tree"] == projected
        after = json.loads(run(*fresh, "--verify", "--inventory"))
        assert after["gitCommit"] == observed["commit"] and after["repo"] == "fixture"
        assert after["exclusions"] == inv["exclusions"] and after["root"] != inv["root"]
        assert {(r["path"], r["mode"], r["sha256"], r["gitBlob"]) for r in after["entries"]} == {
            (p, modes[p], sha(data), blobs[p]) for p, data in sources.items()}
    assert receipts[0] == receipts[1]

    render, dest = renders[0], work / "fixture"

    def reject(reason):
        refused(reason, bridge.build, *inputs, render, dest)
        assert not dest.exists() and not list(work.glob(".noema-root-*"))

    with patch.dict(os.environ, GIT_ALTERNATE_OBJECT_DIRECTORIES=str(work)):
        reject("inherited Git setting")
    dest.mkdir()
    refused("must be absent", bridge.build, *inputs, render, dest)
    assert not list(dest.iterdir())
    dest.rmdir()
    (work / ".git").mkdir()
    reject("enclosing repository")
    (work / ".git").rmdir()
    (render / ".git/objects/info").mkdir(parents=True)
    (render / ".git/objects/info/alternates").write_text("/missing\n")
    reject("enclosing repository")
    (render / ".git").rename(work / "retired-metadata")
    (render / "surprise").mkdir()
    reject("extra entry")
    (render / "surprise").rmdir()
    (render / "run.txt").chmod(0o644)
    reject("wrong Unix mode")
    (render / "run.txt").chmod(0o755)
    (render / "a").rename(render / "A")
    reject("renamed")
    (render / "A").rename(render / "a")
    dep = render / "a/dep.txt"
    dep.write_bytes(b"changed")
    reject("changed bytes")
    dep.rename(work / "lost")
    reject("missing")
    dep.symlink_to(work / "lost")
    reject("regular file")
    dep.unlink()
    os.link(work / "lost", dep)
    reject("linked file")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        check(Path(tmp).resolve())
    print("PASS: pinned projection and " + ("rendered bare-root re-ingest" if os.name == "posix"
                                           else "refusal of uncertifiable modes (no re-ingest)"))
