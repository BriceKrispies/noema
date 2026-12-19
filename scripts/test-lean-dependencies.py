"""Negative protocol controls. No fixture build, store or sealed answers."""
from copy import deepcopy
from pathlib import Path
import runpy
import unittest
from unittest.mock import Mock, patch

from inventory_receipts import _data_hash, _data_parts
from inventory_store import digest, string


probe = runpy.run_path(str(Path(__file__).with_name("challenge-lean-dependencies.py")))


def strict_fixture():
    def pack(node):
        return b"".join(_data_parts(node))

    def object_value(ty, *fields):
        return b"\x0e\x07" + string(ty) + b"\0" + pack((ty, 0, list(fields)))

    compiler = "elaborator:lean-compiler-syntax"
    objects = {"root": object_value("ingest.Root", "fixture", "", "tree", "census", "tool",
                                    ["z", "other", "a", "missing"]),
               "program": b"\x02\x00\x00\x01\x00\x00\x04"}
    modules, sources, entries = {}, {}, []
    for step, module, name, kind in [("z", "Fixture.Right", "shared", 1),
                                     ("a", "Fixture.RightUser", "RightLaw", 2)]:
        path, graph = module.replace(".", "/") + ".lean", "graph:" + module
        sources[path] = b""
        refs = ["shared", "Eq"] if kind == 2 else ["Nat"]
        roles = [("Roles", 0, [name, refs, [], False])]
        payload = pack(("DependencyRoles", 0, [graph, roles]))
        key = "lean.roles:" + digest(payload)
        objects[key] = b"\x0e\x0f" + pack(payload)
        outputs = [key]
        if kind == 1:
            table = ("lean.checked.ScalarDefinition", 0, [name, "program", [],
                     [("lean.checked.ScalarCall", 0, [[], '{"int":4}'])]])
            key = "lean.calls:" + _data_hash(table)
            objects[key] = object_value(table[0], *table[2])
            outputs.extend([key, "program"])
        objects[step] = object_value("ingest.Step", compiler, "tool", path, "mode", "blob", [],
                                     [("ingest.Out", 0, [k, digest(objects[k])]) for k in outputs], "meaning", "")
        entries.append(dict(path=path, steps=[dict(plugin=compiler, outputs=[dict(id=k) for k in outputs])]))
        decl = dict(name=name, kind=kind, unsafe=False, typeHash=3, bodyHash=9, range=[], typeUses=refs, uses=refs)
        modules[module] = dict(path=path, graph=graph, imports=["Fixture.Right"] if kind == 2 else ["Init"],
                               decls={name: decl}, roles={name: (set(refs), set())}, proof="proof:" + module,
                               checked={name: dict(linkedMembers=2 if kind == 1 else 0)})
    for key, plugin in [("missing", compiler), ("other", "elaborator:other")]:
        objects[key] = object_value("ingest.Step", plugin, "tool", key, "mode", "blob", [], [], "syntax", "")
    sources["missing.lean"] = b""
    report = dict(root="root", leanVersion="4.36.0", entries=entries)
    ids = {k: digest(v) for k, v in objects.items()}
    return report, modules, sources, ids, objects


class DependencyChallenge(unittest.TestCase):
    def test_release_retries_only_transient_windows_image_locks(self):
        locked = PermissionError("image still mapped")
        locked.winerror = 5
        with patch.object(probe["time"], "sleep") as pause:
            host = Mock()
            host.unlink.side_effect = [locked, None]
            probe["release_host"](host)
            self.assertEqual(host.unlink.call_count, 2)
            pause.assert_called_once()
            for error, attempts in ((locked, 5), (PermissionError(), 1), (FileNotFoundError(), 1)):
                host = Mock()
                host.unlink.side_effect = error
                with self.assertRaises(type(error)):
                    probe["release_host"](host)
                self.assertEqual(host.unlink.call_count, attempts)

    def test_strict_impact_uses_all_compiler_steps_and_exact_qualified_edges(self):
        report, modules, sources, ids, objects = strict_fixture()
        target = ("Fixture.Right", "shared")
        expected = probe["strict_reference"](report, target, modules, sources, ids, objects.__getitem__)
        pins = [ids["z"], ids["a"], ids["missing"]]
        self.assertEqual(expected["impactSha256"], _data_hash(("Impact", 0, ["root", "census", *target, pins])))
        law, definition = expected["affectedDeclarations"]
        self.assertEqual(law["dependencies"][0], dict(name="shared", module=target[0], graph="graph:Fixture.Right",
                                                      type=True, body=True, family=False))
        self.assertEqual(definition["storedProgram"], dict(id="program", content=ids["program"],
                                                           type="int", entryEffects=[]))
        self.assertEqual(expected["unindexedLean"], ["missing.lean"])
        self.assertEqual(expected["unindexedImports"], ["Init"])
        call = probe["tasks"]("root")[3]["inputs"][0]

        def project(result):
            reply = dict(jsonrpc="2.0", id=1, result=result)
            return probe["project"](call, reply, strict={target: expected})

        self.assertEqual(project(deepcopy(expected)), ["ok", ["Hb"]])
        for change in (lambda rows: rows.clear(), lambda rows: rows[0].update(module="Fixture.Left"),
                       lambda rows: rows[0].update(id="other"), lambda rows: rows[0].update(entryEffects=[]),
                       lambda rows: rows[0]["calls"][0].update(result={"int": 5})):
            altered = deepcopy(expected)
            change(altered["checkedDefinitions"])
            with self.assertRaises(ValueError):
                project(altered)
        missing = deepcopy(report)
        missing["entries"][0]["steps"][0]["outputs"] = [
            o for o in missing["entries"][0]["steps"][0]["outputs"] if not o["id"].startswith("lean.calls:")]
        no_entry = deepcopy(modules)
        no_entry[target[0]]["checked"][target[1]]["linkedMembers"] = 0
        with self.assertRaisesRegex(ValueError, "missing checked target program"):
            probe["strict_reference"](missing, target, no_entry, sources, ids, objects.__getitem__)
        for pin in ["f" * 64, _data_hash(("Impact", 0, ["root", "census", *target, pins[:-1]])),
                    _data_hash(("Impact", 0, ["root", "census", *target, pins[::-1]])),
                    _data_hash(("Impact", 0, ["root", "census", *target, pins + [ids["other"]]]))]:
            with self.assertRaises(ValueError):
                project(expected | dict(impactSha256=pin))
        for field in expected:
            with self.subTest(omit=field), self.assertRaises(ValueError):
                project({k: v for k, v in expected.items() if k != field})
        for change in (lambda rows: rows.pop(0), lambda rows: rows[0]["dependencies"].clear(),
                       lambda rows: rows[0]["dependencies"][0].update(module="Fixture.Left"),
                       lambda rows: rows[0]["dependencies"][0].update(graph="graph:Fixture.Left"),
                       lambda rows: rows[0]["dependencies"][0].update(type=False),
                       lambda rows: rows[0]["dependencies"][0].update(body=False),
                       lambda rows: rows[0]["dependencies"][0].update(family=True),
                       lambda rows: rows[0]["dependencies"][0].update(type=1),
                       lambda rows: rows[0].update(checkedMember=None),
                       lambda rows: rows[1]["storedProgram"].update(entryEffects=["host.write"]),
                       lambda rows: rows[1].pop("storedProgram")):
            result = deepcopy(expected)
            change(result["affectedDeclarations"])
            with self.assertRaises(ValueError):
                project(result)
        objects["program"] = b"\x02\x00\x01\x01\x01\x01"
        ids["program"] = digest(objects["program"])
        with self.assertRaisesRegex(ValueError, "unsupported strict program"):
            probe["strict_reference"](report, target, modules, sources, ids, objects.__getitem__)

    def test_omitted_proof_is_not_an_empty_assumption_set(self):
        module = "Fixture.AxiomKnot"
        row = dict(name="knotClean", type="True", axioms=[])
        proof = dict(module=module, checked=1, matches=[row])
        checked = dict(knotClean=dict(role=0, typeHash=probe["digest"](b"True"), assumptions=[]))
        decls = {n: dict(kind=2, unsafe=False) for n in ("knotClean", "knotWitness")}
        evidence = {module: dict(checked=checked, decls=decls, proof="receipt", path="Fixture/AxiomKnot.lean")}
        self.assertEqual(probe["receipts"](module, dict(proofs=[proof]), evidence), {"Jn": [], "Jt": None})
        self.assertEqual(len(set(probe["NAMES"].values())), len(probe["NAMES"]))
        for changed in (dict(module="other"), dict(checked=True), dict(checked=2, matches=[row, row]),
                        dict(matches=[dict(row, name="LeftLaw")]), dict(matches=[dict(row, type="False")]),
                        dict(matches=[dict(row, axioms=["Classical.choice"])]), dict(checked=0, matches=[])):
            with self.assertRaises(ValueError):
                probe["receipts"](module, dict(proofs=[proof | changed]), evidence)
        del decls["knotWitness"]
        with self.assertRaisesRegex(ValueError, "missing or ambiguous"):
            probe["receipts"](module, dict(proofs=[proof]), evidence)

    def test_refusal_class(self):
        report, modules, sources, ids, objects = strict_fixture()
        target = ("Fixture.Right", "shared")
        strict = {target: probe["strict_reference"](report, target, modules, sources, ids, objects.__getitem__)}
        envelope = dict(id=1, jsonrpc="2.0")
        calls = {t["id"]: t["inputs"][0] for t in probe["tasks"]("root")}
        for ident, call in calls.items():
            symbol = call["params"].get("impact", probe["EQ"])
            for scope in ("Fixture", "Fixture.SharedJoin", "Fixture.SharedReverse"):
                message = f"multiple visible definitions of {symbol} in {scope}"
                reply = dict(envelope, error=dict(code=1, message=message, data=None))
                with self.subTest(ident=ident, scope=scope):
                    if ident == "3":
                        self.assertEqual(probe["project"](call, reply, strict=strict),
                                         ["ambiguous", probe["NAMES"][symbol]])
                    else:
                        with self.assertRaisesRegex(ValueError, "unexpected refusal"):
                            probe["project"](call, reply, strict=strict)
        call = calls["3"]
        for message in ("unknown declaration", "multiple visible definitions of another in Fixture",
                        f"multiple visible definitions of {probe['EQ']} in Other"):
            error = dict(code=1, message=message, data=None)
            with self.assertRaises(ValueError):
                probe["project"](call, dict(envelope, error=error), strict=strict)
        error = dict(code=1, message=f"multiple visible definitions of {probe['EQ']} in Fixture", data=None)
        with self.assertRaisesRegex(ValueError, "unexpected refusal"):
            probe["project"](call, dict(envelope, error=error),
                             strict={("Fixture.SharedLeft", probe["EQ"]): {}})
        with self.assertRaisesRegex(ValueError, "unexpected refusal"):
            foreign = dict(call, params=dict(call["params"], path="Fixture/SharedRight.lean"))
            probe["project"](foreign, dict(envelope, error=error), strict=strict)
        for reply in (dict(envelope, error=error, result={}), dict(envelope, error=dict(error, code=True)),
                      dict(envelope, error=dict(error, data={})), dict(envelope, error=dict(error, message=None))):
            with self.assertRaisesRegex(ValueError, "unexpected refusal"):
                probe["project"](call, reply, strict=strict)

    def test_diagnostic_evidence_and_duplicates(self):
        params = dict(root="sample", path="Test.lean", name="x")
        base = dict(root="sample", target=dict(module="Test", name="x"), subtree="",
                    scope="conservativeIndexedDependencies", possibleDeclarations=[],
                    ambiguousOwners=[], unindexedLean=[], unindexedImports=[])
        row = dict(module="Test", name="other", path="Test.lean", kind="definition",
                   unsafe=False, dependencies=[], unknown=[])
        for invalid in (dict(impactSha256="0" * 64), dict(root="stale"),
                        dict(possibleDeclarations=[row, row]),
                        dict(possibleDeclarations=[dict(row, checkedMember="forged")])):
            with self.assertRaises(ValueError):
                probe["possible"](base | invalid, params)
        with self.assertRaises(ValueError):
            probe["owner_letters"](dict(ownerCandidates=["Fixture.Left", "Fixture.Left"]))

    def test_changed_calls_before_replay(self):
        batch = dict(schema="lean.dependencies.v2", commit="revision", revision=2, root="sample",
                     questions=probe["QUESTIONS"], tasks=probe["tasks"]("sample"))
        batch["tasks"][0]["inputs"][0]["params"]["root"] = "different"
        from unittest.mock import patch
        with patch.dict(probe["validate"].__globals__, source_commit=lambda: "revision"):
            with self.assertRaisesRegex(ValueError, "changed challenge"):
                probe["validate"](batch, None, None)


if __name__ == "__main__":
    unittest.main()
