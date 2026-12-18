"""WG-7209. Interrupt the real typed edit writer on a private store and restart it."""
import argparse
from contextlib import closing, contextmanager
import json
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import time


@contextmanager
def session(cli, store, project, env):
    with subprocess.Popen([cli, "--db", store, "rpc"], cwd=project, env=env,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
        serial = 0

        def call(method, params=None, *, refusal=None, send_only=False):
            nonlocal serial
            serial += 1
            req = dict(jsonrpc="2.0", id=serial, method=method, params=params or {})
            child.stdin.write(json.dumps(req).encode() + b"\n")
            child.stdin.flush()
            if send_only:
                return
            reply = json.loads(child.stdout.readline())
            assert reply.get("id") == serial, reply
            if refusal is not None:
                assert "result" not in reply and reply["error"]["message"] == refusal, reply
                return
            assert "error" not in reply, (method, reply)
            return reply["result"]

        try:
            yield child, call
        finally:
            if child.poll() is None:
                child.stdin.close()
                assert child.wait() == 0


def stop_writer(child):
    # Only the RPC child launched by session() on the private copy.
    assert child.poll() is None
    child.kill()
    assert child.wait() != 0
    assert not child.stdout.read(), "unexpected response while stopping the writer"


def interrupt(store, child, call, stage):
    # In rollback-journal mode a SHARED lock allows BEGIN IMMEDIATE and page
    # journaling, but prevents the writer from acquiring EXCLUSIVE. Use a
    # separate process for the holder so the probe cannot share its OS lock.
    uri = store.as_uri() + "?mode=ro"
    holder = """import sqlite3, sys
db = sqlite3.connect(sys.argv[1], uri=True)
db.execute('BEGIN')
db.execute('SELECT count(*) FROM revisions').fetchone()
print('locked', flush=True)
sys.stdin.read()
db.close()
"""
    journal = Path(str(store) + "-journal")
    assert not journal.exists()
    with subprocess.Popen([sys.executable, "-I", "-c", holder, uri],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as reader:
        assert reader.stdout.readline().strip() == b"locked"
        with closing(sqlite3.connect(uri, uri=True, timeout=0)) as probe:
            page = probe.execute("PRAGMA page_size").fetchone()[0]
            query = "SELECT count(*) FROM revisions"
            count = probe.execute(query).fetchone()[0]
            call("lean.stageEdit", stage, send_only=True)
            deadline = time.monotonic() + 60
            while True:
                assert reader.poll() is None and child.poll() is None
                try:
                    assert probe.execute(query).fetchone()[0] == count
                except sqlite3.OperationalError as exc:
                    # Python 3.10 exposes only SQLite's message. Accept the
                    # exact BUSY message, never a table lock or an I/O error.
                    if sys.version_info < (3, 11):
                        if exc.args != ("database is locked",):
                            raise
                    elif exc.sqlite_errorcode != sqlite3.SQLITE_BUSY:
                        raise
                    # The writer now excludes new readers (PENDING). The
                    # original reader still excludes commit. No sleep race.
                    stop_writer(child)
                    assert journal.stat().st_size > page, "no journaled page"
                    break
                if time.monotonic() >= deadline:
                    raise AssertionError("writer never requested exclusive access")
                time.sleep(0.01)  # Throttle polling only. SQLITE_BUSY is the barrier.
        reader.stdin.close()
        assert reader.wait() == 0
    return count


def check(cli, db, stage, project, env=None):
    if not __debug__:
        raise RuntimeError("recovery checks require assertions")
    assert stage["mode"] == "stage" and stage["rule"]["kind"] == "replaceNatAddend"
    target, branch, base = stage["target"], stage["branch"], stage["base"]
    with tempfile.TemporaryDirectory(prefix="noema-recovery-") as tmp:
        store = Path(tmp).resolve() / "recovery.db"
        with closing(sqlite3.connect(Path(db).resolve().as_uri() + "?mode=ro", uri=True)) as src:
            with closing(sqlite3.connect(store)) as dst:
                src.backup(dst)
                assert dst.execute("PRAGMA journal_mode=DELETE").fetchone() == ("delete",)

        def restart():
            return session(Path(cli).resolve(), store, project, env)

        with restart() as (child, call):
            parent = call("rev.get")
            assert parent["rev"] == base and parent["snapshot"] == stage["snapshot"]
            original = call("object.get", {"id": target})
            branches, proposals = call("branch.list"), call("proposal.list")
            preview = call("lean.stageEdit", stage | {"mode": "preview"})
            assert preview["preview"]["diff"] == {"added": [], "removed": [], "changed": [target]}
            assert preview["change"]["promotionAuthorized"] is False
            count = interrupt(store, child, call, stage)

        with restart() as (child, call):
            assert call("rev.get") == parent and call("object.get", {"id": target}) == original
            assert call("branch.list") == branches and call("proposal.list") == proposals
            assert call("lean.stageEdit", stage | {"mode": "preview"}) == preview
            staged = call("lean.stageEdit", stage)
            assert staged["rev"] == count and staged["state"] == "pending" and staged["verified"] is False
            assert staged["change"] == preview["change"] and staged["preview"] == preview["preview"]
            stop_writer(child)  # An acknowledged commit must survive without graceful shutdown.

        rev, pid = staged["rev"], staged["proposal"]
        pins = {"rev": rev, "proposal": pid}
        with restart() as (_, call):
            assert call("rev.get") == call("rev.get", {"rev": base}) == parent
            candidate = call("rev.get", {"branch": branch})
            assert candidate["rev"] == rev and candidate["parents"] == [base]
            assert call("rev.diff", {"a": base, "b": rev}) == preview["preview"]["diff"]
            after = call("object.get", {"id": target, "rev": rev})
            assert original["contentId"] != after["contentId"] == staged["change"]["newContent"]
            drafts = call("proposal.list")
            assert drafts[:-1] == proposals
            draft = drafts[-1]
            assert draft["proposal"] == pid and draft["state"].endswith("pending") and not draft["approvals"]
            assert draft["message"] == candidate["message"] and draft["preview"] == staged["preview"]
            assert json.loads(draft["message"].split("/", 2)[2]) == staged["change"]
            assert call("lean.regenerateEdit", pins)["verified"] is False
            rule = stage["rule"]
            evidence = call("lean.sourceDeclarations", dict(root=stage["root"], path=rule["path"],
                            name=rule["name"], impact=rule["name"], expectedImpactSha256=rule["impactSha256"]))
            assert evidence["impactSha256"] == rule["impactSha256"]
            expr = {"app": [{"ref": [target, []]}, {"lit": {"int": 11}}]}
            for revision, field in ((base, "from"), (rev, "to")):
                assert call("query.authority", {"rev": revision, "id": target})["hostOps"] == []
                result = call("expr.eval", {"rev": revision, "expr": expr})["result"]
                assert result == {"outcome": "value", "value": {"int": 11 + rule[field]}}
            call("proposal.approve", {"proposal": pid, "approver": "reviewer"},
                 refusal="isolated drafts cannot be approved for promotion")
            call("proposal.land", {"proposal": pid}, refusal="landing rejected")
            call("merge", {"source": branch, "target": "main"}, refusal="cannot merge an isolated candidate")
            call("rev.rollback", {"target": rev}, refusal="cannot restore an isolated candidate as a trusted revision")
            assert call("proposal.list") == drafts and call("rev.get") == parent
            assert call("proposal.reject", {"proposal": pid})["rejected"]
            rollback = call("rev.rollback", {"branch": branch, "target": base})
            assert rollback["committed"]

        with restart() as (_, call):
            restored = call("rev.get", {"branch": branch})
            assert restored["rev"] == rollback["rev"] and restored["parents"] == [rev]
            assert restored["snapshot"] == parent["snapshot"]
            assert call("rev.diff", {"a": base, "b": restored["rev"]}) == {"added": [], "removed": [], "changed": []}
            assert call("rev.get", {"rev": rev}) == candidate
            assert call("proposal.list")[-1]["state"].endswith("rejected")
            call("lean.regenerateEdit", pins, refusal="stale or inactive draft")
            call("merge", {"source": branch, "target": "main"}, refusal="cannot merge an isolated candidate")
            assert call("rev.get") == call("rev.get", {"rev": base}) == parent
            assert call("object.get", {"id": target}) == original
    print("PASS: interrupted typed write, durable pending edit, promotion refusal and isolated rollback")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--noema", type=Path, required=True)
    parser.add_argument("--db", type=Path, required=True, help="original store before staging, copied read-only")
    parser.add_argument("--stage", type=Path, required=True, help="lean.stageEdit parameters for a writable Nat addition")
    parser.add_argument("--repo", type=Path, default=Path.cwd())
    args = parser.parse_args()
    check(args.noema, args.db, json.loads(args.stage.read_text(encoding="utf8")), args.repo)
