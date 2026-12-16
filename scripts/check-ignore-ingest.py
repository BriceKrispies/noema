"""Pinned selection, subtree boundaries, trace invalidation and exact policy replay."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

EXE = Path(".lake/build/bin", "noema.exe" if os.name == "nt" else "noema").resolve()


def run(*args, rc=0):
    p = subprocess.run(args, capture_output=True)
    if p.returncode != rc:
        raise RuntimeError((args, p.returncode, p.stdout[:600], p.stderr[-600:]))
    return p.stdout


def check(tmp):
    root = tmp / "input"
    root.mkdir()
    git = ["git", "-C", root, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
           "-c", "commit.gpgsign=false", "-c", "core.autocrlf=false"]
    run(*git, "init", "-q")
    cmd = [EXE, "--db", tmp / "scope.db"]
    ingest = [*cmd, "ingest", root]
    policy = b"\xef\xbb\xbf# pinned\r\n/docs/\r\ncorpus/\nprojects/\n\nlib/hidden/\nlib/drop.txt"
    kept = {"lib/docs/x.txt": b"nested", "docs2/y.txt": b"similar",
            "lib/file.txt": b"kept", "ordinary.txt": b"fine"}
    hidden = {"corpus/b.bin": b"\xff", "projects/y.bin": b"\x00",
              "docs/deep/x.bin": b"unknown", "lib/hidden/x.bin": b"secret", "lib/drop.txt": b"omit"}

    def commit(changes):
        for name, data in changes.items():
            p = root / name
            p.parent.mkdir(exist_ok=True, parents=True)
            p.write_bytes(data)
        run(*git, "add", ".")
        run(*git, "commit", "-qm", "Selection fixture")
        return run(*git, "rev-parse", "HEAD").decode().strip()

    def checked(*args):
        return json.loads(run(*ingest, *args, "--verify", "--depth", "meaning"))

    def checkout(tree, label):
        target = tmp / label
        run(*cmd, "checkout", tree, target, "--writers-only")
        return {p.relative_to(target).as_posix(): p.read_bytes() for p in target.rglob("*") if p.is_file()}

    before = commit({**kept, **hidden})
    assert json.loads(run(*ingest, "--plan"))["files"] == len(kept) + len(hidden)
    rev = commit({".noemaignore": policy})
    # A dirty, invalid policy cannot alter a pinned revision.
    (root / ".noemaignore").write_bytes(b"../bad\n")
    plan = json.loads(run(*ingest, "--plan"))
    assert plan["files"] == plan["newSources"] == len(kept) + 1
    assert plan["exclusions"] == ["corpus/", "docs/", "lib/drop.txt", "lib/hidden/", "projects/"]
    first = json.loads(run(*ingest))
    assert first["root"] == plan["root"]
    report = checked()
    assert report["files"] == report["exactWrites"] == report["requiredFiles"] == len(kept) + 1
    assert report["exclusions"] == plan["exclusions"]
    assert checkout(first["tree"], "full") == {**kept, ".noemaignore": policy}
    assert json.loads(run(*ingest, "--plan", "--rev", before))["files"] == len(kept) + len(hidden)
    subtree = json.loads(run(*ingest, "--path", "lib/"))
    assert checked("--path", "lib")["files"] == 2
    assert checkout(subtree["tree"], "partial") == {"file.txt": b"kept", "docs/x.txt": b"nested"}
    for args in [("--path", "docs/deep"), ("--path", "projects")]:
        assert "excluded" in json.loads(run(*ingest, *args, "--json", rc=1))["error"]["message"]
    assert "excluded" in json.loads(run(*cmd, "ingest", root / "docs", "--json", rc=1))["error"]["message"]
    commit({".noemaignore": policy, "projects/y.bin": b"changed"})
    reused = json.loads(run(*ingest))
    assert reused["stepsRun"] == reused["newSources"] == 0 and reused["stepsReused"] > 0
    assert checked()["files"] == len(kept) + 1
    commit({".noemaignore": policy.replace(b"lib/drop.txt", b"")})
    assert json.loads(run(*ingest))["newSources"] == 2
    assert checked()["files"] == len(kept) + 2
    assert checked("--rev", rev)["files"] == len(kept) + 1

    # Linkage through a sibling must disappear if that sibling is excluded.
    commit({"models/a/dep.nm": b"(def dep () int 1)", "models/a/user.nm": b"(def useIt () int dep)"})
    sub = [*ingest, "--path", "models/a"]
    run(*sub)
    assert checked("--path", "models/a")["files"] == 2
    commit({".noemaignore": policy + b"\nmodels/a/dep.nm\n"})
    run(*sub)
    missing = json.loads(run(*sub, "--verify", "--depth", "meaning", rc=1))
    assert missing["files"] == 1 and missing["belowDepth"][0]["path"] == "models/a/user.nm"

    for bad in [b"../outside/", b"*", b"!.git/", b".noemaignore", b"\xff"]:
        commit({".noemaignore": bad})
        reply = json.loads(run(*ingest, "--plan", "--json", rc=1))
        assert ".noemaignore" in reply["error"]["message"], reply

    # Use Git's index so the test also runs on hosts without symlink privileges.
    target_blob = run(*git, "rev-parse", "HEAD:ordinary.txt").decode().strip()
    run(*git, "update-index", "--add", "--cacheinfo", f"120000,{target_blob},.noemaignore")
    run(*git, "commit", "-qm", "Reject policy symlink")
    reply = json.loads(run(*ingest, "--plan", "--json", rc=1))
    assert "regular file" in reply["error"]["message"], reply


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder))
    print("PASS: revision-pinned selection, exact rules, subtree boundaries and dependency invalidation")
