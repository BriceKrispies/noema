"""Submodules: gitlinks stored exactly, available submodules ingested as their own roots, unavailable ones a named gap
(WG-7309, docs/design/incremental-ingest.md, "Submodules").

A coordinator check, not a test: run from the project root after `lake build noemacli`.

    python scripts/check-submodule-ingest.py

It builds a fixture superproject `work` with three gitlinks and no .noemaignore:

    sub/init   initialised; a plain repository
    sub/ghost  uninitialised: its commit is not on this machine (a clone of the superproject, never updated)
    sub/nest   initialised, and its child `deepmod` is a submodule of its own, also initialised

and checks, on fresh stores, each acceptance criterion of WG-7309:

  1. `noema ingest work` exits 0;
  2. the census lists each gitlink with mode 160000 and the pinned commit; each available child, nested one included,
     has its own root and census, named by the gitlink entry and stored;
  3. the uninitialised submodule is a census entry at level `reference` whose reason names the missing commit, and
     `ingest --verify --depth bytes` reports exactly it in belowDepth and no problem;
  4. `checkout` reproduces the parent's git tree id (the files plus the receipt's gitlinks), and with `--submodules`
     each child's files match git's own for the pinned commit byte for byte;
  5. two parents pinning one child commit share one child root;
  6. moving one pin and ingesting again runs only the changed step of that child, and the equivalence statement holds
     (A: fresh store after the new commit; B: store after the old commit then the new one), with no exception list;
The reads of a step through a gitlink (the trace holds the pin and the blob; a read under the gap fails naming the
gitlink and commit) are checked in `NoemaTests/IngestTest.lean` (`noema-ingest-test`): no elaborator in the executable
reads files outside Noema's own repository, so this fixture has no step to drive end to end.
"""
import json
import os
from pathlib import Path
import subprocess
import tempfile

EXE = Path(".lake/build/bin", "noema.exe" if os.name == "nt" else "noema").resolve()
GIT = ["git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "-c", "commit.gpgsign=false",
       "-c", "core.autocrlf=false", "-c", "protocol.file.allow=always", "-c", "init.defaultBranch=main"]


def run(*args, rc=0):
    p = subprocess.run([str(a) for a in args], capture_output=True)
    if p.returncode != rc:
        raise RuntimeError((args, p.returncode, p.stdout[:800], p.stderr[-800:]))
    return p.stdout


def git(repo, *args, rc=0):
    return run(*GIT, "-C", repo, *args, rc=rc).decode().strip()


def commit_file(repo, name, data, message):
    p = Path(repo) / name
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_bytes(data)
    git(repo, "add", name)
    git(repo, "commit", "-qm", message)
    return git(repo, "rev-parse", "HEAD")


def new_repo(path):
    path.mkdir(parents=True)
    git(path, "init", "-q")
    return path


def pin(repo, path):
    """The commit a gitlink of `repo`'s HEAD pins."""
    line = git(repo, "ls-tree", "HEAD", path)
    mode, kind, sha = line.split("\t")[0].split()
    assert (mode, kind) == ("160000", "commit"), line
    return sha


def check(tmp):
    src = tmp / "src"
    init = new_repo(src / "init")
    commit_file(init, "a.tsv", b"k\tv\n1\t2\n", "init a")
    commit_file(init, "lib/b.tsv", b"k\tv\n3\t4\n", "init b")
    commit_file(init, "readme.txt", b"plain\n", "init readme")
    ghost = new_repo(src / "ghost")
    commit_file(ghost, "g.tsv", b"k\tv\nghost\t1\n", "ghost")
    leaf = new_repo(src / "leaf")
    commit_file(leaf, "l.tsv", b"k\tv\nleaf\t1\n", "leaf")
    nest = new_repo(src / "nest")
    commit_file(nest, "n.tsv", b"k\tv\nnest\t1\n", "nest")
    git(nest, "submodule", "add", "-q", leaf.as_posix(), "deepmod")
    git(nest, "commit", "-qm", "nest gets deepmod")
    sup = new_repo(src / "super")
    commit_file(sup, "s.tsv", b"k\tv\nsuper\t1\n", "super")
    for url, path in [(init, "sub/init"), (ghost, "sub/ghost"), (nest, "sub/nest")]:
        git(sup, "submodule", "add", "-q", url.as_posix(), path)
    git(sup, "commit", "-qm", "three submodules")

    # The ingested repository: a clone whose submodules are initialised for two of the three.
    work = tmp / "work"
    run(*GIT, "clone", "-q", sup.as_posix(), work)
    git(work, "submodule", "update", "--init", "--recursive", "--", "sub/init", "sub/nest")
    assert not (work / ".noemaignore").exists()
    assert not (work / "sub" / "ghost" / ".git").exists()
    pins = {p: pin(work, p) for p in ["sub/init", "sub/ghost", "sub/nest"]}
    nested_pin = pin(work / "sub" / "nest", "deepmod")
    c0 = git(work, "rev-parse", "HEAD")
    tree0 = git(work, "rev-parse", "HEAD^{tree}")

    def J(*args, rc=0):
        return json.loads(run(*args, rc=rc))

    def ingest(db, root=work, *flags, rc=0):
        return J(EXE, "--db", db, "ingest", root, *flags, rc=rc)

    def census(db, tree):
        return J(EXE, "--db", db, "census", "--commit", tree)

    def ids(db, *what):
        out = run(EXE, "--db", db, "ingest", "--ids", ",".join(what) + ("," if len(what) == 1 else "")).decode()
        got = {w: [] for w in what}
        for line in out.splitlines():
            w, rest = line.split("\t", 1)
            got[w].append(rest)
        return [got[w] for w in what]

    # 1. ingests with no .noemaignore and exits 0 (run() raises on any other code)
    b = tmp / "b.db"
    plan = ingest(b, work, "--plan")
    assert plan["submodules"] == 4 and [u["path"] for u in plan["unavailableSubmodules"]] == ["sub/ghost"], plan
    first = ingest(b)
    assert first["tree"] == tree0 and first["submodules"] == 4 and first["gaps"] == 1, first

    # 2. the census lists each gitlink; each available child has its own root and census, named by the entry
    entries = {e["path"]: e for e in census(b, tree0)["entries"]}
    stored = {line.split("\t")[-1] for line in ids(b, "all")[0]}
    for path in ["sub/init", "sub/ghost", "sub/nest"]:
        g = entries[path]["gitlink"]
        assert g["mode"] == "160000" and g["commit"] == pins[path], (path, g)
    for path, repo_name, repo_dir in [("sub/init", "init", work / "sub" / "init"),
                                      ("sub/nest", "nest", work / "sub" / "nest")]:
        child_tree = git(repo_dir, "rev-parse", f"{pins[path]}^{{tree}}")
        root = entries[path]["gitlink"]["root"]
        assert root.startswith(f"ingest.root:{repo_name}:{child_tree}:") and root in stored, (path, root)
        child = census(b, child_tree)
        names = git(repo_dir, "ls-tree", "-r", "--name-only", pins[path]).splitlines()
        assert sorted(e["path"] for e in child["entries"] if "gitlink" not in e) == sorted(
            n for n in names if n != "deepmod" and not n.startswith("deepmod/")), path
    nest_tree = git(work / "sub" / "nest", "rev-parse", f"{pins['sub/nest']}^{{tree}}")
    nested = {e["path"]: e for e in census(b, nest_tree)["entries"]}["deepmod"]["gitlink"]
    leaf_tree = git(work / "sub" / "nest" / "deepmod", "rev-parse", f"{nested_pin}^{{tree}}")
    assert nested["mode"] == "160000" and nested["commit"] == nested_pin
    assert nested["root"].startswith(f"ingest.root:deepmod:{leaf_tree}:") and nested["root"] in stored
    assert census(b, leaf_tree)["census"]["files"] == 1

    # 3. the uninitialised submodule is a named gap, and the verification reports it and nothing else
    ghost_entry = entries["sub/ghost"]
    assert ghost_entry["level"] == "reference" and ghost_entry["gitlink"]["root"] is None
    assert f"commit {pins['sub/ghost']} not present locally" in ghost_entry["reason"]
    report = ingest(b, work, "--verify", "--depth", "bytes", rc=1)
    assert [x["path"] for x in report["belowDepth"]] == ["sub/ghost"], report["belowDepth"]
    assert report["problems"] == [] and report["ok"] is False
    assert {s["path"]: s["gap"] for s in report["submodules"]} == {
        "sub/init": False, "sub/ghost": True, "sub/nest": False, "sub/nest/deepmod": False}

    # 4. checkout: gitlinks as pointers reproduce the tree id; with --submodules the children match git's checkout
    out = tmp / "co"
    receipt = J(EXE, "--db", b, "checkout", tree0, out, "--writers-only")
    assert {g["path"]: g["commit"] for g in receipt["gitlinks"]} == pins
    assert all(g["mode"] == "160000" and g["materialized"] is False for g in receipt["gitlinks"])
    assert all(not any((out / p).iterdir()) for p in pins)
    git(out, "init", "-q")
    git(out, "add", "-A")
    for path, sha in pins.items():
        git(out, "update-index", "--add", "--cacheinfo", f"160000,{sha},{path}")
    assert git(out, "write-tree") == tree0, "checkout does not reproduce the parent's tree id"
    full = tmp / "co-full"
    receipt = J(EXE, "--db", b, "checkout", tree0, full, "--writers-only", "--submodules")
    links = {g["path"]: g for g in receipt["gitlinks"]}
    assert set(links) == {*pins, "sub/nest/deepmod"}
    assert {p: g["materialized"] for p, g in links.items()} == {
        "sub/init": True, "sub/ghost": False, "sub/nest": True, "sub/nest/deepmod": True}
    for path, link in links.items():
        if not link["materialized"]:
            assert list((full / path).iterdir()) == []
            continue
        repo_dir = work / path
        nested_links = [p[len(path) + 1:] for p in links if p.startswith(path + "/")]
        want = {}
        for line in run(*GIT, "-C", repo_dir, "ls-tree", "-r", "-z", link["commit"]).decode().split("\0"):
            if not line:
                continue
            meta, name = line.split("\t", 1)
            mode, kind, blob = meta.split()
            if kind == "blob":
                want[name] = run(*GIT, "-C", repo_dir, "cat-file", "blob", blob)
        got = {}
        for f in (full / path).rglob("*"):
            rel = f.relative_to(full / path).as_posix()
            if f.is_file() and not any(rel == n or rel.startswith(n + "/") for n in nested_links):
                got[rel] = f.read_bytes()
        assert got == want, (path, sorted(set(got) ^ set(want)))

    # 5. two parents pinning one child commit share one child root in one store
    shared = tmp / "c.db"
    sup2 = new_repo(src / "super2")
    commit_file(sup2, "t.tsv", b"k\tv\nsecond\t1\n", "super2")
    git(sup2, "submodule", "add", "-q", init.as_posix(), "sub/init")
    git(sup2, "commit", "-qm", "one submodule")
    work2 = tmp / "work2"
    run(*GIT, "clone", "-q", sup2.as_posix(), work2)
    git(work2, "submodule", "update", "--init", "--", "sub/init")
    assert pin(work2, "sub/init") == pins["sub/init"]
    ingest(shared)
    ingest(shared, work2)
    root1 = {e["path"]: e for e in census(shared, tree0)["entries"]}["sub/init"]["gitlink"]["root"]
    tree2 = git(work2, "rev-parse", "HEAD^{tree}")
    root2 = {e["path"]: e for e in census(shared, tree2)["entries"]}["sub/init"]["gitlink"]["root"]
    assert root1 == root2, (root1, root2)
    assert len([i for i in ids(shared, "all")[0] if i.split("\t")[-1].startswith("ingest.root:init:")]) == 1

    # 6. moving one pin runs only the changed step of that child; the equivalence statement holds
    again = ingest(b)
    assert again["written"] == 0, again
    commit_file(work / "sub" / "init", "a.tsv", b"k\tv\n1\t9\n", "init a edited")
    git(work, "add", "sub/init")
    git(work, "commit", "-qm", "move the pin of sub/init")
    c1 = git(work, "rev-parse", "HEAD")
    moved = ingest(b)
    assert moved["stepsRun"] == 1 and moved["stepsReused"] > 0 and moved["newSources"] == 1, moved
    a = tmp / "a.db"
    ingest(a)
    all_a, clo_a = ids(a, "all", "closure")
    clo_b, all_b, roots_b = ids(b, "closure", "all", "roots")
    assert all_a == clo_a, "A holds nothing its head does not reach"
    assert clo_b == all_a, "B's head closure equals A, id and content id"
    assert all_b == roots_b, "history kept: B holds nothing its roots do not reach"
    # the old pin's tree is still checkable and its child root is still there
    assert census(b, tree0)["census"]["files"] == len(entries)
    assert c0 != c1


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="noema-submodule-") as folder:
        check(Path(folder))
    print("PASS: gitlinks stored exactly, available submodules ingested as roots, the unavailable one a named gap")
