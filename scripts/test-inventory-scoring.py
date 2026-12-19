"""Adversarial tests for the versioned graph. Stub only the proof engine."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from formal_scoring import score
from formal_replay import PROGRAM, LEAN_GRAMMAR, _proofs, replay_files
from inventory_audit import encode, parse
from inventory_evidence import inventory, key_of, root_key
from inventory_store import digest


def fixture(edges):
    """Each file has one writer, reader and separately generated executable."""
    sources = {p: p.encode() for p in edges}
    ids, entries, regions, proofs = {}, [], [], {}
    plugin = "elaborator:noema-program"
    for path, source in sources.items():
        sha = digest(source)
        src, step = "source:" + path, "step:" + path
        layout, program = "nl.source.file:" + sha, "nl.program:" + sha
        for obj in (src, step, layout, program):
            ids[obj] = digest(obj.encode())
        reader = dict(id=step, content=ids[step], plugin=plugin, level="meaning",
                      reads=[dict(kind="blob", path=d, mode="100644", gitBlob="c" * 40) for d in edges[path]],
                      outputs=[dict(id=k, content=ids[k]) for k in (layout, program)])
        entries.append(dict(path=path, source=src, sourceContent=ids[src], sha256=sha,
                            writer=plugin, exactWrite=True, level="meaning", steps=[reader]))
        statement = f"Git source [0,{len(source)}) {sha}"
        regions.append(dict(owner=path, kind="source", statement=statement, reason="source proof"))
        proofs[path] = {key_of(path, kind, label): dict(rule=kind) for kind, label in (
            ("source", statement), ("buildDependency", "reader " + plugin),
            ("reconstruction", "exact writer"), ("allInputs", "checked program " + program))}
    report = dict(leanVersion="v", snapshot="a" * 64, entries=entries, files=len(entries))
    items, summary = inventory(report, sources, {}, [], regions, ids, None)
    return (report, sources, items, ids, None), proofs, summary


class LeanWriter(unittest.TestCase):
    def setUp(self):
        self.path = "Example.lean"
        self.src = b"def f := 1\r\n"
        self.sha = digest(self.src)
        self.keys = ["schema", "lean.grammar.source:" + self.sha, "schema"]
        self.ids = {k: digest(k.encode()) for k in ["source", "step", *self.keys]}
        self.step = dict(id="step", content=self.ids["step"], plugin=LEAN_GRAMMAR, level="syntax",
                         outputs=[dict(id=k, content=self.ids[k]) for k in self.keys])
        entry = dict(path=self.path, sha256=self.sha, writer=LEAN_GRAMMAR, exactWrite=True,
                     source="source", sourceContent=self.ids["source"], steps=[self.step])
        self.report = dict(entries=[entry], leanVersion="v", snapshot="a" * 64)

    def replay(self):
        return replay_files(self.report, {self.path: self.src}, self.ids, lambda k, *args: k.encode(),
                            claims={self.path: {"model": "leanGrammarWriter"}})

    @patch("formal_replay.run_worker")
    def test_repeated_outputs_are_ordered_and_reader_stays_open(self, worker):
        worker.return_value = [[self.path, True]]
        proofs = self.replay()[self.path]
        request, = worker.call_args.args[0]
        self.assertEqual(request["outputs"], self.keys)
        self.assertEqual(len(request["objects"]), 2)
        self.assertEqual(set(proofs), {
            key_of(self.path, "source", f"Git source [0,{len(self.src)}) {self.sha}"),
            key_of(self.path, "reconstruction", "exact writer")})
        for answer in (False, 1, "true"):
            worker.return_value = [[self.path, answer]]
            with self.assertRaises(ValueError):
                self.replay()

    @patch("formal_replay.run_worker")
    def test_wrong_cid_and_duplicate_tree(self, worker):
        rows = self.step["outputs"]
        rows.append(rows[1])
        with self.assertRaises(ValueError):
            self.replay()
        rows.pop()
        rows[0]["content"] = "c" * 64
        with self.assertRaises(ValueError):
            self.replay()
        worker.assert_not_called()


class Scoring(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.table = Path(folder.name) / "roles.jsonl"
        engine = patch("formal_replay.replay_files")
        self.engine = engine.start()
        self.addCleanup(engine.stop)

    def test_contract_must_match_the_entire_proven_definition(self):
        request = dict(path="p", source="20", plugin=PROGRAM)
        entry = dict(sha256=digest(b" "), steps=[dict(plugin=PROGRAM)])
        spec = dict(model="guardedDecimal", definition=["f", -5, 27, "small", "large"])
        answer = spec["definition"] + [[]]
        proofs = _proofs(request, answer, entry, spec)
        self.assertIn(key_of("p", "allInputs", "checked program nl.program:" + entry["sha256"]), proofs)
        for i, value in enumerate(("g", -4, 26, "large", "small", [["value", "0"]])):
            with self.assertRaises(ValueError):
                _proofs(request, answer[:i] + [value] + answer[i+1:], entry, spec)

    def test_complete_table_and_role_identity(self):
        args, proofs, historical = fixture({"x": []})
        self.engine.return_value = proofs
        self.assertEqual(historical["formallyClosed"], 0)
        claims = {"x": {"domain": "integer"}}
        summary = score(*args, self.table, claims=claims)
        self.engine.assert_called_once_with(args[0], args[1], args[3], args[4], claims=claims)
        self.assertEqual(summary["closedPaths"], ["x"])
        self.assertEqual(summary["replayedAllInputProofs"], 1)
        self.assertEqual(summary["obligations"], historical["obligations"] + 1)
        self.assertEqual(summary, score(*args, self.table, replay=True, claims=claims))
        rows = [parse(line) for line in self.table.read_bytes().splitlines()]
        self.assertEqual(len(rows), summary["obligations"])
        writer = next(i for i, row in enumerate(rows) if row["role"] == "writer")
        source = next(row for row in rows if row["role"] == "source")
        executable = next(row for row in rows if row["role"] == "executable")
        self.assertTrue(rows[writer]["objectId"].startswith("nl.source.file:"))
        self.assertTrue(executable["objectId"].startswith("nl.program:"))
        self.assertEqual(rows, sorted(rows, key=lambda row: row["key"]))
        variants = [[r for r in rows if r != executable], rows + [rows[-1]], rows[::-1]]
        for change in (dict(role="source"), dict(objectId=source["objectId"], content=source["content"]),
                       dict(deps=[]), dict(proof={"rule": "forged"}), dict(snapshot="b" * 64),
                       dict(version=True), dict(extra=True)):
            variants.append(rows[:writer] + [dict(rows[writer], **change)] + rows[writer + 1:])
        for variant in variants:
            self.table.write_bytes(b"".join(encode(r) + b"\n" for r in variant))
            with self.assertRaises(ValueError):
                score(*args, self.table, replay=True, claims=claims)

    def test_transitive_closure_and_locality(self):
        args, proofs, _ = fixture({"top": ["middle"], "middle": ["leaf"], "leaf": [], "other": []})
        del proofs["leaf"][key_of("leaf", "allInputs", "checked program nl.program:" + digest(b"leaf"))]
        self.engine.return_value = proofs
        result = score(*args, self.table)
        self.assertEqual(result["closedPaths"], ["other"])
        self.assertEqual(result["blockers"], [dict(reason="universal execution proof",
                                                  directRoles=1, directFiles=1, affectedFiles=3)])
        local = proofs.pop("other")
        with self.assertRaises(ValueError):
            score(*args, self.table, replay=True)
        # Even a coherent change to a dependency and its regenerated reader
        # cannot be replayed from an old table.
        proofs["other"] = local
        score(*args, self.table.with_suffix(".full"))
        report, _, _, ids, _ = args
        obj = report["entries"][2]["steps"][0]["outputs"][0]
        obj["content"] = ids[obj["id"]] = digest(b"new layout")
        with self.assertRaises(ValueError):
            score(*args, self.table.with_suffix(".full"), replay=True)

    def test_cycles_need_grounding(self):
        args, proofs, _ = fixture({"a": ["b"], "b": ["a"], "c": ["a"], "d": []})
        self.engine.return_value = proofs
        result = score(*args, self.table)
        self.assertEqual(result["closedPaths"], ["d"])
        self.assertEqual(result["blockers"][0]["reason"], "ungrounded recursive dependencies")
        self.assertEqual(result["blockers"][0]["affectedFiles"], 3)

    def test_live_program_cannot_disappear_with_its_reader_output(self):
        args, proofs, _ = fixture({"x": []})
        self.engine.return_value = proofs
        report, _, items, ids, _ = args
        reader = report["entries"][0]["steps"][0]
        output = reader["outputs"].pop()
        key = key_of("x", "buildDependency", "reader " + reader["plugin"])
        items[key]["details"]["outputs"] = reader["outputs"]
        with self.assertRaisesRegex(ValueError, "incomplete native"):
            score(*args, self.table)
        reader["outputs"].append(output)
        ids["nl.program:" + "f" * 64] = digest(b"detached")
        with self.assertRaisesRegex(ValueError, "detached native"):
            score(*args, self.table)

    def test_explicit_unresolved_and_strict_prerequisites(self):
        args, proofs, _ = fixture({"a": [], "b": [], "c": [], "d": []})
        report, _, items, _, _ = args
        report["entries"][0]["level"] = "semantics"
        report["entries"][1]["exactWrite"] = False
        key = key_of("c", "effect", "foreign call")
        items[key] = dict(items[root_key("c")], kind="effect", statement="foreign call",
                          deps=[], openReason="external behavior")
        items[root_key("c")]["deps"] = sorted(items[root_key("c")]["deps"] + [key])
        self.engine.return_value = proofs
        result = score(*args, self.table)
        self.assertEqual(result["closedPaths"], ["d"])
        rows = {r["key"]: r for r in map(parse, self.table.read_bytes().splitlines())}
        self.assertEqual(rows[key]["state"], "unresolved")
        self.assertIsNone(rows[key]["objectId"])
        self.assertIsNone(rows[key]["proof"])
        for invalid in (key, root_key("c"), root_key("a"), "extra"):
            proofs["c"][invalid] = dict(rule="success")
            with self.assertRaises(ValueError):
                score(*args, self.table.with_suffix(".invalid"))
            del proofs["c"][invalid]

    def test_generated_declaration_without_program_is_not_an_executable(self):
        args, proofs, _ = fixture({"a": []})
        report, _, items, ids, _ = args
        entry = report["entries"][0]
        graph = "lean.resolved:" + "b" * 64
        ids[graph] = digest(b"compiler graph")
        compiler = "elaborator:lean-compiler-syntax"
        output = dict(id=graph, content=ids[graph])
        ids["compiler"] = digest(b"compiler step")
        entry["steps"].append(dict(id="compiler", plugin=compiler, level="syntax",
                                   content=ids["compiler"], reads=[], outputs=[output]))
        root = items[root_key("a")]

        def add(kind, label, obj, deps, **extra):
            key = key_of("a", kind, label)
            items[key] = dict(owner="a", kind=kind, statement=label, objectId=obj,
                              content=ids[obj], deps=deps, openReason="unproved", **extra)
            root["deps"] = sorted(root["deps"] + [key])
            return key

        add("buildDependency", "reader " + compiler, "compiler", [],
            details=dict(reads=[], outputs=[output]))
        decl = add("source", "declaration generated", graph, [])
        behavior = add("allInputs", "behavior generated", graph, [decl])
        self.engine.return_value = proofs
        self.assertEqual(score(*args, self.table)["closedPaths"], [])
        rows = {r["key"]: r for r in map(parse, self.table.read_bytes().splitlines())}
        self.assertEqual(rows[decl]["objectId"], graph)
        self.assertEqual(rows[behavior]["state"], "unresolved")
        self.assertIsNone(rows[behavior]["objectId"])
        del rows[decl]
        self.table.write_bytes(b"".join(encode(r) + b"\n" for r in rows.values()))
        with self.assertRaises(ValueError):
            score(*args, self.table, replay=True)
        mismatch = add("unsupported", "lean/stored-mismatch/declarations", entry["source"], [])
        items[mismatch]["openReason"] = "compiler inventory mismatch"
        stale = self.table.with_suffix(".mismatch")
        score(*args, stale)
        unresolved = {r["key"]: r for r in map(parse, stale.read_bytes().splitlines())}
        self.assertEqual(unresolved[decl]["state"], "unresolved")
        self.assertIsNone(unresolved[decl]["objectId"])


if __name__ == "__main__":
    unittest.main()
