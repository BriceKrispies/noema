"""Black-box controls for strict ingest.verify (WG-7156).

After building noemacli, run lake env python -B scripts/check-inventory-ingest.py.
All mutations go through transactions on a disposable store.
"""
from collections import Counter
from copy import deepcopy
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


EXE = Path(".lake/build/bin", "noema.exe" if os.name == "nt" else "noema").resolve()


def fixture(root):
    root.mkdir()

    def git(*args):
        return subprocess.check_output([
            "git", "-C", root, "-c", "user.name=Fixture", "-c", "user.email=test@example.invalid",
            "-c", "commit.gpgsign=false", "-c", "core.autocrlf=false", *args])

    git("init", "-q", "--object-format=sha1")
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
                return
            assert "error" not in reply, reply
            return reply["result"]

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
                assert row["writer"] in ["independent", *(s["plugin"] for s in row["steps"])]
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
        proc.stdin.close()
        assert proc.wait() == 0


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without -O to enable fixture assertions")
    with tempfile.TemporaryDirectory() as tmpdir:
        check(Path(tmpdir))
    print("PASS strict full-root inventory, identities, depth and rejection controls")
