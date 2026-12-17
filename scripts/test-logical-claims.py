"""Unit checks for the declaration role protocol, using synthetic public data."""
from contextlib import nullcontext
from copy import deepcopy
import importlib.util
from pathlib import Path
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location("claims", Path(__file__).with_name("check-logical-claims.py"))
claims = importlib.util.module_from_spec(spec)
spec.loader.exec_module(claims)
base = claims.base


class LogicalClaims(unittest.TestCase):
    def setUp(self):
        self.task = dict(id="p", module="Example", path="Example.lean", name="Example.good",
                         sha256=base.digest(b"source"), spec="Classify a proposition-valued definition.",
                         domain="Nat", inputs=[0], result="String")
        self.batch = dict(commit="a" * 40, root="ingest.root:r:" + "b" * 40 + ":" + "c" * 64,
                          tasks=[self.task])
        self.raw = base.encode(self.batch)
        self.claim = dict(name="Example.good", role="predicate", type="Nat -> Prop",
                          compiler="4.36.0", axioms=["propext"])

    def report(self, role="predicate"):
        row = {k: self.claim[k] for k in ("name", "type", "axioms")}
        receipt = dict(module="Example", compiler="4.36.0", matches=[], definitions=[], logicalDeclarations=[])
        if role == "theorem":
            receipt["matches"].append(row)
        elif role in ("predicate", "definition"):
            receipt["definitions"].append(dict(row, logicalPredicate=role == "predicate",
                                               executableAgreement=False, proofAuxiliary=False,
                                               inlinedMatcher=False))
        else:
            receipt["logicalDeclarations"].append(dict(row, kind=role.capitalize()))
        graph = dict(module="Example", name=self.task["name"], unsafe=False,
                     kind="definition" if role == "predicate" else role)
        return dict(sources=[{k: self.task[k] for k in ("path", "module", "sha256")}],
                    matches=[graph], compiler="4.36.0", checkedDefinitions=[],
                    proofs=[receipt], kernelBodies=[])

    def sealed(self, reviewer="predicate", producer="predicate"):
        def record(role, answer, salt):
            return base.encode(dict(role=role, batch=base.digest(self.raw), salt=salt * 64,
                                    answers={"p": [answer]}))

        data = [self.raw, record("reviewer", reviewer, "1"), record("producer", producer, "2")]
        return data, list(map(base.digest, data))

    def test_fixed_challenge_and_answer_shape(self):
        for change in ({}, {"inputs": [1]}, {"inputs": [False]}, {"inputs": [0, 0]},
                       {"domain": "Int"}, {"result": "Nat"}):
            batch = dict(self.batch, tasks=[dict(self.task, **change)])
            with self.subTest(change=change), patch.object(base, "git", side_effect=[b"b" * 40, b"source"]):
                if change:
                    with self.assertRaises(ValueError):
                        claims.validate(batch)
                else:
                    claims.validate(batch)
        for answers in ({}, {"p": "predicate"}, {"p": ["Predicate"]}, {"p": ["helper"]},
                        {"p": [False]}, {"p": ["theorem", "predicate"]}, {"p": ["theorem"], "x": []}):
            with self.subTest(answers=answers), self.assertRaises(ValueError):
                claims.validate_answers(self.batch, answers)

    def test_filtered_rpc_sends_only_identity_and_deduplicates_receipts(self):
        report = self.report()
        report["kernelBodies"] = deepcopy(report["proofs"])
        with patch.object(claims.subprocess, "Popen") as popen:
            process = popen.return_value.__enter__.return_value
            process.wait.return_value = 0
            process.stdout.readline.return_value = base.encode(dict(jsonrpc="2.0", id=1, result=report))
            evidence = {}
            self.assertEqual(claims.observe(self.batch, Path(__file__), evidence), {"p": ["predicate"]})
            self.assertEqual(evidence, {"p": self.claim})
            request = base.parse(process.stdin.write.call_args.args[0])
            self.assertEqual(request, dict(jsonrpc="2.0", id=1, method="lean.sourceDeclarations",
                                           params=dict(root=self.batch["root"], module="Example",
                                                       path="Example.lean", name="Example.good")))
        report["kernelBodies"][0]["definitions"][0]["logicalPredicate"] = False
        with self.assertRaisesRegex(ValueError, "ambiguous"):
            claims.stored_claim(self.task, report)

    def test_receipt_categories_and_executable_leakage(self):
        for role in ("theorem", "predicate", "inductive", "constructor", "recursor", "definition"):
            with self.subTest(role=role):
                report = self.report(role)
                receipt, = report["proofs"]
                if role == "definition":
                    report["kernelBodies"], report["proofs"] = [receipt], []
                self.assertEqual(claims.stored_claim(self.task, report)["role"], role)
                report["checkedDefinitions"] = [dict(module="Example", name="Example.good")]
                with self.assertRaises(ValueError):
                    claims.stored_claim(self.task, report)
                row, = receipt["matches"] + receipt["definitions"] + receipt["logicalDeclarations"]
                row["executableAgreement"] = True
                if role == "definition":
                    self.assertEqual(claims.stored_claim(self.task, report)["role"], role)
                else:
                    with self.assertRaises(ValueError):
                        claims.stored_claim(self.task, report)

    def test_wrong_owner_source_or_graph(self):
        for section, field, replacement in (
            ("sources", "module", "Other"), ("sources", "path", "Other.lean"), ("sources", "sha256", "f" * 64),
            ("proofs", "module", "Other"), ("proofs", "compiler", "4.35.0"), ("matches", "module", "Other"),
            ("matches", "name", "Other.good"), ("matches", "unsafe", True), ("matches", "kind", "theorem"),
        ):
            report = self.report()
            report[section][0][field] = replacement
            with self.subTest(section=section, field=field), self.assertRaises(ValueError):
                claims.stored_claim(self.task, report)

    def test_missing_conflicting_or_untrusted_evidence(self):
        for change in ({"proofAuxiliary": True}, {"inlinedMatcher": True}, {"logicalPredicate": 1},
                       {"name": "Other.good"}, {"axioms": ["sorryAx"]}, {"axioms": ["propext", "propext"]}):
            report = self.report()
            report["proofs"][0]["definitions"][0].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                claims.stored_claim(self.task, report)
        report = self.report()
        report["proofs"][0]["matches"] = self.report("theorem")["proofs"][0]["matches"]
        with self.assertRaises(ValueError):
            claims.stored_claim(self.task, report)
        report["proofs"] = []
        with self.assertRaises(ValueError):
            claims.stored_claim(self.task, report)

    def test_modified_commitments_swapped_roles_and_replay_drift(self):
        data, pins = self.sealed()
        with patch.object(claims, "observe") as replay, patch.object(claims, "kernel") as kernel:
            for i in range(3):
                changed = data.copy()
                changed[i] += b" "
                with self.subTest(index=i), self.assertRaisesRegex(ValueError, "commitment changed"):
                    claims.judge(self.batch, changed, pins, None)
            swapped = [self.raw, data[2], data[1]]
            with self.assertRaisesRegex(ValueError, "wrong role"):
                claims.judge(self.batch, swapped, list(map(base.digest, swapped)), None)
            invalid, invalid_pins = self.sealed(producer="helper")
            with self.assertRaises(ValueError):
                claims.judge(self.batch, invalid, invalid_pins, None)
            replay.assert_not_called()
            replay.return_value = {"p": ["theorem"]}
            with self.assertRaisesRegex(ValueError, "live replay changed"):
                claims.judge(self.batch, data, pins, None)
            kernel.assert_not_called()

    def test_judge_rejects_relabeling_even_when_both_roles_agree(self):
        def replay(batch, db, evidence):
            evidence["p"] = self.claim
            return {"p": ["predicate"]}

        context = nullcontext((Path("."), "lean", {}, "Lean 4.36.0"))
        with (patch.object(claims, "observe", side_effect=replay),
              patch.object(base, "clean_build", return_value=context),
              patch.object(base, "run") as run):
            data, pins = self.sealed()
            for change in ({"role": "definition"}, {"role": "theorem"}, {"type": "Nat -> Bool"},
                           {"compiler": "4.35.0"}, {"axioms": []}, {"name": "Other.good"}):
                run.return_value = base.encode(dict(self.claim, **change))
                with self.subTest(change=change), self.assertRaisesRegex(ValueError, "fresh kernel"):
                    claims.judge(self.batch, data, pins, None)
            run.return_value = base.encode(self.claim)
            self.assertTrue(claims.judge(self.batch, data, pins, None)["ok"])
            data, pins = self.sealed(reviewer="definition")
            self.assertFalse(claims.judge(self.batch, data, pins, None)["ok"])

    def test_only_validated_identifiers_enter_probe(self):
        self.task["spec"] = 'untrusted text\n#eval 77'
        self.assertNotIn(b"#eval 77", claims.probe(self.batch))
        for key in ("module", "name"):
            task = dict(self.task, **{key: 'X"\n#eval 77'})
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, "identifier"):
                claims.probe(dict(self.batch, tasks=[task]))


if __name__ == "__main__":
    unittest.main()
