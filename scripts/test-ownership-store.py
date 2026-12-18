"""Canonical revision-3 delta controls. No external tools or retained stores."""
from contextlib import closing
from copy import deepcopy
from pathlib import Path
import runpy
import shutil
import sqlite3
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

from inventory_audit import encode
from inventory_store import apply, digest, history, nat, snapshot_hash, snapshot_view, string
from ownership_delta import (AUTHOR, GEN, IMAGE, MESSAGE, PATH, _types, additions, projection,
                             selected_providers, verify_delta)


def fixture(folder):
    """Hand-encode one direct input with singleton image and path sequences."""
    before, after = folder / "base.db", folder / "copy.db"
    old = b"\0\0\0"
    ids = {key: digest(old) for key in ("base", "neighbor", "tail")}
    base = snapshot_hash(sorted(ids.items()))
    h = digest(b"pin")
    header = [h, h, base, "c" * 40, "root", h, h]
    image = [h, "artifact:bin", h]
    path = [2, "artifact:o", h, -1, "artifact:o", h, 3, "a", "source:id", h]
    value = header + [[(IMAGE, 0, image + [[(PATH, 0, path)]])]]
    sigs = [(GEN, 0, 8), ("source.model.Sequence", 1, 1), (IMAGE, 0, 4), (PATH, 0, 10)]
    raw = b"\x0e\x07" + string(GEN) + b"\0\x01\x04"
    raw += b"".join(string(name) + nat(tag) + nat(n) for name, tag, n in sigs)
    def texts(xs):
        return b"".join(b"\x03" + string(x) for x in xs)

    raw += b"\x0e" + texts(header) + b"\x0f\x10" + texts(image) + b"\x0f\x11"
    raw += b"\0\x04" + texts(path[1:3]) + b"\0\x01" + texts(path[4:6]) + b"\0\x06" + texts(path[7:])
    with closing(sqlite3.connect(before)) as db:
        db.executescript("""
        CREATE TABLE objects(content_id PRIMARY KEY,kind,bytes);
        CREATE TABLE revisions(id PRIMARY KEY,parents,snapshot_id,meta);
        CREATE TABLE revision_edits(rev,seq,op,n,obj_id,content_id);
        CREATE TABLE meta(key PRIMARY KEY,value);
        CREATE TABLE branches(name,rev,pos);
        INSERT INTO meta VALUES ('schema_version','3'),('clock','3'),('next_proposal','0');
        INSERT INTO branches VALUES ('main',2,0);
        """)
        for name in ("proposals", "deployments", "provenance", "traces", "verification_results", "artifacts"):
            db.execute("CREATE TABLE " + name + "(body)")
        db.execute("INSERT INTO objects VALUES (?,?,?)", (digest(old), "type", old.hex()))
        db.executemany("INSERT INTO revisions VALUES (?,?,?,'')",
                       [(0, "00", snapshot_hash([])), (1, "0100", base), (2, "0101", base)])
        meta = (string("original") + string("ingest") + nat(2) + nat(2) + nat(0)).hex()
        db.execute("UPDATE revisions SET meta=? WHERE id=2", (meta,))
        db.executemany("INSERT INTO revision_edits VALUES (1,?,'i',0,?,?)",
                       [(i, k, cid) for i, (k, cid) in enumerate(sorted(ids.items()))])
        db.execute("INSERT INTO revision_edits VALUES (2,0,'k',3,NULL,NULL)")
        db.commit()
    with snapshot_view(before, 2, base, base, copy_to=after) as (_, _, sql):
        history_pin = digest(encode(history(sql, 2)))
    extra = additions(value)
    sid = snapshot_hash(sorted((ids | extra).items()))
    with closing(sqlite3.connect(after)) as db:
        db.execute("UPDATE branches SET rev=3")
        db.execute("UPDATE meta SET value='4' WHERE key='clock'")
        meta = (string(AUTHOR) + string(MESSAGE) + b"\x03\x03\x00").hex()
        db.execute("INSERT INTO revisions VALUES (3,'0102',?,?)", (sid, meta))
        db.execute("INSERT INTO revision_edits VALUES (3,0,'k',2,NULL,NULL)")
        for i, (k, cid) in enumerate(sorted(extra.items()), 1):
            b = _types().get(k, raw)
            db.execute("INSERT INTO objects VALUES (?,?,?)", (digest(b), "type" if b[0] == 0 else "value", b.hex()))
            db.execute("INSERT INTO revision_edits VALUES (3,?,'i',0,?,?)", (i, k, cid))
        db.execute("INSERT INTO revision_edits VALUES (3,5,'k',1,NULL,NULL)")
        db.commit()
    return before, after, ids, value, sid, history_pin


class OwnershipStore(unittest.TestCase):
    def test_translation_uses_the_pinned_inventory_before_rpc(self):
        inputs = runpy.run_path(str(Path(__file__).with_name("prove-lean-translations.py")))["inventory_inputs"]
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp).resolve()
            store, _, ids, value, _, pin = fixture(folder)
            head = value[2]
            args = SimpleNamespace(db=store, inventory=folder / "report.json", inventory_pin=digest(b"report"),
                                   snapshot=head, foundation=head)
            batch = dict(root="base", commit="c")
            report = dict(policy=dict(commit="c", foundation=head), root="base", snapshot=head,
                          captureHistorySha256=pin)

            def rpc(_, replica, calls):
                self.assertFalse(replica.samefile(store))
                with snapshot_view(replica, 2, head, head, history_pin=report.get("captureHistorySha256")) as view:
                    self.assertEqual(view[0], ids)
                return {}, 2

            # Keep the real read transaction and backup, isolating target selection and native RPC.
            selected = dict(inventorySha256=args.inventory_pin, bindings=[])
            targets, retrieve = Mock(return_value=selected), Mock(side_effect=rpc)
            with patch("inventory_compare._pinned", return_value=report) as pinned, \
                    patch.dict(inputs.__globals__, inventory_targets=targets, retrieve=retrieve,
                               authenticate_records=Mock(return_value={})):
                *_, current = inputs(args, batch, {})
                self.assertEqual(current, dict(selected, captureHistorySha256=pin, historyScope="capture"))
                pinned.assert_called_once_with(args.inventory, args.inventory_pin)
                self.assertIs(targets.call_args.args[3], report)
                with closing(sqlite3.connect(store)) as db:
                    db.execute("UPDATE revisions SET meta='00' WHERE id=2")
                    db.commit()
                with self.assertRaisesRegex(ValueError, "changed capture history"):
                    inputs(args, batch, {})
                retrieve.assert_called_once()
                targets.assert_called_once()
                del report["captureHistorySha256"]
                *_, legacy = inputs(args, batch, {})
                self.assertEqual(legacy, dict(selected, captureHistorySha256=None, historyScope="snapshot-only"))
                self.assertNotIn("captureHistorySha256", report)
                self.assertEqual(retrieve.call_count, 2)
                retrieve.side_effect = None
                retrieve.return_value = ({}, 3)
                with self.assertRaisesRegex(ValueError, "wrong inventory RPC revision"):
                    inputs(args, batch, {})

    def test_capture_binds_the_first_ingest_read_before_verification(self):
        capture = runpy.run_path(str(Path(__file__).with_name("check-formal-inventory.py")))["capture"]
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            before, _, _, value, _, pin = fixture(root)
            folder = root / "capture"
            store = folder / "store.db"

            def verify(*_):
                with closing(sqlite3.connect(store)) as db:
                    db.execute("UPDATE revisions SET meta='00' WHERE id=2")
                    db.commit()
                return {}

            ingest = Mock(run=Mock(side_effect=lambda *a, **kw: shutil.copyfile(before, store)))
            with patch.dict(capture.__globals__, subprocess=ingest, verify=verify):
                head, _, actual = capture(root, "commit", folder)
            self.assertEqual((head, actual), (value[2], pin))
            with self.assertRaisesRegex(ValueError, "changed capture history"):
                with snapshot_view(store, 2, head, head, history_pin=actual):
                    self.fail("accepted a verifier mutation")

    def test_capture_history_checked_before_ownership_backup(self):
        bundle = runpy.run_path(str(Path(__file__).with_name("check-ownership-store.py")))["source_bundle"]
        for change in ("author", "split keep", "schema"):
            with self.subTest(change=change), tempfile.TemporaryDirectory() as tmp:
                folder = Path(tmp).resolve()
                before, _, ids, value, _, pin = fixture(folder)
                store, target = folder / "store.db", folder / "new.db"
                shutil.copyfile(before, store)
                with closing(sqlite3.connect(store)) as db:
                    if change == "author":
                        meta = (string("replaced") + string("ingest") + nat(2) + nat(2) + nat(0)).hex()
                        db.execute("UPDATE revisions SET meta=? WHERE id=2", (meta,))
                    elif change == "split keep":
                        db.execute("UPDATE revision_edits SET n=1 WHERE rev=2")
                        db.execute("INSERT INTO revision_edits VALUES (2,1,'k',2,NULL,NULL)")
                    else:
                        db.execute("ALTER TABLE objects ADD COLUMN padding TEXT")
                    db.commit()
                # All three edits leave the complete snapshot and object hashes unchanged.
                head = value[2]
                with snapshot_view(store, 2, head, head) as (actual, _, sql):
                    self.assertEqual(actual, ids)
                    self.assertNotEqual(digest(encode(history(sql, 2))), pin)
                rpc = dict(snapshot=head, revision=2)
                images = {"lake-image/app": {}}
                policy = dict(repositoryPath=str(folder), repo=folder.name, commit="c", tree="t", files=1,
                              exclusions=["corpus/", "docs/", "projects/"], excludedCounts={}, foundation=head,
                              observers={"lake-image/app": digest(encode({}))})
                report = dict(policy=policy, policySha256="policy", ownership={"sha256": "graph"},
                              snapshot=head, reportSha256=digest(encode(rpc)), captureHistorySha256=pin)
                (folder / "report.json").write_bytes(encode(report))
                (folder / "response.json").write_bytes(encode(dict(id=1, jsonrpc="2.0", result=rpc)))
                (folder / "link-images.json").write_bytes(encode(images))
                args = SimpleNamespace(report_pin=digest(encode(report)), policy_pin="policy", graph_pin="graph")
                # Stub unrelated Git and link evidence. Exercise the real history check and backup.
                with patch.dict(bundle.__globals__, _pinned=Mock(return_value=report), check_images=Mock(),
                                git_sources=Mock(return_value=("t", {"x": None}, {}, {}))):
                    with self.assertRaisesRegex(ValueError, "changed capture history"):
                        bundle(args, folder, folder, None, target)
                self.assertFalse(target.exists())

    def test_replay_rejects_replaced_receipts(self):
        verify = runpy.run_path(str(Path(__file__).with_name("check-ownership-store.py")))["verify_receipts"]
        commit = encode(dict(committed=True))
        for schema in (2, 3):
            with self.subTest(schema=schema), tempfile.TemporaryDirectory() as tmp:
                out = Path(tmp).resolve()
                receipt = dict(schema=schema, commitReceipt=digest(commit), requests=digest(b"requests"))
                pin = digest(encode(receipt))
                (out / "commit.json").write_bytes(commit)
                (out / "receipt.json").write_bytes(encode(receipt))
                self.assertEqual(verify(out, receipt, pin), pin)
                # The replacement agrees with the reconstructed requests but
                # differs from the externally pinned bytes read at startup.
                stale = digest(encode(dict(receipt, requests=digest(b"other requests"))))
                with self.assertRaisesRegex(ValueError, "reconstructed receipt pin mismatch"):
                    verify(out, receipt, stale)
                (out / "commit.json").write_bytes(encode(dict(committed=False)))
                with self.assertRaisesRegex(ValueError, "changed commit receipt"):
                    verify(out, receipt, pin)

    def test_batched_consumer_receipts_preserve_scalar_evidence(self):
        api = runpy.run_path(str(Path(__file__).with_name("check-ownership-store.py")))
        queries = api["expected_queries"]
        pins = {k: digest(k.encode()) for k in ("snapshot", "generationContent", "graphSha256",
                                                "policySha256", "baseSnapshot")}
        value = [None, None, None, "commit", "root", None, "generation"]
        a, b = "artifact:bin/a", "artifact:bin/b"
        images = [["first", a, "sha-a"], ["second", b, "sha-b"]]
        names = [f"p/{i:03}" for i in range(257)]
        rows = [dict(image=a, path=p, ordinals=[0, 1, i + 2]) for i, p in enumerate(reversed(names))]
        rows += [dict(image=b, path=names[0], ordinals=[0, 2, i]) for i in (3, 4)]
        args = SimpleNamespace(all_sources=True, source=None)
        old, scalar, old_names = queries(args, value, images, rows, pins, schema=2)
        calls, expected, sources = queries(args, value, images, rows, pins, schema=3)
        self.assertEqual(old_names, names)
        self.assertEqual(sources, names)
        self.assertEqual(calls[:2], old[:2])
        self.assertEqual(old[2:], [("ownership.consumers", dict(pins, source=p)) for p in names])
        self.assertEqual(calls[2:], [("ownership.consumers", dict(pins, sources=group))
                                     for group in (names[:256], names[256:])])
        self.assertEqual(expected[:2] + [r for chunk in expected[2:] for r in chunk["results"]], scalar)
        self.assertEqual(expected[2]["results"][0], dict(
            pins, generation="generation", root="root", commit="commit", complete=False,
            scope="observed selected-provider inputs", paths=rows[-3:]))
        self.assertNotEqual(digest(encode(old)), digest(encode(calls)))
        self.assertNotEqual(digest(encode(scalar)), digest(encode(expected)))
        args.all_sources = False
        args.source = [names[1]]
        with self.assertRaisesRegex(ValueError, "unsupported query receipt"):
            queries(args, value, images, rows, pins, schema=3)
        args.source *= 2
        with self.assertRaisesRegex(ValueError, "repeated reverse-query"):
            queries(args, value, images, rows, pins, schema=2)

    def test_consumer_batch_byte_limit(self):
        batches = runpy.run_path(str(Path(__file__).with_name("check-ownership-store.py")))["source_batches"]
        path = "π" * (1 << 19)
        self.assertEqual(list(batches([path, "x"])), [[path], ["x"]])
        for invalid in ("", path + "x"):
            with self.assertRaisesRegex(ValueError, "invalid batch source length"):
                list(batches([invalid]))

    def test_original_image_and_recorder_identities(self):
        check = runpy.run_path(str(Path(__file__).with_name("check-ownership-store.py")))["check_images"]
        recorder = dict(recorderPath="scripts/inventory_cc.py", recorderSha256=digest(b"recorder"))
        names = ("noema.exe", "noema-ingest.exe", "noema-lean-index.exe", "noema-lean-batch.exe")
        images = {"lake-image/" + name: dict(
            exe="bin/" + name, sha256=digest(name.encode()), selection=dict(providers={"a.o": [["f", 1]]}),
            artifactHashes={"a.o": dict(nativeCompilation=recorder.copy())}) for name in names}
        cli, worker = "lake-image/noema.exe", "lake-image/noema-ingest.exe"
        policy = dict(target=dict(system="Windows"), checker={"inventory_cc.py": recorder["recorderSha256"]},
                      tools=dict(executable=images[cli]["sha256"]))
        check(images, policy)
        # Equal bytes under a different image or source identity do not bind
        # that identity as the original CLI or the build recorder.
        changed = deepcopy(images)
        changed[worker]["sha256"] = changed[cli]["sha256"]
        check(changed, policy)
        del changed[cli]
        with self.assertRaisesRegex(ValueError, "missing original ingest image"):
            check(changed, policy)
        changed = deepcopy(images)
        changed[worker]["sha256"], changed[cli]["sha256"] = changed[cli]["sha256"], changed[worker]["sha256"]
        with self.assertRaisesRegex(ValueError, "missing original ingest image"):
            check(changed, policy)
        for label, path in (("lake-image/other.exe", "bin/noema-ingest.exe"),
                            ("lake-image/NOEMA.EXE", "bin/NOEMA.EXE"),
                            ("lake-image/other.exe", "elsewhere/other.exe")):
            changed = deepcopy(images)
            changed[label] = dict(changed.pop(worker), exe=path)
            with self.subTest(label=label, path=path), self.assertRaisesRegex(ValueError, "aliased link image"):
                check(changed, policy)
        for key, value in (("recorderPath", "scripts/copy.py"), ("recorderSha256", digest(b"changed"))):
            changed = deepcopy(images)
            changed[worker]["artifactHashes"]["a.o"]["nativeCompilation"][key] = value
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, "wrong build recorder identity"):
                check(changed, policy)

    def test_projection_reconciles_selected_occurrences(self):
        # Equal digests cannot distinguish a substituted path. The depfile and
        # compiler catalog independently specify the expected occurrences.
        h = digest(b"same")
        cwd = Path.cwd() / "checkout"
        names = ["a.c", "a.h", "b.h", "record.py", "M.lean"]
        entries = [dict(path=p, source="id:" + p, mode="100644", sourceContent=h, gitBlob="b" * 40,
                        sha256=h) for p in names]
        external = str(cwd.parent / "external.h")
        build = dict(cwd=str(cwd), recorderPath="record.py", recorderSha256=h,
                     inputs=[dict(path=str(cwd / p), sha256=h) for p in ["a.c", "a.h", external, "b.h", "a.h"]],
                     gitInputs={p: dict(mode="100644", sha256=h) for p in names[:3]}, systemInputs={external: h})
        native = dict(sha256=h, nativeSource=dict(path="a.c", mode="100644", sha256=h), nativeCompilation=build)
        module = dict(module="M", selectedObject="ir/M.c.o", objectCandidates=[dict(object="ir/M.c.o")],
                      generatedC=dict(path="ir/M.c", sha256=h))
        image = dict(exe="app", sha256=h, modules=[module],
                     selection=dict(providers={"a.o": [["f", 1]], "ir/M.c.o": [["g", 2]]}),
                     objects=[dict(object=p, sha256=h) for p in ("a.o", "ir/M.c.o")],
                     artifactHashes={"app": dict(sha256=h), "a.o": native, "ir/M.c": dict(sha256=h),
                                     "ir/M.c.o": dict(sha256=h)})
        catalog = {"M.lean": dict(module="M", compilerInputs=[("Input", 0, ["a.h", h])] * 2)}
        rpc = dict(entries=entries, root="root", tree="t", rootContent=h, toolContent=h)
        subject = dict(policy=h, commit="c", tree="t", revision=2, snapshot=h, root="root", rootContent=h,
                       toolContent=h)
        origin = digest(encode(["image", image]))
        exe, direct, lean, unit = ("artifact:" + p for p in ("app", "a.o", "ir/M.c.o", "ir/M.c"))
        edges = [["image", "generation:root", exe], ["selected-provider", exe, direct],
                 ["selected-provider", exe, lean], ["compiled-from", direct, "source:a.c"],
                 ["build-recorder", direct, "source:record.py"], ["include", direct, "source:a.h"],
                 ["include", direct, "source:b.h"], ["include", direct, "source:a.h"],
                 ["generated-from", lean, unit], ["compiled-from", unit, "source:M.lean"],
                 ["embedded", unit, "source:a.h"], ["embedded", unit, "source:a.h"]]

        def project(rows):
            graph = dict(subject=subject, observations={origin: rows})
            ownership = dict(generation=digest(encode(subject)), sha256=digest(encode(graph)))
            doc = dict(policySha256=h, policy=dict(commit="c"), snapshot=h, ownership=ownership)
            return projection(doc, rpc, graph, {"image": image}, catalog)[2]

        answers = project(edges)
        self.assertEqual([r["ordinals"] for r in answers],
                         [[0, 1, i] for i in range(3, 8)] + [[0, 2, 8, i] for i in range(9, 12)])
        for name, changed in (
            ("missing recorder", edges[:4] + edges[5:]),
            ("missing repeated header", edges[:7] + edges[8:]),
            ("reordered headers", edges[:5] + [edges[6], edges[5]] + edges[7:]),
            ("wrong unit", edges[:8] + [["generated-from", lean, direct]] + edges[9:]),
            ("wrong owner", edges[:9] + [["compiled-from", unit, "source:a.c"]] + edges[10:]),
            ("missing repeated embed", edges[:-1]),
            ("extra embed", edges + [edges[-1]]),
            ("substituted embed", edges[:-1] + [["embedded", unit, "source:b.h"]]),
        ):
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "different selected input occurrences"):
                project(changed)

    def test_no_selected_providers(self):
        for image in ({}, {"selection": {}}, {"selection": {"providers": {"unused.o": []}}}):
            with self.assertRaisesRegex(ValueError, "missing selected-provider observation for image"):
                selected_providers("image", image)

    def test_delta(self):
        with tempfile.TemporaryDirectory() as tmp:
            base, copy, ids, value, sid, pin = fixture(Path(tmp))
            self.assertEqual(verify_delta(base, copy, ids, value, pin), sid)
            with self.assertRaises(ValueError):
                verify_delta(base, base, ids, value, pin)
            for statement in (
                "UPDATE revisions SET meta='00' WHERE id=2",
                "UPDATE revisions SET parents='0101' WHERE id=3",
                "UPDATE revisions SET meta='00' WHERE id=3",
                "UPDATE objects SET bytes='00' WHERE kind='value'",
                "DELETE FROM revision_edits WHERE rev=3 AND seq=2",
                "INSERT INTO verification_results VALUES ('unverified')",
                "INSERT INTO objects VALUES ('stale','type','00')",
                "UPDATE revision_edits SET op='d' WHERE rev=3 AND seq=0",
            ):
                with self.subTest(statement=statement):
                    target = Path(tmp) / "changed.db"
                    shutil.copyfile(copy, target)
                    with closing(sqlite3.connect(target)) as db:
                        db.execute(statement)
                        db.commit()
                    with self.assertRaises(ValueError):
                        verify_delta(base, target, ids, value, pin)
            # The databases still agree and every snapshot hash still matches.
            for path in (base, copy):
                with closing(sqlite3.connect(path)) as db:
                    db.execute("UPDATE revisions SET meta='00' WHERE id=2")
                    db.commit()
            with self.assertRaisesRegex(ValueError, "changed parent or schema"):
                verify_delta(base, copy, ids, value, pin)

    def test_equivalent_edits_are_not_the_recorded_delta(self):
        with tempfile.TemporaryDirectory() as tmp:
            base, copy, ids, value, sid, pin = fixture(Path(tmp))
            for name, replacement in (
                ("split keep", [("k", 1, None, None), ("k", 1, None, None)]),
                ("reinsert", [("d", 1, None, None), ("i", 0, "base", ids["base"]), ("k", 1, None, None)]),
            ):
                with self.subTest(name=name):
                    target = Path(tmp) / "equivalent.db"
                    shutil.copyfile(copy, target)
                    with closing(sqlite3.connect(target)) as db:
                        db.execute("DELETE FROM revision_edits WHERE rev=3 AND seq=0")
                        db.execute("UPDATE revision_edits SET seq=seq+? WHERE rev=3", (len(replacement) - 1,))
                        db.executemany("INSERT INTO revision_edits VALUES (3,?,?,?,?,?)",
                                       [(i, *row) for i, row in enumerate(replacement)])
                        db.commit()
                        edits = db.execute("SELECT seq,op,n,obj_id,content_id FROM revision_edits "
                                           "WHERE rev=3 ORDER BY seq")
                        self.assertEqual(snapshot_hash(apply(sorted(ids.items()), edits)), sid)
                    with self.assertRaisesRegex(ValueError, "not the exact additive revision"):
                        verify_delta(base, target, ids, value, pin)

    def test_parent_bytes_changed_after_backup(self):
        with tempfile.TemporaryDirectory() as tmp:
            base, copy, ids, value, _, pin = fixture(Path(tmp))
            with closing(sqlite3.connect(base)) as db:
                db.execute("UPDATE objects SET bytes='00'")
                db.commit()
            with self.assertRaisesRegex(ValueError, "changed parent object"):
                verify_delta(base, copy, ids, value, pin)


if __name__ == "__main__":
    unittest.main()
