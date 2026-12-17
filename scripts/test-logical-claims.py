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
        receipt = dict(module="Example", compiler="4.36.0", matches=[], definitions=[],
                       logicalDeclarations=[], dataDeclarations=[], commandsCovered=True,
                       sourceLF=self.task["sha256"])
        programs = []
        kind = role.removeprefix("data-")
        if role == "theorem":
            receipt["matches"].append(row)
        elif role in ("predicate", "definition", "projection"):
            kind = "definition"
            family = row["name"].rpartition(".")[0] if role == "projection" else ""
            receipt["definitions"].append(dict(row, logicalPredicate=role == "predicate",
                                               dataProjection=family, dataAuxiliary=False,
                                               executableAgreement=bool(family), proofAuxiliary=False,
                                               inlinedMatcher=False))
            if family:
                prefix = "lean.eval." + receipt["sourceLF"] + "."
                programs.append(dict(module="Example", name=row["name"], id=prefix + row["name"],
                                     agreement="structuralKernelDefEq", domains=[{"adt": [prefix + family, []]}]))
        else:
            dest = "logicalDeclarations" if kind == role else "dataDeclarations"
            family = row["name"] if kind == "inductive" else row["name"].rpartition(".")[0]
            receipt[dest].append(dict(row, kind=kind.capitalize(), family=family))
        graph = dict(module="Example", name=self.task["name"], unsafe=False, kind=kind)
        return dict(sources=[{k: self.task[k] for k in ("path", "module", "sha256")}],
                    matches=[graph], compiler="4.36.0", checkedDefinitions=programs,
                    proofs=[receipt], kernelBodies=[])

    def sealed(self, reviewer="predicate", producer="predicate"):
        def record(role, answer, salt):
            return base.encode(dict(role=role, batch=base.digest(self.raw), salt=salt * 64,
                                    answers={"p": [answer]}))

        data = [self.raw, record("reviewer", reviewer, "1"), record("producer", producer, "2")]
        return data, list(map(base.digest, data))

    def test_nested_recursor_and_derived_origin(self):
        for leaf, ok in [("rec_1", True), ("rec_2", True), ("rec_0", False),
                         ("rec_01", False), ("rec_helper", False)]:
            self.task["name"] = self.claim["name"] = "Example." + leaf
            report = self.report("recursor")
            if ok:
                self.assertEqual(claims.stored_claim(self.task, report)["role"], "recursor")
            else:
                with self.assertRaises(ValueError):
                    claims.stored_claim(self.task, report)
            with self.assertRaises(ValueError):
                claims.stored_claim(self.task, self.report("data-recursor"))
        self.task["name"] = self.claim["name"] = "Example.instance"
        report = self.report("definition")
        row = report["proofs"][0]["definitions"][0]
        row["derivedOperation"] = True
        self.assertEqual(claims.stored_claim(self.task, report)["role"], "derived-operation")
        for change in ("logicalPredicate", "proofAuxiliary", "dataAuxiliary", "executableAgreement"):
            row[change] = True
            with self.assertRaises(ValueError):
                claims.stored_claim(self.task, report)
            row[change] = False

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
        for role in ("theorem", "predicate", "definition", "inductive", "constructor", "recursor",
                     "data-inductive", "data-constructor", "data-recursor"):
            with self.subTest(role=role):
                name = "Example.rec" if role.endswith("recursor") else "Example.good"
                self.task["name"] = self.claim["name"] = name
                report = self.report(role)
                receipt, = report["proofs"]
                if role == "definition":
                    report["kernelBodies"], report["proofs"] = [receipt], []
                self.assertEqual(claims.stored_claim(self.task, report)["role"], role)
                report["checkedDefinitions"] = [dict(module="Example", name=name)]
                with self.assertRaises(ValueError):
                    claims.stored_claim(self.task, report)
                row, = (receipt["matches"] + receipt["definitions"] + receipt["logicalDeclarations"]
                        + receipt["dataDeclarations"])
                row["executableAgreement"] = True
                if role == "definition":
                    self.assertEqual(claims.stored_claim(self.task, report)["role"], role)
                else:
                    with self.assertRaises(ValueError):
                        claims.stored_claim(self.task, report)

    def test_family_membership_and_ambiguous_ownership(self):
        for section, role in (("logicalDeclarations", "constructor"), ("dataDeclarations", "data-constructor")):
            report = self.report(role)
            receipt, = report["proofs"]
            self.assertEqual(claims.stored_claim(self.task, report)["family"], "Example")
            for change in ({"family": ""}, {"family": "Other"}, {"kind": "Recursor"}, {"kind": "Inductive"}):
                changed = deepcopy(report)
                changed["proofs"][0][section][0].update(change)
                with self.subTest(role=role, change=change), self.assertRaises(ValueError):
                    claims.stored_claim(self.task, changed)
            receipt["commandsCovered"] = False
            with self.assertRaises(ValueError):
                claims.stored_claim(self.task, report)
            receipt["commandsCovered"] = True
            receipt["dataDeclarations"] = receipt["logicalDeclarations"] = receipt[section]
            with self.assertRaises(ValueError):
                claims.stored_claim(self.task, report)

    def test_projection_requires_matching_checked_program(self):
        report = self.report("projection")
        claim = claims.stored_claim(self.task, report)
        self.assertEqual((claim["family"], claim["role"]), ("Example", "projection"))
        parameterized = deepcopy(report)
        program = parameterized["checkedDefinitions"][0]
        program.update(agreement="parametricProjection", parameters=2, fields=["$1", "Int", "$0"])
        self.assertEqual(claims.stored_claim(self.task, parameterized)["role"], "projection")
        for changes in ({"parameters": 1}, {"fields": ["$2"]}, {"parameters": 33},
                        {"parameters": True}, {"fields": []}, {"fields": ["Unit"]}):
            invalid = deepcopy(parameterized)
            invalid["checkedDefinitions"][0].update(changes)
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                claims.stored_claim(self.task, invalid)
        exhaustive = deepcopy(report)
        exhaustive["checkedDefinitions"][0]["agreement"] = "exhaustiveKernelDefEq"
        self.assertEqual(claims.stored_claim(self.task, exhaustive)["role"], "projection")
        for change in ({"agreement": "closedKernelDefEq"}, {"id": "other"},
                       {"domains": []}, {"domains": [{"adt": ["Other", []]}]}):
            changed = deepcopy(report)
            changed["checkedDefinitions"][0].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                claims.stored_claim(self.task, changed)
        for change in ({"dataProjection": "Wrong"}, {"dataAuxiliary": True},
                       {"logicalPredicate": True}, {"executableAgreement": False}):
            changed = deepcopy(report)
            changed["proofs"][0]["definitions"][0].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                claims.stored_claim(self.task, changed)
        report["checkedDefinitions"] = []
        with self.assertRaises(ValueError):
            claims.stored_claim(self.task, report)

    def test_projection_cannot_supply_its_own_source_prefix(self):
        report = self.report("projection")
        with patch.object(claims.subprocess, "Popen") as popen, patch.object(base, "git") as git:
            process = popen.return_value.__enter__.return_value
            process.wait.return_value = 0
            process.stdout.readline.return_value = base.encode(dict(jsonrpc="2.0", id=1, result=report))
            git.return_value = b"different source"
            with self.assertRaisesRegex(ValueError, "source digest"):
                claims.observe(self.batch, Path(__file__))
            git.return_value = b"source"
            self.assertEqual(claims.observe(self.batch, Path(__file__)), {"p": ["projection"]})

    def mixed_record(self):
        family, inst = "Example.Pair", "Example.generated"
        ctor, method = family + ".mk", inst + ".default"
        prefix = "lean.eval." + self.task["sha256"] + "."
        tid, inhabited = prefix + family, prefix + "Inhabited"
        domain = {"adt": [tid, []]}
        wrapper = {"adt": [inhabited, [domain]]}
        module = self.report("definition")
        receipt, = module["proofs"]
        template, = receipt["definitions"]
        receipt.update(commandsCovered=False, dataFamilyMembers=0, definitions=[])
        module["matches"] = []
        objects = {tid: dict(arity=0, ctors=[dict(name=ctor, fields=["int", "int"])]),
                   inhabited: dict(arity=1, ctors=[dict(name="Inhabited.mk", fields=[{"tvar": 0}])])}

        def graph(n, kind, uses):
            module["matches"].append(dict(module="Example", name=n, kind=kind, unsafe=False,
                                          typeHash="123", bodyHash="456" if kind == "definition" else None,
                                          uses=uses, typeUses=[family], range=None))

        def definition(n, signature, result, body, uses, call=None):
            graph(n, "definition", uses)
            receipt["definitions"].append(dict(template, name=n, type=signature, axioms=[],
                                               derivedOperation=call is not None, executableAgreement=True))
            program = dict(module="Example", id=prefix + n, name=n, returns=result)
            if call is None:
                ty = {"arrow": [domain, [], result]}
                program.update(agreement="structuralKernelDefEq", domains=[domain])
            else:
                ty = result
                program.update(agreement="closedKernelDefEq", calls=[dict(args=[], result=call)])
            module["checkedDefinitions"].append(program)
            objects[prefix + n] = dict(params=0, ty=ty, body=body)

        graph(family, "inductive", [ctor])
        graph(ctor, "constructor", [ctor, family])
        for field, slot in [("x", 1), ("y", 0)]:
            fn = dict(dom=domain, eff=[], cod="int", body={"case": [{"var": 0}, [{"var": slot}]]})
            definition(family + "." + field, family + " -> Nat", "int", {"fn": fn}, [family])
        value = {"con": dict(type=tid, ctor=0, args=[{"int": 0}] * 2)}
        definition(method, family, domain, {"con": dict(type=tid, targs=[], ctor=0,
                   args=[{"lit": {"int": 0}}] * 2)}, [ctor], value)
        definition(inst, "Inhabited.{1} " + family, wrapper, {"con": dict(type=inhabited,
                   targs=[domain], ctor=0, args=[{"ref": [prefix + method, []]}])},
                   [method], {"con": dict(type=inhabited, ctor=0, args=[value])})
        return module, objects

    def linked(self, module, objects, leaf):
        name = "Example.Pair." + leaf
        self.task["name"] = name
        report = deepcopy(module)
        for group, keys in ((report, ("matches", "checkedDefinitions")), (report["proofs"][0], claims.SECTIONS)):
            for key in keys:
                group[key] = [r for r in group[key] if r["name"] == name]
        return claims.mixed_claim(self.task, report, module, lambda key, kind: objects[key])

    def test_mixed_record_requires_complete_regenerated_links(self):
        original, records = self.mixed_record()
        for leaf, role in [("mk", "data-constructor"), ("x", "projection")]:
            result = self.linked(original, records, leaf)
            self.assertEqual(result["role"], role)
            self.assertEqual(result["linkedRecord"]["fieldTypes"], ["Nat", "Nat"])
            self.assertFalse(original["proofs"][0]["commandsCovered"])
        for change in ("unverified", "tagged", "untied", "missing", "unsafe", "wrong-slot", "literal", "wrapper"):
            module, objects = deepcopy((original, records))
            receipt = module["proofs"][0]
            prefix = "lean.eval." + self.task["sha256"] + "."
            if change == "unverified":
                receipt["definitions"][-1]["derivedOperation"] = False
            elif change == "tagged":
                receipt["commandsCovered"] = True
            elif change == "untied":
                module["matches"][-1]["uses"] = []
            elif change == "missing":
                del module["checkedDefinitions"][1]
            elif change == "unsafe":
                module["matches"][3]["unsafe"] = True
            elif change == "wrong-slot":
                objects[prefix + "Example.Pair.x"]["body"]["fn"]["body"]["case"][1][0]["var"] = 0
            elif change == "literal":
                objects[prefix + "Example.generated.default"]["body"]["con"]["args"][0]["lit"]["int"] = 1
            else:
                objects[prefix + "Inhabited"]["ctors"][0]["fields"][0]["tvar"] = 1
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.linked(module, objects, "mk")

    def test_mixed_record_fresh_graph_and_positions_must_match(self):
        module, records = self.mixed_record()
        claim = self.linked(module, records, "x")
        context = nullcontext((Path("."), "lean", {}, "Lean 4.36.0"))
        with (patch.object(base, "clean_build", return_value=context), patch.object(base, "run") as run):
            for change in ("typeHash", "bodyHash", "range", "uses", "positions", "carrier", "missing"):
                row = deepcopy(claim)
                graph = row["linkedRecord"]["graph"]
                if change == "positions":
                    graph[2], graph[3] = graph[3], graph[2]
                elif change == "carrier":
                    row["linkedRecord"]["fieldTypes"][1] = "Int"
                elif change == "missing":
                    del row["linkedRecord"]
                else:
                    graph[2][change] = "mismatch"
                run.return_value = base.encode(dict(row, pairEliminator=False))
                with self.subTest(change=change), self.assertRaisesRegex(ValueError, "fresh kernel"):
                    claims.kernel(self.batch, {"p": claim})
            run.return_value = base.encode(dict(claim, pairEliminator=False))
            checked = claims.kernel(self.batch, {"p": claim})
            self.assertFalse(checked["linkedRecords"]["p"]["commandsCovered"])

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
                run.return_value = base.encode(dict(self.claim, pairEliminator=False, **change))
                with self.subTest(change=change), self.assertRaisesRegex(ValueError, "fresh kernel"):
                    claims.judge(self.batch, data, pins, None)
            run.return_value = base.encode(dict(self.claim, pairEliminator=False))
            self.assertTrue(claims.judge(self.batch, data, pins, None)["ok"])
            data, pins = self.sealed(reviewer="definition")
            self.assertFalse(claims.judge(self.batch, data, pins, None)["ok"])

    def test_fresh_family_evidence_must_match_even_when_roles_agree(self):
        claim = claims.stored_claim(self.task, self.report("data-constructor"))
        context = nullcontext((Path("."), "lean", {}, "Lean 4.36.0"))
        with (patch.object(base, "clean_build", return_value=context),
              patch.object(base, "run") as run):
            for change in ({"family": "Other"}, {"role": "constructor"}):
                run.return_value = base.encode(dict(claim, pairEliminator=False, **change))
                with self.subTest(change=change), self.assertRaisesRegex(ValueError, "fresh kernel"):
                    claims.kernel(self.batch, {"p": claim})

    def test_matcher_equation_requires_a_regenerated_operation(self):
        context = nullcontext((Path("."), "lean", {}, "Lean 4.36.0"))
        with (patch.object(base, "clean_build", return_value=context),
              patch.object(base, "run") as run):
            run.return_value = base.encode(dict(self.claim, pairEliminator=True))
            with self.assertRaisesRegex(ValueError, "unexpected matcher"):
                claims.kernel(self.batch, {"p": self.claim})

    def test_only_validated_identifiers_enter_probe(self):
        self.task["spec"] = 'untrusted text\n#eval 77'
        self.assertNotIn(b"#eval 77", claims.probe(self.batch))
        for path in ('../Example.lean', 'A"\\evil/Example.lean', 'Different.lean'):
            with self.assertRaisesRegex(ValueError, "source path"):
                claims.probe(dict(self.batch, tasks=[dict(self.task, path=path)]))
        for key in ("module", "name"):
            task = dict(self.task, **{key: 'X"\n#eval 77'})
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, "identifier"):
                claims.probe(dict(self.batch, tasks=[task]))


if __name__ == "__main__":
    unittest.main()
