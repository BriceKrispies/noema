"""Black-box controls for strict ingest.verify and writer receipts (WG-7156, WG-7195, WG-7199).

After building noemacli, noemaleanindex and Noema, run
lake env python -B scripts/check-inventory-ingest.py.
All mutations go through transactions on a disposable store.
"""
from collections import Counter
from contextlib import contextmanager
from copy import deepcopy
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

from inventory_audit import authenticate, fixture_writer, git_sources, parse, verified_result
from inventory_store import snapshot


EXE = Path(".lake/build/bin", "noema.exe" if os.name == "nt" else "noema").resolve()


def init_repo(root):
    root.mkdir()

    def git(*args):
        return subprocess.check_output([
            "git", "-C", root, "-c", "user.name=Fixture", "-c", "user.email=test@example.invalid",
            "-c", "commit.gpgsign=false", "-c", "core.autocrlf=false", *args])

    git("init", "-q", "--object-format=sha1")
    return git


def fixture(root):
    git = init_repo(root)
    # The same bytes occur under two paths and modes. Only the root vendor/ is excluded.
    data = {".gitignore": b"*.tmp\n", ".noemaignore": b"vendor/\n",
            "vendor/skip": b"skip", "asset.unknown": b"\xff\x00",
            "pkg/vendor/tool.txt": b"shared\r\n", "vendor-copy/file.txt": b"shared\r\n"}
    for path, content in data.items():
        (root / path).parent.mkdir(exist_ok=True, parents=True)
        (root / path).write_bytes(content)
    git("add", "-f", ".")
    git("update-index", "--chmod=-x", "asset.unknown", "vendor-copy/file.txt")
    git("update-index", "--chmod=+x", "pkg/vendor/tool.txt")
    git("commit", "-qm", "Inventory fixture")
    rev, tree = git("log", "-1", "--format=%H %T").decode().split()
    expected = []
    for row in git("ls-tree", "-rz", rev).decode().split("\0")[:-1]:
        metadata, path = row.split("\t", 1)
        mode, kind, blob = metadata.split()
        assert kind == "blob"
        if not path.startswith("vendor/"):
            expected.append((path, mode, blob, sha256(data[path]).hexdigest()))
    assert len(expected) == 5 and {e[1] for e in expected} == {"100644", "100755"}
    (root / ".noemaignore").write_bytes(b"pkg/\nasset.unknown\n")
    return rev, tree, expected


def replace_string(obj, old, new):
    """Change one equal-length field without otherwise re-encoding a DataVal."""
    obj = deepcopy(obj)
    buf = bytes.fromhex(obj["value"]["hex"])
    assert len(old.encode()) == len(new.encode()) and buf.count(old.encode()) == 1
    obj["value"]["hex"] = buf.replace(old.encode(), new.encode()).hex()
    return obj


def census_id(census):
    # Canon.encObject (.census ...). Re-key the object and its parent so that
    # a rejection cannot be explained by a mismatched content address alone.
    def nat(n):
        return bytes([n]) if n < 128 else bytes([128 + n % 128]) + nat(n // 128)

    def string(s):
        data = s.encode()
        return nat(len(data)) + data

    entries = census["entries"]
    raw = b"\x10" + string(census["repo"]) + string(census["tree"]) + nat(len(entries))
    raw += b"".join(string(e[k]) for e in entries for k in ("path", "source", "level", "reason"))
    return f"census:{census['repo']}:{sha256(raw).hexdigest()}"


def check_header_writer(tmp, rpc):
    root = tmp / "headers"
    git = init_repo(root)
    path, twin = "Noema.lean", "Twin.lean"
    blob = Path(path).read_bytes()
    digest = sha256(blob).hexdigest()
    for name in (path, twin):
        (root / name).write_bytes(blob)
    # Keep the parser from supplying a competing syntax writer. The compiler
    # exporter still has the built import table for the exact same source.
    (root / "lean-toolchain").write_bytes(b"leanprover/lean4:v4.0.0\n")
    git("add", ".")
    git("commit", "-qm", "Header fixture")
    first = dict(root=str(root), rev=git("rev-parse", "HEAD").decode().strip())
    rid = rpc("ingest.run", **first)["root"]
    (root / "marker.txt").write_bytes(b"other root\n")
    git("add", "marker.txt")
    git("commit", "-qm", "Keep both headers unchanged")
    other = dict(root=str(root), rev="HEAD")
    assert rpc("ingest.run", **other)["root"] != rid

    def row(report, name):
        entry, = (e for e in report["entries"] if e["path"] == name)
        assert entry["sha256"] == digest
        return entry

    before = rpc("ingest.verify", inventory=True, **first)
    assert row(before, path)["writer"] is None
    bound = rpc("lean.ingestModule", module="Noema", sourceSha256=digest, writerRoot=rid, writerPath=path)
    assert bound["exactHeader"] and bound["commit"]["committed"]
    report = rpc("ingest.verify", inventory=True, **first)
    foreign = rpc("ingest.verify", inventory=True, **other)
    writer = "independent:lean-header"
    entry = row(report, path)
    assert entry["writer"] == writer and entry["exactWrite"]
    assert row(report, twin)["writer"] is None and row(foreign, path)["writer"] is None
    # Ordinary verification can inspect the unscoped header for either path.
    live = rpc("ingest.verify", depth="meaning", **first)
    assert any(e["path"] == twin and e["exactWrite"] for e in live["belowDepth"])

    def select(inventory, name, error=None):
        selected = {k: inventory[k] for k in ("root", "rootContent", "toolHashes")}
        # Pin the *current* snapshot after each mutation. A stale snapshot
        # rejection must never satisfy a missing or stale receipt control.
        selected["snapshot"] = rpc("rev.get")["snapshot"]
        source = row(inventory, name)
        item = {k: source[k] for k in ("path", "mode", "gitBlob", "sha256")}
        selected["entries"] = [dict(item, writer=writer, step=None)]
        raw = json.dumps(selected)
        dest = tmp / ("refused" if error else "published")
        result = rpc("checkout.print", commit=inventory["tree"], dir=str(dest), selection=raw,
                     selectionSha256=sha256(raw.encode()).hexdigest(), refuse=bool(error))
        if error:
            assert error in result["message"] and not dest.exists(), result
        else:
            assert result["files"] == 1 and (dest / name).read_bytes() == blob

    select(report, path)
    select(report, twin, "missing writer input 'ingest.writer:")
    select(foreign, path, "missing writer input 'ingest.writer:")

    identity = "\0".join(("lean-header", digest, path, entry["mode"], entry["gitBlob"]))
    receipt = f"ingest.writer:{report['rootContent']}:{sha256(identity.encode()).hexdigest()}"
    key = "lean.elab.source:" + digest
    scoped = receipt + ":" + key
    header = rpc("object.get", id=key)["object"]
    assert rpc("object.get", id=scoped)["object"] == header
    stale = replace_string(header, digest, "0" * 64)
    for op, reason in [({"remove": receipt}, f"missing writer input '{receipt}'"),
                       ({"remove": scoped}, f"missing writer input '{scoped}'"),
                       ({"put": [scoped, stale]}, "stale independent receipt")]:
        assert rpc("txn.commit", ops=[op], authorizedChanges=[op.get("remove", scoped)])["committed"]
        assert rpc("object.get", id=key)["object"] == header
        if op.get("remove") == receipt:
            assert row(rpc("ingest.verify", inventory=True, **first), path)["writer"] is None
        else:
            rpc("ingest.verify", inventory=True, refuse=True, **first)
        select(report, path, reason)
        assert rpc("rev.rollback", target=report["revision"])["committed"]
        assert rpc("rev.get")["snapshot"] == report["snapshot"]


@contextmanager
def session(cmd):
    with subprocess.Popen([*cmd, "rpc"], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        serial = 0

        def rpc(method, *, refuse=False, **params):
            nonlocal serial
            serial += 1
            req = dict(jsonrpc="2.0", id=serial, method=method, params=params)
            proc.stdin.write(json.dumps(req).encode() + b"\n")
            proc.stdin.flush()
            reply = json.loads(proc.stdout.readline())
            assert reply["id"] == serial, reply
            if refuse:
                assert "result" not in reply and reply["error"]["code"] in (1, -32602), reply
                return reply["error"]
            assert "error" not in reply, reply
            return reply["result"]

        try:
            yield rpc
        finally:
            proc.stdin.close()
        assert proc.wait() == 0


def check_datalog_fixtures(tmp):
    root = tmp / "datalog"
    git = init_repo(root)
    source = {
        "rules/demo/helper.dl": b"sample_fact(1).\n",
        "rules/demo/helper.expected": b"",
        "rules/demo/token.dl": b"% exports: seen_token\nseen_token(X, S) :- literal(S, X).\n",
        "rules/demo/token.expected": (
            "derived\tseen_token\tλ\t\trule:demo/token.dl:2\tinput.ts:5\r\n"
            "derived\tseen_token\tz\t\trule:demo/token.dl:2\tinput.ts:6").encode(),
        "rules/demo/counts.dl": (
            b"% exports: item_count\n% schema: item_count(N: nat, S: node)\n"
            b"item_count(N, S) :- parent(S), N = count X : child(S, X).\n"),
        "rules/demo/counts.expected": b"derived_row\titem_count\t3\trule:demo/counts.dl:3\tinput.ts:9\n",
    }
    (root / "rules/demo").mkdir(parents=True)
    for path, data in source.items():
        (root / path).write_bytes(data)
    git("add", ".")
    git("commit", "-qm", "Paired rule and fixture writers")
    rev = git("rev-parse", "HEAD").decode().strip()
    tree, files, blobs, skipped = git_sources(root, rev, [])
    assert blobs == source and not skipped
    db = tmp / "datalog.db"
    cmd = [EXE, "--db", db]
    # Pin the foundation and tool selection before any source objects exist.
    with session(cmd) as rpc:
        genesis = rpc("rev.get")
        plan = rpc("ingest.plan", root=str(root), rev=rev)
        assert genesis["rev"] == 1 and plan["toolHashes"] == [sha256(EXE.read_bytes()).hexdigest()]
    ingest = [*cmd, "ingest", root, "--rev", rev]
    receipt = json.loads(subprocess.check_output(ingest))
    # Reopen the persisted store. The in-memory elaborator check alone
    # cannot detect a companion lost when writer inputs are projected.
    report = json.loads(subprocess.check_output([*ingest, "--verify", "--inventory", "--depth", "syntax"]))
    assert report["ok"] and not report["problems"] and report["root"] == receipt["root"] == plan["root"]
    assert report["files"] == report["exactWrites"] == len(source)
    rows = {row["path"]: row for row in report["entries"]}
    assert rows.keys() == source.keys()
    selection = {k: report[k] for k in ("root", "rootContent", "toolHashes")}
    selection["entries"] = []
    steps = {}
    for path, row in rows.items():
        paired = path.endswith(".expected")
        writer = "elaborator:datalog-fixture" if paired else "elaborator:datalog"
        assert row["writer"] == writer and row["exactWrite"], row
        assert row["sha256"] == sha256(source[path]).hexdigest()
        step, = [s for s in row["steps"] if s["plugin"] == writer]
        steps[path] = step
        selected = {k: row[k] for k in ("path", "mode", "gitBlob", "sha256", "writer")}
        selection["entries"].append(dict(selected, step=step["id"]))
        rule = path.removesuffix(".expected") + ".dl" if paired else path
        sibling = rows[rule]
        outputs = {obj["id"] for obj in step["outputs"]}
        assert "datalog.program:" + sibling["sha256"] in outputs
        if rule.endswith("/counts.dl"):
            assert "datalog.bare-aggregates:" + sibling["sha256"] in outputs
        if paired:
            assert step["reads"] == [dict(kind="blob", path=rule, mode=sibling["mode"],
                                          gitBlob=sibling["gitBlob"])]
            assert {"datalog.fixture.Companion", "datalog.fixture.companion:" + rule} <= outputs
            assert f"datalog.fixture:{row['sha256']}:{path}" in outputs

    # The formal auditor consumes a JSON-RPC envelope at meaning depth.
    # These fixtures have syntax evidence only, so that depth must fail
    # with a complete inventory. Replay the persisted revision before edits.
    check = subprocess.run([*ingest, "--json", "--verify", "--depth", "meaning", "--inventory"],
                           capture_output=True)
    assert check.returncode == 1, (check.stdout, check.stderr)
    strict = verified_result(parse(check.stdout))
    assert strict["entries"] == report["entries"] and strict["snapshot"] == report["snapshot"]
    paired_paths = {p for p in blobs if p.endswith(".expected")}
    assert {r["path"] for r in strict["belowDepth"]} == paired_paths
    with snapshot(db, strict["revision"], strict["snapshot"], genesis["snapshot"]) as (ids, get):
        readers = authenticate(strict, repo=root.name, commit=rev, tree=tree, files=files, sources=blobs,
                               exclusions=[], tool_hashes=plan["toolHashes"], ids=ids, get=get)
        for path in sorted(paired_paths):
            step, = [s for s in readers[path] if s["plugin"] == "elaborator:datalog-fixture"]
            assert fixture_writer(step, path, blobs, get) == f"datalog.fixture:{sha256(blobs[path]).hexdigest()}:{path}"

    with session(cmd) as rpc:
        params = dict(root=str(root), rev=rev, inventory=True, depth="syntax")
        assert rpc("ingest.verify", **params) == report

        def project(dest, refusal=None):
            raw = json.dumps(dict(selection, snapshot=rpc("rev.get")["snapshot"]))
            result = rpc("checkout.print", commit=report["tree"], dir=str(dest), selection=raw,
                         selectionSha256=sha256(raw.encode()).hexdigest(), refuse=bool(refusal))
            if refusal:
                assert refusal in result["message"] and not dest.exists(), result
            else:
                assert result["files"] == len(source)
                actual = {p.relative_to(dest).as_posix(): p.read_bytes()
                          for p in dest.rglob("*") if p.is_file()}
                assert actual == source

        project(tmp / "projected-rules")
        key = "datalog.fixture.companion:rules/demo/helper.dl"
        original = rpc("object.get", id=key)
        wrong = rpc("object.get", id="datalog.fixture.companion:rules/demo/token.dl")
        sid = steps["rules/demo/helper.expected"]["id"]
        # Replace the companion and its output pin together. The step ID
        # covers the source and read trace, which stay unchanged. Only the
        # writer's sibling check should reject the substituted typed value.
        redirected = replace_string(rpc("object.get", id=sid)["object"],
                                    original["contentId"], wrong["contentId"])
        for ops, reason in (
                ([{"remove": key}], f"missing writer input '{key}'"),
                ([{"put": [key, wrong["object"]]}, {"put": [sid, redirected]}], "wrong fixture companion")):
            keys = [key] if len(ops) == 1 else [key, sid]
            assert rpc("txn.commit", ops=ops, authorizedChanges=keys)["committed"]
            failure = rpc("ingest.verify", refuse=True, **params)
            assert reason in failure["message"], failure
            project(tmp / "refused-rules", reason)
            assert rpc("rev.rollback", target=report["revision"])["committed"]
            assert rpc("rev.get")["snapshot"] == report["snapshot"]

        # Reuse the valid blobs at other paths. An empty fixture still
        # needs its own sibling, and located rows must cite that sibling.
        demo = root / "rules/demo"
        (demo / "orphan.expected").write_bytes(b"")
        for suffix in ("dl", "expected"):
            (demo / f"moved.{suffix}").write_bytes(source[f"rules/demo/token.{suffix}"])
        git("add", ".")
        git("commit", "-qm", "Unpaired and relocated query fixtures")
        rpc("ingest.run", root=str(root), rev="HEAD")
        invalid = rpc("ingest.verify", **(params | {"rev": "HEAD"}))
        for name, reason in (("orphan", "missing input rules/demo/orphan.dl"), ("moved", "wrong rule path")):
            row, = [e for e in invalid["entries"] if e["path"] == f"rules/demo/{name}.expected"]
            step, = [s for s in row["steps"] if s["plugin"] == "elaborator:datalog-fixture"]
            assert step["level"] == "bytes" and not step["outputs"] and reason in step["reason"], step
            assert not row["exactWrite"] and row["writer"] is None


def check(tmp):
    root = tmp / "input"
    rev, tree, expected = fixture(root)
    cmd = [EXE, "--db", tmp / "inventory.db"]
    ingest = [*cmd, "ingest", root, "--rev", rev]
    run = json.loads(subprocess.check_output(ingest))
    cli = json.loads(subprocess.check_output([*ingest, "--verify", "--inventory"]))
    for flag, value in (("--path", ""), ("--allow-shallow", "pkg")):
        bad = subprocess.run([*ingest, "--verify", "--inventory", flag, value, "--json"], capture_output=True)
        assert bad.returncode == 1 and "error" in json.loads(bad.stdout), bad
    with session(cmd) as rpc:
        params = dict(root=str(root), rev=rev, inventory=True)
        report = rpc("ingest.verify", **params)
        assert cli == report and report["ok"] is True and report["problems"] == []
        assert report["repo"] == root.name and report["gitCommit"] == report["commit"] == rev
        assert report["tree"] == tree and report["exclusions"] == ["vendor/"]
        assert report["files"] == report["requiredFiles"] == len(expected)
        assert report["leanVersion"] and report["root"] == run["root"]
        head = rpc("rev.get")
        assert (report["revision"], report["snapshot"]) == (head["rev"], head["snapshot"])
        records = {}

        def check_object(key, content):
            obj = rpc("object.get", id=key)
            assert obj["contentId"] == content and obj["rev"] == head["rev"]
            records[key] = obj["object"]

        for k in ("root", "tool", "census"):
            check_object(report[k], report[k + "Content"])
        tool = report["tool"]
        assert re.fullmatch(r"ingest\.tool:[0-9a-f]{64}", tool)
        tool_sha = tool.removeprefix("ingest.tool:")
        hashes = report["toolHashes"]
        assert hashes[0] == sha256(EXE.read_bytes()).hexdigest()
        assert tool_sha == (hashes[0] if len(hashes) == 1 else sha256("\n".join(hashes).encode()).hexdigest())
        assert report["root"] == f"ingest.root:{root.name}:{tree}:{tool_sha}"
        rows = report["entries"]
        assert [(e["path"], e["mode"], e["gitBlob"], e["sha256"]) for e in rows] == expected
        assert set(report["levels"]) == {"bytes", "syntax", "semantics", "meaning"}
        assert Counter(e["level"] for e in rows) == +Counter(report["levels"])
        assert sum(e["exactWrite"] for e in rows) == report["exactWrites"] == 4
        steps = []
        for row in rows:
            assert row["source"] == f"source:{root.name}:{row['mode']}:{row['gitBlob']}:{row['path']}"
            check_object(row["source"], row["sourceContent"])
            assert row["reason"] and row["exactWrite"] is (row["writer"] is not None)
            if row["writer"] is not None:
                assert row["writer"] in [s["plugin"] for s in row["steps"]]
            for step in row["steps"]:
                check_object(step["id"], step["content"])
                assert step["level"] and step["reason"] and isinstance(step["reads"], list)
                steps.append(step["id"])
                for output in step["outputs"]:
                    check_object(output["id"], output["content"])
        assert len(steps) == len(set(steps)) == run["stepsRun"]
        unknown, = [e for e in rows if e["path"] == "asset.unknown"]
        assert unknown["level"] == "bytes" and unknown["writer"] is None
        strict = rpc("ingest.verify", **params, depth="meaning")
        assert strict["ok"] is False and strict["entries"] == rows and not strict["problems"]
        assert "asset.unknown" in [e["path"] for e in strict["belowDepth"]]
        for bad in ({"path": ""}, {"allowShallow": []}, {"allowShallow": ["pkg"]},
                    {"inventory": "true"}, {"inventory": 1}, {"inventory": None}, {"shallow": True}):
            rpc("ingest.verify", refuse=True, **(params | bad))
        for method in ("ingest.run", "ingest.plan", "ingest.status"):
            rpc(method, refuse=True, **params)

        def reject_change(puts, remove=()):
            ops = [{"put": [key, obj]} for key, obj in puts.items()] + [{"remove": key} for key in remove]
            assert rpc("txn.commit", ops=ops, authorizedChanges=[*puts, *remove])["committed"]
            rpc("ingest.verify", refuse=True, **params)
            restore = rpc("rev.rollback", target=head["rev"])
            assert restore["committed"]
            assert rpc("rev.get")["snapshot"] == report["snapshot"]

        rid, cid = report["root"], report["census"]
        original = records[cid]["census"]
        assert cid == census_id(original)

        def reject_census(entries, extra=None):
            altered = dict(original, entries=entries)
            key = census_id(altered)
            reject_change({key: {"census": altered}, rid: replace_string(records[rid], cid, key), **(extra or {})})

        entries = original["entries"]
        reject_census(entries[1:])
        reject_census([entries[1], *entries[1:]])
        source = unknown["source"]
        reject_census([dict(e, level="meaning") if e["source"] == source else e for e in entries])
        alias = "another-source"
        reject_census([dict(e, source=alias) if e["source"] == source else e for e in entries],
                      {alias: records[source]})
        for edit in (dict(mode="100755"), dict(repo="other"), dict(gitBlob="0" * 40),
                     dict(hex="00", sha256=sha256(b"\x00").hexdigest())):
            reject_change({source: {"source": records[source]["source"] | edit}})
        reject_change({tool: replace_string(records[tool], tool_sha, "0" * 64)})
        reject_change({steps[0]: replace_string(records[steps[0]], tool_sha, "0" * 64)})
        reject_change({rid: replace_string(records[rid], steps[0], steps[1])})
        reject_change({}, [next(k for k in records if k.startswith("ingest.ignore:"))])
        # Re-key both the trace and the root link. The only failing check
        # should be that this walk never described the selected Git tree.
        walk, = [s for e in rows if e["path"] == ".gitignore" for s in e["steps"]
                 if s["plugin"] == "elaborator:data"]
        digest = sha256("".join(sorted(f"{p}\t{m}\n" for p, m, _, _ in expected)).encode()).hexdigest()
        assert walk["reads"] == [dict(kind="walk", prefix="", filter="**", digest=digest)]
        sid = walk["id"]
        stale = "0" * 64
        other = sid[:-64] + sha256(f"w\0\0**\0{stale}\n".encode()).hexdigest()
        reject_change({rid: replace_string(records[rid], sid, other),
                       other: replace_string(records[sid], digest, stale)}, [sid])
        # Leave a same-tree root available, including its census and steps.
        alternate = rid[:-64] + "0" * 64
        hid = f"ingest.head:{root.name}"
        link = rpc("object.get", id=hid)["object"]
        reject_change({alternate: records[rid], hid: replace_string(link, rid, alternate)}, [rid])
        assert rpc("ingest.verify", **params) == dict(report, revision=rpc("rev.get")["rev"])

        # Prove the subtree exists first, so a missing census cannot satisfy the negative control.
        for scope in ({"path": "pkg"}, {"root": str(root / "pkg")}):
            sub = params | scope
            rpc("ingest.run", **{k: v for k, v in sub.items() if k != "inventory"})
            assert rpc("ingest.verify", **(sub | {"inventory": False}))["ok"]
            rpc("ingest.verify", refuse=True, **sub)
        check_header_writer(tmp, rpc)
    check_datalog_fixtures(tmp)


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without -O to enable fixture assertions")
    with tempfile.TemporaryDirectory() as tmpdir:
        check(Path(tmpdir))
    print("PASS strict full-root inventory, identities, depth, scoped header receipts and paired Datalog writers")
