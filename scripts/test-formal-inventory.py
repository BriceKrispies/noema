"""Adversarial tests for the independent full-root auditor."""
from contextlib import closing
import json
from pathlib import Path
import runpy
import sqlite3
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from inventory_audit import git_sources, parse, check_read, active_writer, verified_result
from inventory_evidence import inventory, rank_blockers, root_key
from inventory_store import Reader, digest, nat, require, snapshot, snapshot_hash, source_id, string
from formal_scoring import _writer


class Audit(unittest.TestCase):
    def test_writer_and_rpc_provenance(self):
        envelope = dict(id=1, jsonrpc="2.0", result={})
        self.assertEqual(verified_result(envelope), {})
        for change in (dict(id=True), dict(id=0), dict(jsonrpc="1.0"), dict(error="bad"), dict(extra=1)):
            with self.assertRaises(ValueError):
                verified_result(dict(envelope, **change))
        active = dict(plugin="p", outputs=["member"], level="syntax")
        self.assertTrue(active_writer([active], "p"))
        self.assertFalse(active_writer([], "independent"))
        self.assertFalse(active_writer([active], "other"))
        self.assertFalse(active_writer([dict(active, outputs=[])], "p"))
        self.assertFalse(active_writer([dict(active, level="bytes")], "p"))

    def test_typed_fixture_writer(self):
        path, sibling, sha = "dir/a.expected", "dir/a.dl", digest(b"")
        sources = {path: b"", "dir/b.expected": b"", sibling: b"helper(1).", "dir/b.dl": b"helper(1)."}
        key = f"datalog.fixture:{sha}:{path}"
        ty, relation = "datalog.fixture.Companion", "datalog.fixture.companion:" + sibling
        rule = digest(sources[sibling])

        def value(file, h, binding=False):
            signatures = [(ty, 2)] if not binding else [
                ("datalog.fixture.Binding", 3), ("datalog.fixture.Table", 2), ("source.model.Sequence", 0)]
            table = b"".join(string(t) + b"\0" + nat(n) for t, n in signatures)
            return (b"\x0e\x07" + string(signatures[0][0]) + b"\0\1" + nat(len(signatures)) + table +
                    b"\x0e\3" + string(file) + b"\3" + string(h) + (b"\x0f\x10\x10" if binding else b""))

        objects = {ty: b"\0\0\1" + string("RuleSource") + b"\2\2\2",
                   relation: value(sibling, rule), key: value(sibling, rule, True)}
        outputs = [dict(id=k) for k in (*objects, "datalog.program:" + rule)]
        read = dict(kind="blob", path=sibling, gitBlob="blob")
        fixture = dict(plugin="elaborator:datalog-fixture", level="syntax", outputs=outputs, reads=[read])

        def target(step=fixture, name=path, files=sources, stored=objects):
            return _writer(step, sha, "", name, files, stored.__getitem__)

        self.assertEqual(target(), key)
        self.assertIsNone(target(name="dir/b.expected"))
        self.assertIsNone(target(files={**sources, sibling: b"helper(2)."}))
        for bad in (dict(fixture, reads=[]), dict(fixture, reads=[dict(read, path="dir/b.dl")]),
                    dict(fixture, outputs=outputs + outputs[:1]), dict(fixture, level="meaning")):
            self.assertIsNone(target(bad))
        for i in range(len(outputs)):
            self.assertIsNone(target(dict(fixture, outputs=outputs[:i] + outputs[i+1:])))
        for k, raw in ((ty, objects[ty][:-1]), (relation, b"\x0e\2\1\0\3" + string(rule)),
                       (relation, value("dir/b.dl", rule)), (relation, value(sibling, sha)),
                       (key, value("dir/b.dl", rule, True)), (key, value(sibling, sha, True))):
            self.assertIsNone(target(stored={**objects, k: raw}))

    def test_raw_objects_and_utf8_paths(self):
        data = bytes([0, 127, 128, 255])
        fields = ("repo", "test/é", "100755", "f" * 40)
        key, cid = source_id(fields[0], fields[1], fields[2], fields[3], data)
        self.assertEqual(key, "source:repo:100755:" + fields[3] + ":test/é")
        raw = b"\x0f" + b"".join(string(x) for x in fields + (digest(data),))
        self.assertEqual(cid, digest(raw + b"\x04\x00\x7f\x80\x01\xff\x01"))
        for raw in (b"\x80", b"\x80\x00", b"\xff" * 21):
            with self.assertRaises(ValueError):
                Reader(raw).number()
        for raw in (bytes([6]) + nat(256), bytes([18]) + nat(0xd800)):
            with self.assertRaises(ValueError):
                Reader(b"\x01\x00" + raw).node_value()
        with self.assertRaises(ValueError):
            parse(b'{"answer":false,"answer":true}')

    def test_snapshot_insertion_and_tampering(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "db"
            raw = b"\x07\x01a\x01b"
            cid = digest(raw)
            base = snapshot_hash([("b", cid)])
            head = snapshot_hash([("a", cid), ("b", cid)])
            with closing(sqlite3.connect(path)) as db:
                db.executescript("""
                    CREATE TABLE meta(key,value);
                    INSERT INTO meta VALUES('schema_version','3');
                    CREATE TABLE branches(name,rev);
                    INSERT INTO branches VALUES('main',2);
                    CREATE TABLE objects(content_id,kind,bytes);
                    CREATE TABLE revisions(id,parents,snapshot_id);
                    CREATE TABLE revision_edits(rev,seq,op,n,obj_id,content_id);
                """)
                db.execute("INSERT INTO objects VALUES(?, 'note', ?)", (cid, raw.hex()))
                db.executemany("INSERT INTO revisions VALUES(?,?,?)",
                               [(0, "00", snapshot_hash([])), (1, "0100", base), (2, "0101", head)])
                db.executemany("INSERT INTO revision_edits VALUES(?,?,?,?,?,?)", [
                    (1, 0, "i", 0, "b", cid), (2, 0, "i", 0, "a", cid), (2, 1, "k", 1, None, None)])
                db.commit()
            with snapshot(path, 2, head, base) as (_, get):
                self.assertEqual(get("a"), raw)
                with self.assertRaises(ValueError):
                    get("a", "0" * 64)
            replica = Path(d) / "replica.db"
            with snapshot(path, 2, head, base, copy_to=replica) as (_, original):
                with snapshot(replica, 2, head, base) as (_, duplicate):
                    self.assertEqual(duplicate("a"), original("a"))
                with closing(sqlite3.connect(replica, timeout=0)) as writer:
                    writer.execute("BEGIN IMMEDIATE")
                    writer.execute("UPDATE objects SET bytes='00'")
                    writer.commit()
                self.assertEqual(original("a"), raw)
            with self.assertRaises(FileExistsError), snapshot(path, 2, head, base, copy_to=replica):
                self.fail("reused a nonempty target")
            for rev, pin, genesis in ((1, head, base), (2, base, base), (2, head, head)):
                with self.assertRaises(ValueError), snapshot(path, rev, pin, genesis):
                    self.fail("untrusted anchor")
            for sql in ("UPDATE objects SET kind='type'", "UPDATE objects SET bytes=bytes||' '",
                        "UPDATE objects SET bytes='07'", "UPDATE revisions SET parents='00' WHERE id=2",
                        "UPDATE revision_edits SET obj_id='b' WHERE rev=2 AND seq=0",
                        "UPDATE revision_edits SET seq=4 WHERE rev=2 AND seq=1",
                        "INSERT INTO revision_edits VALUES(3,0,'k',2,NULL,NULL)"):
                with self.subTest(sql=sql), closing(sqlite3.connect(path)) as db:
                    db.execute(sql)
                    db.commit()
                    with self.assertRaises(ValueError), snapshot(path, 2, head, base):
                        self.fail("tampering was accepted")
                    # Restore the independent original before the next mutation.
                    if sql.startswith("UPDATE objects"):
                        db.execute("UPDATE objects SET bytes=?,kind='note'", (raw.hex(),))
                    elif sql.startswith("UPDATE revisions"):
                        db.execute("UPDATE revisions SET parents='0101' WHERE id=2")
                    else:
                        db.execute("DELETE FROM revision_edits WHERE rev>=2")
                        db.executemany("INSERT INTO revision_edits VALUES(?,?,?,?,?,?)", [
                            (2, 0, "i", 0, "a", cid), (2, 1, "k", 1, None, None)])
                    db.commit()

    def test_policy_and_directory_membership(self):
        with tempfile.TemporaryDirectory() as d:
            def git(*cmd):
                return subprocess.check_output(["git", "-C", d, "-c", "user.name=Fixture",
                                                "-c", "user.email=fixture@example.invalid",
                                                "-c", "commit.gpgsign=false", *cmd])
            git("init", "--quiet")
            for path, data in ((".noemaignore", b"out/\n"), ("out/hidden", b"x"),
                               ("src/out/kept", b"y"), ("same", b"y")):
                p = Path(d) / path
                p.parent.mkdir(exist_ok=True, parents=True)
                p.write_bytes(data)
            git("add", "-f", ".")
            git("commit", "-qm", "Inventory fixture")
            sha = git("rev-parse", "HEAD").decode().strip()
            tree, rows, sources, counts = git_sources(d, sha, ["out/"])
            self.assertEqual(set(rows), {".noemaignore", "src/out/kept", "same"})
            self.assertEqual(counts, {"out/": 1})
            for policy in ([], ["out/", "src/"], ["out/", "unused/"], ["out/", "out/"]):
                with self.assertRaises(ValueError):
                    git_sources(d, sha, policy)
            with self.assertRaises(ValueError):
                check_read(("ingest.Read", 1, ["", "**", digest(b"")]), rows, {})

    def test_unclaimed_and_asserted_meaning_stay_open(self):
        for level in ("bytes", "meaning"):
            report = dict(leanVersion="v", entries=[
                dict(path="a", source="s", exactWrite=True, level=level, steps=[])])
            items, result = inventory(report, {"a": b""}, {}, [], [], {"s": "cid"}, None)
            self.assertEqual(result["formallyClosed"], 0)
            self.assertGreater(len(items), 0)
            self.assertIn("no registered reader evidence", [i["openReason"] for i in items.values()])
            with self.assertRaises(ValueError):
                inventory(report, {"a": b""}, {}, [dict(owner="a", kind="effect", statement="call",
                          reason="missing", deps=["unknown"])], [], {"s": "cid"}, None)

    def test_assumption_pin_and_import_visibility(self):
        def module(name, imports, names):
            return dict(module=name, imports=imports, path=name, sha256="sha", commands=[], blockers=[],
                        declarations=[dict(name=n, range=[], kind=1, unsafe=False, typeUses=[],
                                           uses=["shared", "foreign"] if n == "caller" else []) for n in names])
        expected = {"a": module("a", ["b"], ["caller"]), "b": module("b", ["c"], []),
                    "c": module("c", ["b"], ["shared"]), "d": module("d", [], ["shared", "foreign"])}
        expected["c"]["declarations"][0]["kind"] = 7
        expected["d"]["declarations"][0]["kind"] = 6
        report = dict(leanVersion="v", entries=[dict(path=p, source="s", steps=[], exactWrite=True,
                                                     level="meaning") for p in expected])

        def receipt(path, file, *_):
            return {}, file, False, ["Classical.choice"], []

        with patch("inventory_receipts.read_receipts", receipt):
            args = (report, dict.fromkeys(expected, b""), expected, [], [], {"s": "cid"}, None)
            with self.assertRaisesRegex(ValueError, "unapproved receipt assumptions"):
                inventory(*args)
            items, _ = inventory(*args, assumptions=["Classical.choice"])
        caller, = [i for i in items.values() if i["statement"] == "behavior caller"]
        self.assertEqual({i["owner"] for i in items.values() if i["statement"] == "behavior shared"}, {"c", "d"})
        self.assertEqual({items[key]["owner"] for key in caller["deps"]}, {"a", "c"})
        row, = [i for i in items.values() if i["statement"] == "declaration caller"]
        self.assertEqual(row["details"]["unresolvedOrExternal"], ["foreign"])
        self.assertEqual({items[key]["owner"] for key in row["deps"]}, {"a", "c"})

    def test_link_requires_an_authenticated_compiler_owner(self):
        # Identical file hashes do not make two owners interchangeable.
        path = "src/Driver.lean"
        graph = "lean.resolved:x"
        file = dict(module="Driver", path=path, sha256="same", lakeHash="abc", commands=[], imports=[],
                    declarations=[], blockers=["lean/syntax/unparsed command"])
        artifact = dict(sourcePath="/build/" + path, sourceLakeHash="abc")
        member = dict(module="Driver", symbol="initialize_Driver", generatedC={"path": "ir/Driver.c"})
        images = {"lake-image/app": dict(modules=[member], artifactHashes={"ir/Driver.c": artifact})}
        output = dict(id=graph, content="x")
        step = dict(plugin="elaborator:lean-compiler-syntax", outputs=[output], reads=[], id="worker")
        entry = dict(path=path, source="file", steps=[step], exactWrite=True, level="semantics")
        args = (dict(leanVersion="v", entries=[entry]), {path: b""}, {path: file}, [], [],
                {graph: "x", "file": "f", "worker": "w"}, None)

        def run(actual, links=images):
            with patch("inventory_receipts.read_receipts", return_value=({}, actual, False, [], [])):
                return inventory(*args, images=links)[0]

        items = run(file)
        link, = [r for r in items.values() if r["statement"].startswith("linked module ")]
        self.assertEqual((link["owner"], link["objectId"], link["content"]), (path, graph, "x"))
        self.assertTrue(link["openReason"])
        self.assertEqual(link["details"]["compilerBlockers"], file["blockers"])
        for stale in (None, dict(file, path="Driver.lean"), dict(file, sha256="other"),
                      dict(file, imports=["Missing"]), dict(file, module="Other")):
            with self.assertRaisesRegex(ValueError, "stale stored compiler graph"):
                run(stale)
        for tamper in (dict(sourceLakeHash="stale"), dict(sourcePath="Driver.lean")):
            with patch.dict(artifact, tamper), self.assertRaisesRegex(ValueError, "compiler source disagree"):
                run(file)
        for names in ([], ["Other"], ["Driver", "Driver"]):
            with self.assertRaises(ValueError):
                run(file, {"image": dict(images["lake-image/app"],
                                         modules=[dict(member, module=n) for n in names])})
        file["blockers"] = ["lean/unverified-compiler-import/Missing"]
        with self.assertRaisesRegex(ValueError, "stale stored compiler graph"):
            run(file)
        file["blockers"] = []
        step["outputs"] = []
        with self.assertRaisesRegex(ValueError, "stale stored compiler graph"):
            run(file)

    def test_link_policy_selection(self):
        api = runpy.run_path(str(Path(__file__).with_name("check-formal-inventory.py")))
        select = api["link_observations"]
        name = api["EXE"].name
        # Image selection must reject these names before opening any
        # compiler input or performing a native observation.
        self.assertEqual(select([], None, {}, {}), {})
        for names in (["helper"], [name, "../outside"], [name, name.upper()]):
            with self.assertRaises(ValueError):
                select(names, None, {}, {})
        pin = api["link_pins"]
        a = dict(exe="bin/app", modules=[dict(module="Entry", sha256="a")])
        self.assertNotEqual(pin({"image": a}), pin({"image": dict(a, modules=[])}))

    def test_shared_blocker_follows_members_and_cycles(self):
        items = {
            root_key("a"): dict(owner="a", openReason="file", deps=["f"]),
            root_key("b"): dict(owner="b", openReason="file", deps=["f", "g"]),
            "f": dict(owner="b", openReason="used", deps=["h"]),
            "h": dict(owner="b", openReason="used", deps=["f"]),
            "g": dict(owner="b", openReason="unrelated", deps=[]),
        }
        rows = {r["reason"]: r for r in rank_blockers(items, ["a", "b"])}
        self.assertEqual(rows["unrelated"]["affectedFiles"], 1)
        self.assertEqual(rows["used"]["directFiles"], 1)
        self.assertEqual(rows["used"]["affectedFiles"], 2)

    def test_reproducibility_and_delta_are_different_claims(self):
        compare = runpy.run_path(str(Path(__file__).with_name("check-formal-inventory.py")))["compare"]
        row = dict(blob="x", mode="100644", level="meaning", exactWrite=True, open=0)
        a = dict(files=2, paths={"a": row, "gone": row})
        b = dict(files=2, paths={"a": dict(row, open=1), "new": row})
        with self.assertRaises(ValueError):
            compare(a, b, True)
        result = compare(a, b, False)
        self.assertEqual(result["formal"]["lost"], ["a"])
        self.assertEqual(result["added"], ["new"])
        self.assertEqual(result["removed"], ["gone"])


if __name__ == "__main__":
    unittest.main()
