"""Negative protocol controls. No fixture build, store or sealed answers."""
from pathlib import Path
import runpy
import unittest


probe = runpy.run_path(str(Path(__file__).with_name("challenge-lean-dependencies.py")))


class DependencyChallenge(unittest.TestCase):
    def test_omitted_proof_is_not_an_empty_assumption_set(self):
        module = "Fixture.AxiomKnot"
        row = dict(name="knotClean", type="True", axioms=[])
        proof = dict(module=module, checked=1, matches=[row])
        checked = dict(knotClean=dict(role=0, typeHash=probe["digest"](b"True"), assumptions=[]))
        graph = dict(declarations=[dict(name=n, kind=2, unsafe=False) for n in ("knotClean", "knotWitness")])
        evidence = {module: (checked, graph, "owner", "receipt")}
        self.assertEqual(probe["receipts"](module, dict(proofs=[proof]), evidence), {"Jn": [], "Jt": None})
        self.assertEqual(len(set(probe["NAMES"].values())), len(probe["NAMES"]))
        for changed in (dict(module="other"), dict(checked=True), dict(checked=2, matches=[row, row]),
                        dict(matches=[dict(row, name="LeftLaw")]), dict(matches=[dict(row, type="False")]),
                        dict(matches=[dict(row, axioms=["Classical.choice"])]), dict(checked=0, matches=[])):
            with self.assertRaises(ValueError):
                probe["receipts"](module, dict(proofs=[proof | changed]), evidence)
        graph["declarations"].pop()
        with self.assertRaisesRegex(ValueError, "missing or ambiguous"):
            probe["receipts"](module, dict(proofs=[proof]), evidence)

    def test_refusal_class(self):
        call = dict(method=probe["STRICT"], params=dict(impact="symbol"))
        envelope = dict(id=1, jsonrpc="2.0")
        for message in ("unknown declaration", "multiple visible definitions of another in Fixture",
                        "multiple visible definitions of symbol in Other"):
            error = dict(code=1, message=message, data=None)
            with self.assertRaises(ValueError):
                probe["project"](call, dict(envelope, error=error))
        with self.assertRaises(ValueError):
            probe["project"](call, dict(envelope, error=error, result={}))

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
