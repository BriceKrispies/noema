"""Adversarial inventory comparison and separate certificate replay fixtures."""
from argparse import Namespace
from contextlib import contextmanager
from copy import deepcopy
import os
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import Mock, patch

import inventory_compare as comparison
from inventory_audit import encode, parse
from inventory_evidence import inventory, key_of, rank_blockers, root_key
from inventory_ownership import generation
from inventory_store import digest, require


class Comparison(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name).resolve()
        repo = root / "repo"
        (repo / ".git").mkdir(parents=True)
        self.before, self.after = (root / name / "report.json" for name in ("first", "second"))
        self.cid = digest(b"source")
        hashes = [digest(b"exe"), digest(b"catalog")]
        self.policy = dict(repo=repo.name, repositoryPath=str(repo), files=1, tree="f" * 40,
                           commit="a" * 40, foundation=digest(b"foundation"), assumptions=[], exclusions=[],
                           sourceRoles=None, runtimeTrace=None,
                           excludedCounts={}, checker={"check.py": digest(b"checker")}, root="root",
                           target={"system": "fixture"}, observers={"git": digest(b"git")},
                           environment={"LANG": digest(b"C")}, models={"test": "open"}, toolHashes=hashes,
                           tools=dict(executable=hashes[0], compiler=digest(b"compiler"), catalog=hashes[1]))
        k = key_of("x", "reconstruction", "exact writer")
        items = {k: dict(owner="x", kind="reconstruction", statement="exact writer", objectId="s",
                         content=self.cid, deps=[], openReason="writer correspondence proof"),
                 root_key("x"): dict(owner="x", kind="semantics", statement="complete file meaning",
                                     objectId="s", content=self.cid, deps=[k], openReason="file correspondence proof")}
        self.lines = b"".join(encode(dict(key=key, **items[key])) + b"\n" for key in sorted(items))
        self.rpc = dict(snapshot=digest(b"snapshot"), root="root", revision=2, tool="worker",
                        toolContent=self.cid, rootContent=self.cid, toolHashes=hashes,
                        entries=[dict(path="x", gitBlob="b" * 40, mode="100644", level="meaning",
                                      source="s", sha256=self.cid, sourceContent=self.cid, exactWrite=True, steps=[])])
        graph, ownership = generation(self.policy, self.rpc, {}, {})
        self.data = dict(policy=self.policy, policySha256=digest(encode(self.policy)), snapshot=self.rpc["snapshot"],
                         root="root", toolHashes=hashes, files=1, levels=dict(bytes=0, syntax=0, semantics=0, meaning=1),
                         exactWrites=1, pluginMeaning=True, reportSha256=digest(encode(self.rpc)),
                         graphSha256=digest(self.lines), importsSha256=digest(b"{}"),
                         paths={"x": dict(blob="b" * 40, mode="100644", level="meaning", exactWrite=True,
                                          open=2, sourceProofs=[], agreements=[], allInputProofs=[])},
                         obligations=2, obligationsByKind=dict(semantics=1, reconstruction=1), openFiles=1,
                         ownership=ownership,
                         evidence=dict(recordedSourceProofs=0, recordedAgreements=0, recordedAssumptions=[]),
                         formallyClosed=0, replayedAllInputProofs=0, blockers=rank_blockers(items, ["x"]))
        self.pins = []
        for report in (self.before, self.after):
            report.parent.mkdir()
            self.pins.append(self.write(report, self.data))
            (report.parent / "response.json").write_bytes(encode(dict(id=1, jsonrpc="2.0", result=self.rpc)))
            (report.parent / "obligations.jsonl").write_bytes(self.lines)
            (report.parent / "store.db").write_bytes(b"fixture")
            (report.parent / "ownership.json").write_bytes(graph)

    def write(self, path, data, nonce=None):
        raw = encode(dict(data, captureId=nonce or digest(path.parent.name.encode())))
        path.write_bytes(raw)
        return digest(raw)

    @contextmanager
    def capture_readers(self):
        @contextmanager
        def checked(store, revision, snapshot, foundation, *, history_pin=None):
            require(history_pin in (None, digest(b"history")), "changed capture history")
            require(revision == 2 and snapshot == self.rpc["snapshot"] and
                    foundation == self.policy["foundation"] and store.read_bytes() == b"fixture",
                    "wrong snapshot")
            yield {"s": self.cid}, None

        git = (self.policy["tree"], {"x": ("100644", "b" * 40)}, {"x": b"source"}, {})
        with patch.object(comparison, "snapshot", checked), patch.object(comparison, "authenticate"), \
                patch.object(comparison, "git_sources", return_value=git):
            yield

    def compare(self, role_pins=(None, None), *, identical=True):
        with self.capture_readers():
            return comparison.bundles(self.before, self.after, self.pins, identical, role_pins)

    def test_shared_inspection_requires_pinned_history_and_census(self):
        inspect = runpy.run_path(str(Path(__file__).with_name("inspect-shared-theorems.py")))["inspect"]
        folder = self.before.parent
        args = Namespace(report=self.before, report_pin=self.pins[0], role_pin=None, module="M",
                         name="x", consumer=["K"], diagnostic=folder / "diagnostic.json",
                         catalog=folder / "catalog", observation=folder / "compiler.json",
                         observation_pin=digest(b"capture"))
        args.catalog.write_bytes(b"catalog")
        args.observation.write_bytes(b"capture")
        args.diagnostic.write_bytes(encode(dict(id=1, jsonrpc="2.0", result={"root": "root"})))
        join = Mock(return_value=dict(diagnosticOnly=True))
        with self.capture_readers(), patch.dict(inspect.__globals__, join_shared_theorems=join):
            with self.assertRaisesRegex(ValueError, "history-bound"):
                inspect(args)
            for history in (b"old", b"history"):
                args.report_pin = self.write(self.before, dict(self.data, captureHistorySha256=digest(history)))
                if history == b"old":
                    with self.assertRaisesRegex(ValueError, "capture history"):
                        inspect(args)
            self.assertEqual(inspect(args)["commit"], self.policy["commit"])
            self.assertEqual(join.call_args.kwargs["catalog_sha256"], self.policy["tools"]["catalog"])
            self.assertEqual(join.call_args.kwargs["target"], ("M", "x"))
            self.assertEqual(join.call_args.kwargs["inventory"], self.rpc)
            (folder / "response.json").write_bytes(encode(dict(id=1, jsonrpc="2.0", result={})))
            with self.assertRaisesRegex(ValueError, "unbound verification"):
                inspect(args)
            join.assert_called_once()

    def test_delta_is_bound_to_both_checked_graphs(self):
        self.assertNotIn("ownership", self.compare())
        policy = dict(self.policy, checker={"check.py": digest(b"new checker")})
        raw, ownership = generation(policy, self.rpc, {}, {})
        (self.after.parent / "ownership.json").write_bytes(raw)
        data = dict(self.data, policy=policy, policySha256=digest(encode(policy)), ownership=ownership)
        self.pins[1] = self.write(self.after, data)
        result = self.compare(identical=False)
        self.assertEqual(result["changed"], [])
        graph = result["ownership"]
        self.assertEqual([graph[k]["reportPin"] for k in ("before", "after")], self.pins)
        self.assertEqual(result["pair"]["reportPins"], self.pins)
        self.assertEqual(graph["after"]["graphSha256"], digest(raw))
        self.assertEqual(graph["occurrences"], [])
        self.assertEqual(graph["sourceEdits"], [])
        self.assertEqual(graph["origins"], [dict(key=("registration",),
                         before=self.data["ownership"]["generation"], after=ownership["generation"])])
        (self.after.parent / "ownership.json").write_bytes((self.before.parent / "ownership.json").read_bytes())
        with self.assertRaisesRegex(ValueError, "ownership graph digest mismatch"):
            self.compare(identical=False)

    @contextmanager
    def certification(self):
        # Exercise both collectors, graph generation, role scoring and their
        # real on-disk formats. Stub the external observations and store.
        files = runpy.run_path(str(Path(__file__).with_name("check-formal-files.py")))
        census, collect = files["CENSUS"]["collect"], files["collect"]
        repo = Path(self.policy["repositoryPath"])
        base = dict(self.policy, assumptions=["Classical.choice", "Quot.sound", "propext"])
        plugin, obj = "elaborator:repository-ignore", "ingest.ignore:" + self.cid
        ids = {"s": self.cid, "reader": digest(b"reader"), obj: digest(b"object")}
        step = dict(id="reader", plugin=plugin, level="meaning", content=ids["reader"],
                    reads=[], outputs=[dict(id=obj, content=ids[obj])])
        entry = dict(self.rpc["entries"][0], writer=plugin, steps=[step])
        rpc = dict(self.rpc, files=1, ok=True, exactWrites=1, levels=self.data["levels"],
                   exclusions=[], leanVersion="v", entries=[entry])
        db = b"SQLite format 3\x00\x10\x00\x01\x01"

        def capture(repo, commit, folder, subject):
            folder.mkdir()
            (folder / "store.db").write_bytes(db)
            (folder / "response.json").write_bytes(encode(dict(id=1, jsonrpc="2.0", result=rpc)))
            return rpc["snapshot"], rpc, digest(b"history")

        @contextmanager
        def checked(store, revision, head, foundation, *, copy_to=None, history_pin=None):
            require(history_pin in (None, digest(b"history")), "changed capture history")
            self.assertEqual((revision, head, foundation, store.read_bytes()),
                             (2, rpc["snapshot"], base["foundation"], db))
            if copy_to:
                copy_to.write_bytes(db)
            yield ids, lambda key, cid: b"object"

        git = (base["tree"], {"x": ("100644", "b" * 40)}, {"x": b"source"}, {})
        readers = dict(git_sources=Mock(return_value=git), snapshot=checked,
                       authenticate=Mock(return_value={"x": [step]}))
        verify = Mock(return_value=rpc)
        checker = Mock(return_value={"worker": digest(b"worker")})
        with patch.dict(census.__globals__, **readers, anchor=Mock(return_value={}), capture=capture,
                        verify=verify, read_inventory=Mock(return_value={}), enumerate_native=Mock(return_value=[])), \
                patch.dict(collect.__globals__, **readers, checker=checker), \
                patch("formal_replay._worker", return_value=[plugin]) as worker:
            args = Namespace(mode="capture", repo=repo, lean=None, subject=None, role_pin=None,
                             pin=digest(encode(base)), out=repo.parent / "inventory")
            captured = census(args, base)
            self.assertEqual(captured["captureHistorySha256"], digest(b"history"))
            self.assertEqual(captured["historyScope"], "capture")
            inventory_pin = captured["sha256"]
            config = dict(version=2, inventory=base, claims={"x": {"model": "literalExclusions"}},
                          checker=checker.return_value, requiredSha256=digest(b"x\n"))
            policy = repo.parent / "formal-policy.json"
            policy.write_bytes(encode(config))
            args = Namespace(mode="certify", repo=repo, lean=None, subject=None, role_pin=None, policy=policy,
                             pin=digest(encode(config)), out=repo.parent / "certificates",
                             capture=args.out, inventory_report_pin=inventory_pin)
            yield collect, args, verify, worker, checker

    def test_certify_replays_without_modifying_the_inventory(self):
        with self.certification() as (collect, args, verify, worker, _):
            def contents():
                return {p.name: p.read_bytes() for p in args.capture.iterdir()}
            before = contents()
            result = collect(args)
            self.assertEqual(result["inventoryLayout"], "separate")
            self.assertEqual(result["inventorySha256"], args.inventory_report_pin)
            self.assertEqual(result["closedPaths"], ["x"])
            self.assertEqual(result["replayedAllInputProofs"], 0)
            self.assertEqual({p.name for p in args.out.iterdir()}, {"formal.json", "formal.jsonl"})
            with self.assertRaisesRegex(ValueError, "new formal output"):
                collect(args)
            args.mode, args.report_pin = "replay", result["sha256"]
            del args.inventory_report_pin
            self.assertEqual(collect(args), result)
            self.assertEqual(verify.call_count, 2)
            for call in verify.call_args_list:
                cmd, folder, replay, _ = call.args
                self.assertTrue(replay)
                self.assertEqual(folder, args.capture)
                self.assertNotEqual(cmd[2], args.capture / "store.db")
            self.assertEqual(worker.call_count, 2)
            self.assertEqual(contents(), before)
            # A pinned separate summary must not be replayable through the
            # combined path, even with all the original files copied alongside.
            combined = Namespace(**dict(vars(args), out=args.out.parent / "combined", capture=None,
                                        mode="capture"))
            original = collect(combined)
            self.assertNotIn("inventoryLayout", original)
            combined.mode, combined.report_pin = "replay", original["sha256"]
            self.assertEqual(collect(combined), original)
            for name in ("formal.json", "formal.jsonl"):
                (args.capture / name).write_bytes((args.out / name).read_bytes())
            with self.assertRaisesRegex(ValueError, "wrong formal inventory layout"):
                collect(Namespace(**dict(vars(args), out=args.capture, capture=None)))

    def test_challenge_reads_the_separate_pair_and_original_store(self):
        with self.certification() as (collect, args, _, worker, checker):
            result = collect(args)
            args.mode, args.producer = "observe", args.out.parent / "seal"
            batch = dict(policy=args.pin, report=result["sha256"], root=result["root"], commit=result["commit"],
                         tasks=[dict(id="probe", path="x", inputs=[], changes=["original"])])
            challenge = runpy.run_path(str(Path(__file__).with_name("challenge-formal-files.py")))
            observe = challenge["observe"]
            readers = {name: collect.__globals__[name] for name in ("snapshot", "authenticate", "git_sources")}
            census = collect.__globals__["CENSUS"]["collect"].__globals__
            with patch.dict(challenge["FILES"], checker=checker, CENSUS=census), \
                    patch.dict(observe.__globals__, **readers, _worker=worker):
                expected = {"probe": [[], [True]]}
                self.assertEqual(observe(batch, args), expected)
                with self.assertRaisesRegex(ValueError, "wrong formal inventory layout"):
                    observe(batch, Namespace(**dict(vars(args), capture=None)))
                for root in (args.capture, args.out):
                    with self.assertRaisesRegex(ValueError, "producer seal overlaps"):
                        observe(batch, Namespace(**dict(vars(args), producer=root / "seal")))
                args.mode = "judge"
                self.assertEqual(observe(batch, args), expected)
                (args.out / "formal.jsonl").write_bytes(b"stale")
                with self.assertRaisesRegex(ValueError, "changed formal table"):
                    observe(batch, args)

    def test_certify_refuses_changed_pins_and_submitted_evidence(self):
        with self.certification() as (collect, args, verify, worker, checker):
            with self.assertRaisesRegex(ValueError, "pin mismatch"):
                collect(Namespace(**dict(vars(args), inventory_report_pin=self.pins[0])))
            checker.side_effect = [{}]
            with self.assertRaisesRegex(ValueError, "formal verifier"):
                collect(args)
            checker.side_effect = None
            policy = args.policy.read_bytes()
            changed = parse(policy)
            changed["claims"]["x"]["proof"] = "producer"
            args.policy.write_bytes(encode(changed))
            with self.assertRaisesRegex(ValueError, "pin mismatch"):
                collect(args)
            args.policy.write_bytes(policy)
            verify.assert_not_called()
            report = args.capture / "report.json"
            doc = parse(report.read_bytes())
            changed = dict(doc, policySha256=digest(b"other inventory"))
            args.inventory_report_pin = self.write(report, changed, doc["captureId"])
            with self.assertRaisesRegex(ValueError, "wrong replay policy"):
                collect(args)
            for change in (dict(formallyClosed=1), dict(replayedAllInputProofs=1),
                           dict(paths={"x": dict(doc["paths"]["x"], allInputProofs=["fake"])})):
                args.inventory_report_pin = self.write(report, dict(doc, **change), doc["captureId"])
                with self.subTest(change=change), self.assertRaisesRegex(ValueError, "pinned report changed"):
                    collect(args)
            args.inventory_report_pin = self.write(report, doc, doc["captureId"])
            obligations = args.capture / "obligations.jsonl"
            obligations.write_bytes(obligations.read_bytes() + b'{"proof":true}\n')
            with self.assertRaisesRegex(ValueError, "trailing obligations"):
                collect(args)
            worker.assert_not_called()
            self.assertFalse(args.out.exists())

    def test_certify_refuses_prior_outputs_database_sidecars_and_aliases(self):
        with self.certification() as (collect, args, verify, worker, _):
            for name in ("formal.json", "formal.jsonl", "store.db-wal", "store.db-shm", "store.db-journal"):
                path = args.capture / name
                path.write_bytes(b"prior")
                with self.subTest(name=name), self.assertRaisesRegex(ValueError, "prior formal|unsettled"):
                    collect(args)
                self.assertEqual(path.read_bytes(), b"prior")
                path.unlink()
            db = args.capture / "store.db"
            original = db.read_bytes()
            db.write_bytes(original[:18] + b"\x02\x02")
            with self.assertRaisesRegex(ValueError, "rollback-mode"):
                collect(args)
            db.write_bytes(original)
            for out in (args.capture, args.capture / "nested", args.repo / "nested", self.after.parent):
                with self.subTest(out=out), self.assertRaisesRegex(ValueError, "overlaps|new formal"):
                    collect(Namespace(**dict(vars(args), out=out)))
            if os.name == "nt":
                for root in (args.capture, args.repo):
                    alias = Path("\\\\?\\" + str(root))
                    self.assertTrue(alias.samefile(root))
                    with self.assertRaisesRegex(ValueError, "overlaps"):
                        collect(Namespace(**dict(vars(args), out=alias / "nested")))
            alias = args.out.with_suffix(".alias")
            alias.hardlink_to(db)
            with self.assertRaisesRegex(ValueError, "linked or irregular"):
                collect(args)
            verify.assert_not_called()
            worker.assert_not_called()
            self.assertFalse(args.out.exists())

    def test_role_authority_is_independent_of_both_report_pins(self):
        record = dict(mode="100644", sha256=self.cid, roles=["authored"],
                      basis=dict(authored=dict(path="x", sha256=self.cid)))
        manifest = dict(schema=1, configurationSha256=self.data["policySha256"], products=[],
                        release=["x"], sources=dict(x=record))
        pin = digest(encode(manifest))
        policy = dict(self.policy, sourceRoles=manifest)
        raw, ownership = generation(policy, self.rpc, {}, {}, pin)
        data = dict(self.data, policy=policy, policySha256=digest(encode(policy)), ownership=ownership)
        for path in (self.before, self.after):
            (path.parent / "ownership.json").write_bytes(raw)
        self.pins[:] = [self.write(p, data) for p in (self.before, self.after)]
        with self.assertRaisesRegex(ValueError, "independent role pin"):
            self.compare()
        self.assertTrue(self.compare((pin, pin))["identical"])
        ownership["releaseComplete"] = True
        self.pins[:] = [self.write(p, data) for p in (self.before, self.after)]
        with self.assertRaisesRegex(ValueError, "wrong role summary"):
            self.compare((pin, pin))

    def test_link_evidence_requires_complete_membership(self):
        images = {"lake-image/test": {"modules": [{"module": "App.Main"}]}}
        pins = comparison.link_pins(images)
        policy = dict(self.policy, observers=pins)
        path = self.before.parent / "link-images.json"
        path.write_bytes(encode(images))
        self.assertEqual(len(comparison._linked_rows(path.parent, policy)), 1)
        with self.assertRaisesRegex(ValueError, "missing linked module obligation"):
            comparison._graph(path.with_name("obligations.jsonl"), dict(self.data, policy=policy),
                              {"s": self.cid}, self.rpc)
        path.write_bytes(encode({"lake-image/test": {"modules": []}}))
        with self.assertRaisesRegex(ValueError, "unbound link evidence"):
            comparison._linked_rows(path.parent, policy)

    def test_matching_reports_cannot_substitute_unclassified_source_content(self):
        graph = parse((self.before.parent / "ownership.json").read_bytes())
        graph["nodes"]["source:x"]["content"] = digest(b"other object")
        raw = encode(graph)
        data = dict(self.data, ownership=dict(self.data["ownership"], sha256=digest(raw)))
        for path in (self.before, self.after):
            (path.parent / "ownership.json").write_bytes(raw)
        self.pins[:] = [self.write(path, data) for path in (self.before, self.after)]
        with self.assertRaisesRegex(ValueError, "stale ownership endpoint"):
            self.compare()

    def test_reader_dependencies_follow_regular_hits_only(self):
        reads = [dict(kind="blob", path="link", mode="", gitBlob=""),
                 dict(kind="blob", path="file", mode="100644", gitBlob="b" * 40)]
        step = dict(id="step", plugin="test", reads=reads, outputs=[])
        entries = [dict(self.rpc["entries"][0], source=p, path=p, mode=mode, steps=[step] if p == "x" else [])
                   for p, mode in (("x", "100644"), ("link", "120000"), ("file", "100644"))]
        rpc = dict(leanVersion="v", entries=entries)
        sources = {r["path"]: b"" for r in entries}
        ids = {p: self.cid for p in [*sources, "step"]}
        items, summary = inventory(rpc, sources, {}, [], [], ids, None)
        paths = {p: dict(open=sum(i["owner"] == p for i in items.values()), sourceProofs=[], agreements=[])
                 for p in sources}
        path = self.before.parent / "obligations.jsonl"

        def verify():
            raw = b"".join(encode(dict(key=k, **items[k])) + b"\n" for k in sorted(items))
            path.write_bytes(raw)
            doc = dict(summary, policy=self.policy, paths=paths, graphSha256=digest(raw),
                       blockers=rank_blockers(items, paths))
            comparison._graph(path, doc, ids, rpc)

        verify()
        for deps in ([], [root_key("link")], sorted([root_key("link"), root_key("file")])):
            items[key_of("x", "buildDependency", "reader test")]["deps"] = deps
            with self.subTest(deps=deps), self.assertRaisesRegex(ValueError, "reader obligation"):
                verify()

    def test_capture_history_versions(self):
        self.assertEqual(self.compare()["captureHistorySha256"], [None, None])
        for value in (None, False, "wrong", "A" * 64):
            self.pins[1] = self.write(self.after, dict(self.data, captureHistorySha256=value))
            with self.subTest(value=value), self.assertRaisesRegex(ValueError, "invalid capture history pin"):
                self.compare()
        pin = digest(b"history")
        current = dict(self.data, captureHistorySha256=pin)
        self.pins[1] = self.write(self.after, current)
        with self.assertRaisesRegex(ValueError, "clean inventory reports disagree"):
            self.compare()
        self.assertEqual(self.compare(identical=False)["captureHistorySha256"], [None, pin])
        self.pins[0] = self.write(self.before, current)
        self.assertEqual(self.compare()["captureHistorySha256"], [pin, pin])
        self.pins[1] = self.write(self.after, dict(current, captureHistorySha256=digest(b"other")))
        with self.assertRaisesRegex(ValueError, "changed capture history"):
            self.compare(identical=False)

    def test_legacy_replay_preserves_snapshot_only_scope(self):
        with self.certification() as (collect, args, _, _, _):
            report = args.capture / "report.json"
            doc = parse(report.read_bytes())
            self.assertEqual(doc.pop("captureHistorySha256"), digest(b"history"))
            pin = self.write(report, doc, doc["captureId"])
            replay = Namespace(mode="replay", repo=args.repo, lean=None, subject=None, role_pin=None,
                               out=args.capture, pin=doc["policySha256"], report_pin=pin)
            result = collect.__globals__["CENSUS"]["collect"](replay, doc["policy"])
            self.assertIsNone(result["captureHistorySha256"])
            self.assertEqual(result["historyScope"], "snapshot-only")
            self.assertEqual(result["sha256"], pin)
            self.assertEqual(report.read_bytes(), encode(doc))

    def test_pair_identifies_the_ordered_reports_even_when_content_matches(self):
        first = self.compare()
        witness = dict(scope="separately retained reports", reportPins=self.pins.copy())
        self.assertEqual(first["pair"], dict(witness, sha256=digest(encode(witness))))
        self.assertEqual(self.compare(identical=False)["pair"], first["pair"])

        self.before, self.after = self.after, self.before
        self.pins.reverse()
        reversed_pair = self.compare()
        self.assertEqual(reversed_pair["sha256"], first["sha256"])
        self.assertEqual(reversed_pair["pair"]["reportPins"], list(reversed(witness["reportPins"])))
        self.assertNotEqual(reversed_pair["pair"]["sha256"], first["pair"]["sha256"])

        # A replacement nonce distinguishes reports without witnessing another ingest.
        self.pins[1] = self.write(self.after, self.data, digest(b"replacement"))
        replacement = self.compare()
        self.assertEqual(replacement["sha256"], first["sha256"])
        self.assertEqual(replacement["pair"]["scope"], witness["scope"])
        self.assertEqual(replacement["pair"]["reportPins"], self.pins)
        self.assertNotEqual(replacement["pair"]["sha256"], reversed_pair["pair"]["sha256"])

    @contextmanager
    def paired_commands(self, fault=None, *, images=None):
        coordinator = runpy.run_path(str(Path(__file__).with_name("check-formal-inventory.py")))["capture_pair"]
        root = self.before.parent.parent
        policy = root / "policy.json"
        policy.write_bytes(encode(self.policy))
        args = Namespace(repo=Path(self.policy["repositoryPath"]), out=root / (fault or "pair"),
                         policy=policy, pin=self.data["policySha256"], lean=Path("lean"), subject=None, role_pin=None)
        history = digest(b"history")

        def launch(cmd, *, stdout, stderr):
            self.assertEqual(cmd[3], "capture")
            self.assertEqual(cmd[cmd.index("--pin") + 1], args.pin)
            self.assertEqual(Path(cmd[cmd.index("--policy") + 1]).read_bytes(), policy.read_bytes())
            folder = Path(cmd[cmd.index("--out") + 1])
            folder.mkdir()
            if fault == "partial" and folder.name == "second":
                stderr.write(b"partial capture")
                (folder / "store.db").write_bytes(b"unfinished")
                return Namespace(returncode=1)
            for artifact in comparison.ARTIFACTS:
                if artifact != "report.json":
                    (folder / artifact).write_bytes((self.before.parent / artifact).read_bytes())
            (folder / "ingest.json").write_bytes(b"{}")
            (folder / "verify.err").write_bytes(b"")
            (folder / "store.db.ingest.lock").write_bytes(b"")
            # The mock replay authenticates logical agreement. Physical stores
            # may have different layouts and must be sealed independently.
            (folder / "store.db").write_bytes(folder.name.encode())
            if any(k.startswith(comparison.LINK_PREFIX) for k in self.policy["observers"]):
                (folder / "link-images.json").write_bytes(encode(images or {}))
            if fault == "sidecar":
                (folder / "store.db-wal").write_bytes(b"unexpected")
            if fault == "reuse" and folder.name == "first":
                (args.out / "second").mkdir()
            if fault == "replace" and folder.name == "second":
                (args.out / "first.argv.json").write_bytes(b"[]")
            doc = dict(self.data, captureHistorySha256=history)
            if fault == "comparison" and folder.name == "second":
                doc["importsSha256"] = digest(b"other")
            pin = self.write(folder / "report.json", doc, digest(b"shared") if fault == "id" else None)
            stdout.write(encode(dict(sha256=digest(b"wrong") if fault == "report" else pin,
                                     captureHistorySha256=None if fault == "history" else history,
                                     historyScope="capture")))
            return Namespace(returncode=0)

        process = Mock(run=Mock(side_effect=launch))
        replay = Mock(return_value={})
        # Keep the real ordered comparison and report authentication. Isolate native and compiler work.
        with patch.dict(coordinator.__globals__, subprocess=process, collect=replay), patch.object(comparison, "_verify"):
            yield coordinator, args, process.run, replay

    def test_coordinator_requires_two_fresh_launches_and_full_replay(self):
        with self.paired_commands() as (coordinate, args, run, replay):
            result = coordinate(args)
            self.assertEqual(result["schema"], 2)
            self.assertEqual(run.call_count, 2)
            self.assertEqual(replay.call_count, 2)
            pins = [row["reportSha256"] for row in result["launches"]]
            self.assertEqual([row["directory"] for row in result["launches"]], ["first", "second"])
            for row, call in zip(result["launches"], run.call_args_list, strict=True):
                self.assertEqual(row["exitCode"], 0)
                self.assertEqual(row["commandSha256"], digest(encode(call.args[0])))
                folder = args.out / row["directory"]
                self.assertEqual(row["artifactSha256"], {p.name: digest(p.read_bytes()) for p in folder.iterdir()})
                self.assertEqual(row["artifactSha256"]["report.json"], row["reportSha256"])
            first, second = result["launches"]
            self.assertNotEqual(first["artifactSha256"]["store.db"], second["artifactSha256"]["store.db"])
            self.assertEqual([c.args[0].report_pin for c in replay.call_args_list], pins)
            self.assertTrue(all(c.args[0].mode == "replay" and c.kwargs["return_inventory"]
                                for c in replay.call_args_list))
            self.assertEqual(result["comparison"]["pair"]["reportPins"], pins)
            self.assertEqual(result["comparison"]["captureHistorySha256"], [digest(b"history")] * 2)
            self.assertIs(result["independentObservationVerified"], False)
            self.assertIs(result["complete"], False)
            receipt = (args.out / "pair.json").read_bytes()
            self.assertEqual(result.pop("receiptSha256"), digest(receipt))
            self.assertEqual(encode(result), receipt)
            with self.assertRaisesRegex(ValueError, "new, unaliased"):
                coordinate(args)
            self.assertEqual(run.call_count, 2)
            self.assertEqual((args.out / "pair.json").read_bytes(), receipt)

    def test_coordinator_rechecks_the_first_capture_after_the_second_replay(self):
        self.policy["observers"][comparison.LINK_PREFIX + "noema.exe"] = digest(b"image")
        self.data["policySha256"] = digest(encode(self.policy))
        for name in ("store.db", "response.json", "ownership.json", "obligations.jsonl",
                     "ingest.json", "link-images.json", "store.db-journal"):
            with self.subTest(name=name), self.paired_commands(name) as (coordinate, args, _, replay):
                def tamper(options, policy, *, return_inventory):
                    if options.out.name == "second":
                        path = args.out / "first" / name
                        if name == "store.db-journal":
                            path.write_bytes(b"unexpected")
                        else:
                            # Keep inode, length and timestamp. A stat check cannot detect this.
                            old = path.stat()
                            data = path.read_bytes()
                            path.write_bytes(bytes([data[0] ^ 1]) + data[1:])
                            os.utime(path, ns=(old.st_atime_ns, old.st_mtime_ns))
                            self.assertTrue(os.path.samestat(old, path.stat()))
                    return {}

                replay.side_effect = tamper
                reason = ("unexpected paired capture file set" if name.endswith("-journal")
                          else "changed paired capture evidence")
                with self.assertRaisesRegex(ValueError, reason):
                    coordinate(args)
                self.assertEqual(replay.call_count, 2)
                self.assertFalse((args.out / "pair.json").exists())
                self.assertEqual(parse((args.out / "failure.json").read_bytes())["stage"], "compare")

    def test_coordinator_retains_failures_without_agreement(self):
        for fault, stage, count, reason in (
            ("policy", "policy", 0, "pin mismatch"),
            ("report", "first", 1, "external report pin mismatch"),
            ("history", "first", 1, "different capture policy or history"),
            ("sidecar", "first", 1, "unexpected paired capture file set"),
            ("reuse", "second", 1, "capture directory already exists"),
            ("partial", "second", 2, "second capture exited 1"),
            ("id", "compare", 2, "capture ID reused"),
            ("comparison", "compare", 2, "clean inventory reports disagree"),
            ("replace", "compare", 2, "changed paired capture evidence"),
        ):
            with self.subTest(fault=fault), self.paired_commands(fault) as (coordinate, args, run, _):
                if fault == "policy":
                    args.pin = digest(b"wrong")
                with self.assertRaisesRegex(ValueError, reason):
                    coordinate(args)
                self.assertEqual(run.call_count, count)
                self.assertFalse((args.out / "pair.json").exists())
                failure = parse((args.out / "failure.json").read_bytes())
                self.assertEqual(failure["stage"], stage)
                if fault == "partial":
                    self.assertEqual(len(failure["launches"]), 1)
                    self.assertTrue((args.out / "first/report.json").is_file())
                    self.assertEqual((args.out / "second.stderr").read_bytes(), b"partial capture")
                    self.assertEqual((args.out / "second/store.db").read_bytes(), b"unfinished")

    def handoff_fixture(self, *, linked=True):
        """Use the real coordinator seals. The ownership checker has separate SQLite controls."""
        api = runpy.run_path(str(Path(__file__).with_name("check-ownership-handoff.py")))
        exe, sha = "bin/noema", self.policy["tools"]["executable"]
        image = dict(exe=exe, sha256=sha, artifactHashes={}, selection=dict(providers={"a.o": ["start"]}))
        label = comparison.LINK_PREFIX + "noema"
        images = {label: image} if linked else {}
        self.policy["observers"].update(comparison.link_pins(images))
        self.data["policySha256"] = digest(encode(self.policy))
        with self.paired_commands(images=images) as (coordinate, inputs, _, _):
            pair = coordinate(inputs)
        args = Namespace(pair=inputs.out, pair_pin=pair["receiptSha256"], repo=inputs.repo, role_pin=None,
                         first=inputs.out.parent / "copy-a", second=inputs.out.parent / "copy-b",
                         receipt_pins=[], subject=None, host_sha256=None, catalog=None)
        origin, target = digest(encode([label, image])), "artifact:" + exe
        producers = [[origin, target, digest(b"producer"), 1, [["artifact:section", digest(b"section")]]]]
        checked = dict(historyScope="capture", baseHistorySha256=digest(b"history"),
                       baseSnapshot=self.data["snapshot"], graphSha256=self.data["ownership"]["sha256"],
                       policySha256=inputs.pin, producerRecords=producers, reverseQueries=2)
        for out, launch in zip((args.first, args.second), pair["launches"], strict=True):
            out.mkdir()
            (out / "store.db").write_bytes(out.name.encode())
            (out / "commit.json").write_bytes(b"commit")
            (out / "queries.json").write_bytes(b"queries")
            raw = encode(dict(checked, schema=4, sourceReport=launch["reportSha256"], sources=["a", "b"],
                              images=[[origin, target, sha]], queries=digest(b"queries"), commitReceipt=digest(b"commit")))
            (out / "receipt.json").write_bytes(raw)
            args.receipt_pins.append(digest(raw))
        return api, args, checked

    def test_handoff_binds_both_launches_and_all_selected_inputs(self):
        api, args, checked = self.handoff_fixture()
        with patch.dict(api["STORE"], compare_stores=Mock(return_value=checked)):
            result = api["handoff"](args)
            submitted = api["STORE"]["compare_stores"].call_args.args[0]
            self.assertTrue(submitted.producers and submitted.all_sources and submitted.source is None)
            self.assertEqual((submitted.capture, submitted.other_capture), (args.pair / "first", args.pair / "second"))
            self.assertEqual(submitted.receipt_pins, args.receipt_pins)
            self.assertEqual(result["ownership"]["producerRecords"], checked["producerRecords"])
            self.assertIs(result["complete"], False)
            self.assertEqual(result.pop("handoffSha256"), digest(encode(result)))
            with self.assertRaisesRegex(ValueError, "wrong external pin"):
                api["handoff"](Namespace(**(vars(args) | dict(receipt_pins=args.receipt_pins[::-1]))))

            original = (args.second / "receipt.json").read_bytes()
            for changes in (dict(schema=2), dict(schema=3), dict(sources=["a"]),
                            dict(images=[["other", "artifact:bin/noema", digest(b"wrong")]])):
                raw = encode(dict(parse(original), **changes))
                (args.second / "receipt.json").write_bytes(raw)
                pins = [args.receipt_pins[0], digest(raw)]
                with self.subTest(changes=changes), self.assertRaises(ValueError):
                    api["handoff"](Namespace(**(vars(args) | dict(receipt_pins=pins))))

    def test_handoff_refuses_an_identical_unlinked_inventory(self):
        api, args, _ = self.handoff_fixture(linked=False)
        with self.assertRaisesRegex(ValueError, "missing ingest executable link"):
            api["handoff"](args)

    def test_handoff_rechecks_retained_stores_and_launch_order(self):
        api, args, checked = self.handoff_fixture()
        path = args.pair / "first/store.db"
        saved = path.read_bytes()

        def interfere(_):
            path.write_bytes(b"other")
            return checked

        with patch.dict(api["STORE"], compare_stores=interfere):
            with self.assertRaisesRegex(ValueError, "changed handoff artifact"):
                api["handoff"](args)
        path.write_bytes(saved)
        pair = parse((args.pair / "pair.json").read_bytes())
        pair["launches"].reverse()
        raw = encode(pair)
        (args.pair / "pair.json").write_bytes(raw)
        args.pair_pin = digest(raw)
        with self.assertRaisesRegex(ValueError, "launch order"):
            api["handoff"](args)

    def test_independent_captures_and_tampering(self):
        self.assertTrue(self.compare()["identical"])
        original = self.pins[1]
        self.pins[1] = self.pins[0]
        with self.assertRaises(ValueError):
            self.compare()
        self.pins[1] = original
        for name in comparison.ARTIFACTS:
            path = self.after.parent / name
            saved = path.read_bytes()
            path.write_bytes(saved + b"\n")
            if name == "response.json":
                path.write_bytes(encode(dict(id=1, jsonrpc="2.0", result=dict(self.rpc, revision=1))))
            with self.subTest(name=name), self.assertRaises(ValueError):
                self.compare()
            path.write_bytes(saved)
        for nonce in (digest(b"first"), "C" * 64, "0" * 63):
            self.pins[1] = self.write(self.after, self.data, nonce)
            with self.subTest(nonce=nonce), self.assertRaises(ValueError):
                self.compare()

    def test_aliases(self):
        with self.assertRaises(ValueError):
            comparison.bundles(self.before, self.before, self.pins, True)
        for name in comparison.ARTIFACTS:
            path = self.after.parent / name
            original = path.read_bytes()
            path.unlink()
            path.hardlink_to(self.before.parent / name)
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "aliased"):
                self.compare()
            path.unlink()
            path.write_bytes(original)

    def test_link_evidence_cannot_alias_capture_artifacts(self):
        images = {"lake-image/test": {"modules": [{"module": "App.Main"}]}}
        policy = dict(self.policy, observers=comparison.link_pins(images))
        data = dict(self.data, policy=policy, policySha256=digest(encode(policy)))
        self.pins[:] = [self.write(p, data) for p in (self.before, self.after)]
        first = self.before.parent / "link-images.json"
        second = self.after.parent / "link-images.json"
        first.write_bytes(encode(images))
        for other in (first, self.before.parent / "response.json", self.after.parent / "store.db"):
            second.hardlink_to(other)
            with self.subTest(other=other), self.assertRaisesRegex(ValueError, "aliased artifact link-images"):
                self.compare()
            second.unlink()

    def test_canonical_but_wrong_reports(self):
        beyond = dict(self.data["evidence"], recordedAssumptions=["unapproved"])
        self.pins[:] = [self.write(p, dict(self.data, evidence=beyond)) for p in (self.before, self.after)]
        with self.assertRaisesRegex(ValueError, "assumptions exceed policy"):
            self.compare()
        for changes in (dict(formallyClosed=1), dict(replayedAllInputProofs=1), dict(exactWrites=True),
                        dict(openFiles=0), dict(files=0, paths={}), dict(levels={"meaning": 1}),
                        dict(obligations=1), dict(obligationsByKind={"semantics": 2}), dict(blockers=[]),
                        dict(policySha256="3" * 64), dict(pluginMeaning=False), dict(ignored=True)):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                # Even two agreeing, externally pinned summaries must satisfy the contract.
                self.pins[:] = [self.write(p, dict(self.data, **changes)) for p in (self.before, self.after)]
                self.compare()
        for changes in (dict(open=0), dict(open=1), dict(sourceProofs=["fake"]), dict(agreements=["x", "x"]),
                        dict(allInputProofs=["fake"]), dict(formal=True), dict(blob="e" * 40)):
            data = deepcopy(self.data)
            data["paths"]["x"].update(changes)
            self.pins[:] = [self.write(p, data) for p in (self.before, self.after)]
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                self.compare()

    def test_deltas_preserve_members_and_paths(self):
        old = dict(self.data["paths"]["x"], sourceProofs=["a", "b"], agreements=["f"])
        new = dict(old, blob="a" * 40, sourceProofs=["b", "c"], agreements=[], allInputProofs=["g"])
        first = dict(paths={"x": old, "gone": old})
        second = dict(paths={"x": new, "added": new})
        with self.assertRaises(ValueError):
            comparison.compare(first, second, True)
        delta = comparison.compare(first, second, False)
        self.assertEqual(delta["changed"], ["x"])
        self.assertEqual(delta["sourceProofs"], dict(lost={"x": ["a"]}, gained={"x": ["c"]}))
        self.assertEqual(delta["agreements"]["lost"], {"x": ["f"]})
        self.assertEqual(delta["allInputProofs"]["gained"], {"x": ["g"]})
        self.assertEqual(delta["added"], ["added"])
        self.assertEqual(delta["removed"], ["gone"])


if __name__ == "__main__":
    unittest.main()
