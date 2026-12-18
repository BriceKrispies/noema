"""Canonical revision-3 delta controls. No external tools or retained stores."""
from contextlib import closing
from copy import deepcopy
import os
from pathlib import Path
import runpy
import shutil
import sqlite3
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

from inventory_audit import encode, parse
from inventory_compare import REPORT, link_pins
from inventory_store import apply, digest, history, nat, snapshot_hash, snapshot_view, string
from ownership_delta import (AUTHOR, CURRENT, HISTORICAL, IMAGE, MESSAGE, PATH, _types, additions,
                             producer_records, projection, selected_providers, verify_delta)


def fixture(folder, *, graph_pin=None, policy_pin=None, inputs=CURRENT):
    """Hand-encode one direct input with singleton image and path sequences."""
    before, after = folder / "base.db", folder / "copy.db"
    old = b"\0\0\0"
    ids = {key: digest(old) for key in ("base", "neighbor", "tail")}
    base = snapshot_hash(sorted(ids.items()))
    h = digest(b"pin")
    header = [graph_pin or h, policy_pin or h, base, "c" * 40, "root", h, h]
    image = [h, "artifact:bin", h]
    path = [2, "artifact:o", h, -1, "artifact:o", h, 3, "a", "source:id", h]
    value = header + [[(inputs.image, 0, image + [[(inputs.path, 0, path)]])]]
    sigs = [(inputs.generation, 0, 8), ("source.model.Sequence", 1, 1), (inputs.image, 0, 4), (inputs.path, 0, 10)]
    raw = b"\x0e\x07" + string(inputs.generation) + b"\0\x01\x04"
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
    extra = additions(value, schema=inputs)
    sid = snapshot_hash(sorted((ids | extra).items()))
    with closing(sqlite3.connect(after)) as db:
        db.execute("UPDATE branches SET rev=3")
        db.execute("UPDATE meta SET value='4' WHERE key='clock'")
        meta = (string(AUTHOR) + string(MESSAGE) + b"\x03\x03\x00").hex()
        db.execute("INSERT INTO revisions VALUES (3,'0102',?,?)", (sid, meta))
        db.execute("INSERT INTO revision_edits VALUES (3,0,'k',2,NULL,NULL)")
        for i, (k, cid) in enumerate(sorted(extra.items()), 1):
            b = _types(schema=inputs).get(k, raw)
            db.execute("INSERT INTO objects VALUES (?,?,?)", (digest(b), "type" if b[0] == 0 else "value", b.hex()))
            db.execute("INSERT INTO revision_edits VALUES (3,?,'i',0,?,?)", (i, k, cid))
        db.execute("INSERT INTO revision_edits VALUES (3,5,'k',1,NULL,NULL)")
        db.commit()
    return before, after, ids, value, sid, history_pin


def paired_fixture(root, api, *, legacy=False, inputs=CURRENT):
    """Two real parent/child store pairs. Stub the external source and compiler observations."""
    repo, binary = root / "repo", root / "bin"
    repo.mkdir()
    binary.mkdir()
    host = binary / "host"
    host.write_bytes(b"pin")
    h = digest(b"pin")
    head = snapshot_hash([(key, digest(b"\0\0\0")) for key in ("base", "neighbor", "tail")])
    images = {"lake-image/app": {}}
    graph = encode({})
    policy = dict(repo=repo.name, repositoryPath=str(repo), files=1, tree="t", commit="c" * 40, root="root",
                  foundation=head, exclusions=["corpus/", "docs/", "projects/"], excludedCounts={},
                  assumptions=[], sourceRoles=None, runtimeTrace=None, target={"system": "fixture"},
                  observers=link_pins(images), environment={"env": h}, checker={"checker": h}, models={"x": h},
                  tools=dict(executable=h, compiler=h, catalog=h), toolHashes=[h])
    args = SimpleNamespace(capture=root / "capture-a", out=root / "out-a", other_capture=root / "capture-b",
                           other_out=root / "out-b", report_pins=[], receipt_pins=[], capture_ids=[], repo=repo,
                           role_pin=None, subject=None, host_sha256=None, catalog=None, all_sources=not legacy,
                           source=None, graph_pin=digest(graph), policy_pin=digest(encode(policy)))
    summary = dict(sha256=args.graph_pin, generation=h)
    rpc = dict(snapshot=head, revision=2)
    image_pins = [[h, "artifact:bin", h]]
    answers = [dict(path="a", image="artifact:bin", ordinals=[0, 2, 3])]
    for capture, out in ((args.capture, args.out), (args.other_capture, args.other_out)):
        capture.mkdir()
        out.mkdir()
        before, after, ids, value, sid, history_pin = fixture(
            capture, graph_pin=args.graph_pin, policy_pin=args.policy_pin, inputs=inputs)
        before.rename(capture / "store.db")
        after.rename(out / "store.db")
        report = dict.fromkeys(REPORT, 0)
        report.update(captureId=digest(capture.name.encode()), root="root", policy=policy, policySha256=args.policy_pin,
                      toolHashes=[h], snapshot=head, reportSha256=digest(encode(rpc)), ownership=summary,
                      graphSha256=digest(b"obligations"), importsSha256=h)
        if not legacy:
            report["captureHistorySha256"] = history_pin
        (capture / "report.json").write_bytes(encode(report))
        (capture / "response.json").write_bytes(encode(dict(id=1, jsonrpc="2.0", result=rpc)))
        (capture / "obligations.jsonl").write_bytes(b"obligations")
        (capture / "ownership.json").write_bytes(graph)
        (capture / "link-images.json").write_bytes(encode(images))
        args.report_pins.append(digest(encode(report)))
        args.capture_ids.append(report["captureId"])
        extra = additions(value, schema=inputs)
        key = "ownership.generation:" + args.graph_pin
        revision = dict(rev=3, parents=[2], snapshot=sid, author=AUTHOR, message=MESSAGE,
                        time=3, verification=[], objects=len(ids) + 4)
        commit = dict(committed=True, rev=3, revision=revision, next=["rev.diff", "project.markdown", "query.rdeps"])
        raw = encode(dict(generationObject=key, generationContent=extra[key], complete=False,
                          baseSnapshot=head, commit=commit))
        (out / "commit.json").write_bytes(raw)
        pins = dict(graphSha256=args.graph_pin, policySha256=args.policy_pin, baseSnapshot=head,
                    generationContent=extra[key], snapshot=sid)
        schema = 2 if legacy else 3
        calls, expected, sources = api["expected_queries"](args, value, image_pins, answers, pins, schema=schema)
        (out / "queries.json").write_bytes(encode(expected))
        receipt = dict(schema=schema, complete=False, scope="observed selected-provider inputs", **pins,
                       baseHistorySha256=history_pin, generation=h, commit=policy["commit"], root="root",
                       sourceReport=args.report_pins[-1], roleAuthority=None, host=h, installation=None,
                       additions=extra, commitReceipt=digest(raw), queries=digest(encode(expected)),
                       requests=digest(encode(calls)), sources=sources, images=image_pins, paths=1, reverseQueries=1)
        (out / "receipt.json").write_bytes(encode(receipt))
        args.receipt_pins.append(digest(encode(receipt)))
    subject = SimpleNamespace(binary=binary, exe=host, catalog=None, pin="")
    stubs = dict(Subject=Mock(select=Mock(return_value=subject)), check_images=Mock(), authenticate=Mock(),
                 git_sources=Mock(return_value=("t", {"a": None}, {}, {})), catalog_owners=Mock(),
                 generation=Mock(return_value=(graph, summary)), projection=Mock(return_value=(image_pins, value, answers)),
                 invoke=Mock(side_effect=AssertionError("offline replay launched a host")))
    return args, stubs


class OwnershipStore(unittest.TestCase):
    def test_historical_input_schema_only_replays_pinned_receipt(self):
        api = runpy.run_path(str(Path(__file__).with_name("check-ownership-store.py")))
        with tempfile.TemporaryDirectory() as tmp:
            args, stubs = paired_fixture(Path(tmp).resolve(), api, inputs=HISTORICAL)
            replay = SimpleNamespace(**vars(args), action="replay", report_pin=args.report_pins[0],
                                     receipt_pin=args.receipt_pins[0])
            with patch.dict(api["run"].__globals__, **stubs):
                result = api["run"](replay)
                self.assertEqual(result["inputSchema"], HISTORICAL.path)
                self.assertFalse(result["complete"])
                self.assertTrue(stubs["generation"].call_args.kwargs["historical_inputs"])
                with self.assertRaisesRegex(ValueError, "historical ownership inputs require standalone replay"):
                    api["compare_stores"](args)

    def test_producer_membership_is_independent_of_re_pinned_graph(self):
        h = digest(b"pin")
        names = ["main.o", "other.o", "static.o", "discarded.o"]
        objects = [dict(object=name, sha256=digest(name.encode()), selectedDefinitions=int(i < 2),
                        contributesSections=i < 3) for i, name in enumerate(names)]
        image = dict(exe="bin/app", sha256=h, objects=objects,
                     artifactHashes={r["object"]: dict(sha256=r["sha256"]) for r in objects},
                     selection=dict(providers={name: [[name, i]] if i < 2 else []
                                               for i, name in enumerate(names)},
                                    direct=names, extracted=[], discarded=names[3:]))
        images = {"lake-image/app": image}
        origin = digest(encode(["lake-image/app", image]))
        exe = "artifact:bin/app"
        paths = []
        for i, obj in enumerate(objects[:2]):
            name, content = "artifact:" + obj["object"], obj["sha256"]
            paths.append((PATH, 0, [i + 5, name, content, -1, name, content, i + 7, "unit", "sid", h]))

        def generation(rows):
            # Re-pin the changed projection while retaining the original link observation.
            return [digest(encode(rows)), h, h, "c" * 40, "root", h, h, [(IMAGE, 0, [origin, exe, h, rows])]]

        value = generation(paths)
        raw, producers, records = producer_records(images, value)
        self.assertEqual([digest(s.encode()) for s in raw], [origin])
        cid, fields = producers["ownership.producer:" + origin]
        self.assertEqual(records, [[origin, exe, cid, 2, [["artifact:static.o", objects[2]["sha256"]]]]])
        self.assertEqual([tag for _, tag, _ in fields[-1]], [0, 0, 1])
        produced = [*value, [cid]]
        self.assertIn("ownership.producer:" + origin, additions(produced, producers))
        with self.assertRaisesRegex(ValueError, "ordered producer pins"):
            additions([*value, [h]], producers)
        with self.assertRaisesRegex(ValueError, "missing producer records"):
            additions(produced)
        for changed in (paths[:1], paths + paths[:1], paths[::-1]):
            with self.assertRaisesRegex(ValueError, "producer owner"):
                producer_records(images, generation(changed))
        wrong = deepcopy(paths)
        wrong[0][2][2] = h
        with self.assertRaisesRegex(ValueError, "unobserved provider"):
            producer_records(images, generation(wrong))
        with self.assertRaisesRegex(ValueError, "unbound or repeated producer"):
            producer_records({"lake-image/app": dict(image, objects=objects[:2])}, value)
        api = runpy.run_path(str(Path(__file__).with_name("check-ownership-store.py")))
        args = SimpleNamespace(all_sources=True, source=None)
        inputs = (args, produced, [[origin, exe, h]], [dict(image=exe, path="unit")], {})
        _, expected, _ = api["expected_queries"](*inputs, schema=4, records=records)
        for answer in (expected[0], expected[1]["results"][0]):
            self.assertEqual(answer["producerRecords"], records)
            self.assertIs(answer["complete"], False)
        for schema, evidence in [(4, []), (3, records), (2, records)]:
            with self.assertRaisesRegex(ValueError, "unsupported query receipt"):
                api["expected_queries"](*inputs, schema=schema, records=evidence)

    def test_paired_paths_match_replay_and_exclude_nested_trees(self):
        api = runpy.run_path(str(Path(__file__).with_name("check-ownership-store.py")))
        compare = api["compare_stores"]
        with tempfile.TemporaryDirectory() as tmp:
            args, stubs = paired_fixture(Path(tmp).resolve(), api)
            replay = Mock(wraps=api["run"])
            with patch.dict(compare.__globals__, **stubs, run=replay):
                # Ordinary parent traversal still identifies the same directory.
                spelling = args.out / ".." / args.other_capture.name
                compare(SimpleNamespace(**(vars(args) | dict(other_capture=spelling))))
                self.assertEqual([(call.args[0].capture, call.args[0].out) for call in replay.call_args_list],
                                 [(args.capture, args.out), (args.other_capture, args.other_out)])
                replay.reset_mock()
                # Exercise both discovery orders with otherwise valid copies.
                for key, parent in (("other_out", args.capture), ("out", args.other_capture)):
                    nested = shutil.copytree(getattr(args, key), parent / key)
                    if os.name == "nt" and nested.drive.endswith(":"):
                        nested = Path("\\\\?\\" + str(nested))
                    with self.subTest(key=key), self.assertRaisesRegex(ValueError, "nested retained directories"):
                        compare(SimpleNamespace(**(vars(args) | {key: nested})))
                replay.assert_not_called()

    @unittest.skipUnless(os.name == "posix", "POSIX resolves links before parent traversal")
    def test_paired_paths_reject_lexical_decoy(self):
        api = runpy.run_path(str(Path(__file__).with_name("check-ownership-store.py")))
        compare = api["compare_stores"]
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            args, stubs = paired_fixture(root, api)
            target = root / "physical" / "child"
            target.mkdir(parents=True)
            link = root / "link"
            link.symlink_to(target, target_is_directory=True)
            actual = shutil.copytree(args.other_out, target.parent / args.other_out.name)
            args.other_out = link / ".." / args.other_out.name
            self.assertTrue(actual.samefile(args.other_out))
            self.assertFalse(actual.samefile(os.path.abspath(args.other_out)))
            replay = Mock(side_effect=AssertionError("replayed an unchecked path"))
            with patch.dict(compare.__globals__, **stubs, run=replay):
                with self.assertRaisesRegex(ValueError, "aliased retained directory"):
                    compare(args)
                replay.assert_not_called()

    def test_paired_replay_checks_both_stores_and_ordered_pins(self):
        api = runpy.run_path(str(Path(__file__).with_name("check-ownership-store.py")))
        compare = api["compare_stores"]
        for legacy in (False, True):
            with self.subTest(legacy=legacy), tempfile.TemporaryDirectory() as tmp:
                args, stubs = paired_fixture(Path(tmp).resolve(), api, legacy=legacy)
                with patch.dict(compare.__globals__, **stubs):
                    result = compare(args)
                    self.assertEqual(stubs["generation"].call_count, 2)
                    self.assertEqual(stubs["projection"].call_count, 2)
                    self.assertEqual(result.pop("pairSha256"), digest(encode(result)))
                    self.assertEqual(result["inputs"], [dict(reportPin=r, captureId=c, receiptPin=p)
                        for r, c, p in zip(args.report_pins, args.capture_ids, args.receipt_pins, strict=True)])
                    self.assertEqual(result["historyScope"], "ownership-record-only" if legacy else "capture")
                    for key in ("complete", "independentProductionVerified", "independentObservationVerified"):
                        self.assertIs(result[key], False)
                    with self.assertRaisesRegex(ValueError, "different ownership receipt schema"):
                        compare(SimpleNamespace(**(vars(args) | dict(producers=True, all_sources=True))))
                    for field in ("report_pins", "capture_ids", "receipt_pins"):
                        for values in ([getattr(args, field)[0]] * 2, list(reversed(getattr(args, field)))):
                            with self.subTest(field=field, values=values), self.assertRaises(ValueError):
                                compare(SimpleNamespace(**(vars(args) | {field: values})))
                    with self.assertRaisesRegex(ValueError, "reused retained directory"):
                        compare(SimpleNamespace(**(vars(args) | dict(other_out=args.out))))
                    for name in ("store.db", "queries.json", "commit.json", "receipt.json"):
                        path = args.other_out / name
                        saved = path.read_bytes()
                        path.unlink()
                        path.hardlink_to(args.out / name)
                        with self.subTest(name=name), self.assertRaisesRegex(ValueError, "aliased"):
                            compare(args)
                        path.unlink()
                        path.write_bytes(saved)
                    sidecar = args.other_capture / "store.db-wal"
                    sidecar.hardlink_to(args.out / "store.db")
                    with self.assertRaisesRegex(ValueError, "aliased"):
                        compare(args)
                    sidecar.unlink()
                    with closing(sqlite3.connect(args.other_out / "store.db")) as db:
                        db.execute("UPDATE revisions SET meta='00' WHERE id=3")
                        db.commit()
                    with self.assertRaisesRegex(ValueError, "foreign revision"):
                        compare(args)

    def test_paired_replay_rejects_rebound_and_replaced_components(self):
        api = runpy.run_path(str(Path(__file__).with_name("check-ownership-store.py")))
        compare = api["compare_stores"]
        with tempfile.TemporaryDirectory() as tmp:
            args, stubs = paired_fixture(Path(tmp).resolve(), api)
            with patch.dict(compare.__globals__, **stubs):
                for folder, names in ((args.other_capture, ("ownership.json", "link-images.json", "obligations.jsonl")),
                                      (args.other_out, ("queries.json", "commit.json", "receipt.json"))):
                    for name in names:
                        path = folder / name
                        data = path.read_bytes()
                        path.write_bytes(data + b" ")
                        with self.subTest(name=name), self.assertRaises(ValueError):
                            compare(args)
                        path.write_bytes(data)
                # A different pinned report and its own valid receipt can each replay
                # in isolation. Changing any content beyond the nonce breaks agreement.
                report_path, receipt_path = args.other_capture / "report.json", args.other_out / "receipt.json"
                original = receipt_path.read_bytes()
                for field in ("host", "baseHistorySha256", "requests", "queries", "snapshot", "generation"):
                    changed = dict(parse(original), **{field: digest(b"substitute")})
                    receipt_path.write_bytes(encode(changed))
                    args.receipt_pins[1] = digest(encode(changed))
                    with self.subTest(field=field), self.assertRaises(ValueError):
                        compare(args)
                receipt_path.write_bytes(original)
                report = dict(parse(report_path.read_bytes()), importsSha256=digest(b"other imports"))
                report_path.write_bytes(encode(report))
                args.report_pins[1] = digest(encode(report))
                receipt = dict(parse(receipt_path.read_bytes()), sourceReport=args.report_pins[1])
                receipt_path.write_bytes(encode(receipt))
                args.receipt_pins[1] = digest(encode(receipt))
                with self.assertRaisesRegex(ValueError, "different retained ownership evidence"):
                    compare(args)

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
        names = ["a.c", "a.h", "b.h", "record.py", "M.lean", "lakefile.lean", "lean-toolchain"]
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
                 ["build-config", unit, "source:lakefile.lean"], ["toolchain-pin", unit, "source:lean-toolchain"],
                 ["embedded", unit, "source:a.h"], ["embedded", unit, "source:a.h"]]

        def project(rows, *, nodes=None, full=False, schema=CURRENT):
            graph = dict(subject=subject, observations={origin: rows}, nodes=nodes or {})
            ownership = dict(generation=digest(encode(subject)), sha256=digest(encode(graph)))
            doc = dict(policySha256=h, policy=dict(commit="c"), snapshot=h, ownership=ownership)
            result = projection(doc, rpc, graph, {"image": image}, catalog, schema=schema)
            return result if full else result[2]

        answers = project(edges)
        self.assertEqual([r["ordinals"] for r in answers],
                         [[0, 1, i] for i in range(3, 8)] + [[0, 2, 8, i] for i in range(9, 14)])
        self.assertEqual([(r["provider"], r["relation"], r["path"]) for r in answers
                          if r["relation"] in ("build-config", "toolchain-pin")],
                         [(lean, "build-config", "lakefile.lean"), (lean, "toolchain-pin", "lean-toolchain")])
        for name, changed in (
            ("missing recorder", edges[:4] + edges[5:]),
            ("missing repeated header", edges[:7] + edges[8:]),
            ("reordered headers", edges[:5] + [edges[6], edges[5]] + edges[7:]),
            ("wrong unit", edges[:8] + [["generated-from", lean, direct]] + edges[9:]),
            ("wrong owner", edges[:9] + [["compiled-from", unit, "source:a.c"]] + edges[10:]),
            ("missing config", edges[:10] + edges[11:]),
            ("missing toolchain pin", edges[:11] + edges[12:]),
            ("reordered config", edges[:10] + [edges[11], edges[10]] + edges[12:]),
            ("duplicate config", edges[:10] + edges[10:11] + edges[10:]),
            ("substituted config", edges[:10] + [["build-config", unit, "source:b.h"]] + edges[11:]),
            ("substituted pin", edges[:11] + [["toolchain-pin", unit, "source:b.h"]] + edges[12:]),
            ("spurious native config", edges + [["build-config", direct, "source:lakefile.lean"]]),
            ("missing repeated embed", edges[:-1]),
            ("extra embed", edges + [edges[-1]]),
            ("substituted embed", edges[:-1] + [["embedded", unit, "source:b.h"]]),
        ):
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "different selected input occurrences"):
                project(changed)

        # The same file inputs can result from different directory dependencies.
        # Bind trailing walks even when they do not shift any blob ordinals.
        prefix = "empty/"
        directory = "directory:**/" + prefix
        node = dict(kind="directory", prefix=prefix, content=digest(b""))
        nodes = {directory: node}
        walk = ["compiler-walk", unit, directory]
        catalog["M.lean"]["compilerInputs"].extend([("Walk", 0, [prefix, []])] * 2)
        observed = edges + [walk, walk]
        _, value, file_answers = project(observed, nodes=nodes, full=True)
        self.assertEqual(file_answers, answers)
        typed = value[7][0][2][3]
        self.assertEqual([(CURRENT.relations[tag], fields[6:]) for _, tag, fields in typed[-2:]],
                         [("compiler-walk", [i, prefix, directory, digest(b"")]) for i in (14, 15)])
        self.assertEqual(len(project(edges[:10] + edges[12:], schema=HISTORICAL)), 8)
        for changed in [edges, observed[:-1], observed + [walk], edges[:-1] + [walk, edges[-1], walk]]:
            with self.assertRaisesRegex(ValueError, "different selected input occurrences"):
                project(changed, nodes=nodes)
        with self.assertRaisesRegex(ValueError, "stale selected directory"):
            project(observed, nodes={directory: dict(node, content=h)})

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
