"""WG-7156. Adversarial comparison fixtures. Store and Git decoders have separate tests."""
from contextlib import contextmanager
from copy import deepcopy
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import inventory_compare as comparison
from inventory_audit import encode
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

    def compare(self, role_pins=(None, None)):
        @contextmanager
        def checked(store, revision, snapshot, foundation):
            require(revision == 2 and snapshot == self.rpc["snapshot"] and
                    foundation == self.policy["foundation"] and store.read_bytes() == b"fixture",
                    "wrong snapshot")
            yield {"s": self.cid}, None

        git = (self.policy["tree"], {"x": ("100644", "b" * 40)}, {"x": b"source"}, {})
        with patch.object(comparison, "snapshot", checked), patch.object(comparison, "authenticate"), \
                patch.object(comparison, "git_sources", return_value=git):
            return comparison.bundles(self.before, self.after, self.pins, True, role_pins)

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
