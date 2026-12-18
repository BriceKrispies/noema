"""WG-7196 coordinator controls for the exact database read set of selected checkout."""
from contextlib import closing, contextmanager
import hashlib
import json
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import tempfile


EXE = Path(".lake/build/bin", "noema.exe" if os.name == "nt" else "noema").resolve()


def run(*args, data=None, rc=0):
    result = subprocess.run(args, input=data, capture_output=True)
    assert result.returncode == rc, (args, result.returncode, result.stdout[:500], result.stderr[-500:])
    return result.stdout


@contextmanager
def rpc(db):
    with subprocess.Popen([EXE, "--db", db, "rpc"], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        def call(method, params, *, refused=False):
            req = dict(jsonrpc="2.0", id="read-control", method=method, params=params)
            proc.stdin.write(json.dumps(req).encode() + b"\n")
            proc.stdin.flush()
            response = json.loads(proc.stdout.readline())
            assert response["id"] == req["id"] and ("error" in response) == refused, response
            return response["error" if refused else "result"]

        yield call
        proc.stdin.close()
        assert proc.wait() == 0


def request(inventory, dest):
    selected = {k: inventory[k] for k in ("snapshot", "root", "rootContent", "toolHashes")}
    row = next(r for r in inventory["entries"] if r["path"] == "a.txt")
    step, = (s for s in row["steps"] if s["plugin"] == row["writer"])
    entry = {k: row[k] for k in ("path", "mode", "gitBlob", "sha256", "writer")}
    selected["entries"] = [dict(entry, step=step["id"])]
    raw = json.dumps(selected)
    return dict(commit=inventory["tree"], dir=str(dest), selection=raw,
                selectionSha256=hashlib.sha256(raw.encode()).hexdigest()), step


def check(tmp):
    repo, db = tmp / "source", tmp / "store.db"
    repo.mkdir()
    git = ["git", "-C", repo, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
           "-c", "commit.gpgsign=false"]
    run(*git, "init", "-q")

    def commit(content):
        tree = bytearray()
        for name, data in [("a.txt", content), ("b.txt", b"unrelated\n"), ("z.bin", b"\xff\x00")]:
            oid = run(*git, "hash-object", "-w", "--stdin", data=data).decode().strip()
            tree.extend(f"100644 blob {oid}\t{name}\0".encode())
        tree_id = run(*git, "mktree", "-z", data=bytes(tree)).decode().strip()
        rev = run(*git, "commit-tree", tree_id, "-m", "Read control").decode().strip()
        run(*git, "update-ref", "HEAD", rev)

    def exact(dest, content):
        assert list(dest.iterdir()) == [dest / "a.txt"] and (dest / "a.txt").read_bytes() == content

    first, second = b"original\n", "changed\r\nπ".encode()
    commit(first)
    run(EXE, "--db", db, "ingest", repo)
    inventory = json.loads(run(EXE, "--db", db, "ingest", repo, "--verify", "--inventory"))
    initial, _ = request(inventory, tmp / "first")
    commit(second)
    refused = tmp / "refused"
    # A read cannot leave a partial snapshot in the session. A subsequent
    # write must persist, invalidate the old pin and support the new one.
    with rpc(db) as call:
        call("checkout.print", initial)
        exact(tmp / "first", first)
        assert len(call("ingest.status", dict(commit=initial["commit"]))["entries"]) == 3
        assert call("ingest.run", dict(root=str(repo)))["commit"]["committed"]
        call("checkout.print", dict(initial, dir=str(refused)), refused=True)
        assert not refused.exists()
        current = call("ingest.verify", dict(root=str(repo), inventory=True))
        assert current["snapshot"] != inventory["snapshot"]
        params, step = request(current, tmp / "second")
        call("checkout.print", params)
        exact(tmp / "second", second)
        assert call("rev.get", {})["snapshot"] == current["snapshot"]

    manifest = tmp / "selection.json"
    manifest.write_bytes(params["selection"].encode())

    def cli(path, dest, rc=0):
        run(EXE, "--db", path, "checkout", params["commit"], dest, "--selection", manifest,
            "--selection-sha256", params["selectionSha256"], rc=rc)

    missing = tmp / "missing.db"
    cli(missing, refused, rc=1)
    assert not missing.exists() and not refused.exists()
    # Preserve the authenticated listing, but remove every original source
    # and census. Poison even a bare SQL fetch of any unrelated payload.
    projected = tmp / "projected.db"
    shutil.copyfile(db, projected)
    allowed = {current["rootContent"], current["toolContent"], step["content"]}
    allowed.update(o["content"] for o in step["outputs"])
    with closing(sqlite3.connect(projected)) as sql, sql:
        sql.execute("PRAGMA foreign_keys = OFF")
        for kind in ("source", "census"):
            assert sql.execute("DELETE FROM objects WHERE kind = ?", (kind,)).rowcount > 0
        sql.execute("CREATE TABLE allowed(cid TEXT PRIMARY KEY)")
        sql.executemany("INSERT INTO allowed VALUES (?)", [(c,) for c in allowed])
        sql.execute("ALTER TABLE objects RENAME TO payloads")
        sql.execute("""CREATE VIEW objects AS SELECT content_id, kind,
            CASE WHEN content_id IN (SELECT cid FROM allowed) THEN bytes
                 ELSE abs(-9223372036854775808) END AS bytes FROM payloads""")
        try:
            sql.execute("SELECT content_id, kind, bytes FROM objects").fetchall()
        except sqlite3.OperationalError as exc:
            assert "overflow" in str(exc)
        else:
            raise AssertionError("unrelated payloads were not poisoned")
    before = hashlib.sha256(projected.read_bytes()).digest()
    cli(projected, tmp / "narrow-cli")
    exact(tmp / "narrow-cli", second)
    with rpc(projected) as call:
        call("checkout.print", dict(params, dir=str(tmp / "narrow-rpc")))
        exact(tmp / "narrow-rpc", second)
    assert hashlib.sha256(projected.read_bytes()).digest() == before
    run(EXE, "--db", projected, "integrity", rc=1)

    # A bad required payload, or a changed ID listing with the original
    # stored snapshot header, must prevent both interfaces from publishing.
    for problem in ("payload", "listing"):
        damaged = tmp / f"{problem}.db"
        shutil.copyfile(db, damaged)
        with closing(sqlite3.connect(damaged)) as sql, sql:
            if problem == "payload":
                assert sql.execute("UPDATE objects SET bytes = 'bad!' WHERE content_id = ?",
                                   (step["outputs"][-1]["content"],)).rowcount == 1
            else:
                assert sql.execute("UPDATE revision_edits SET content_id = ? WHERE obj_id = ?",
                                   (current["rootContent"], current["census"])).rowcount > 0
        cli(damaged, refused, rc=1)
        with rpc(damaged) as call:
            call("checkout.print", dict(params, dir=str(refused)), refused=True)
        assert not refused.exists() and not list(tmp.glob(".noema-*"))


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as work:
        check(Path(work).resolve())
    print("PASS: pinned checkout, read scope, session ordering and corruption controls")
