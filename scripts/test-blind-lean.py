"""Protocol checks for check-blind-lean.py. Run from the trusted project root."""
import importlib.util
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location("blind", Path(__file__).with_name("check-blind-lean.py"))
blind = importlib.util.module_from_spec(spec)
spec.loader.exec_module(blind)


class Challenges(unittest.TestCase):
    def setUp(self):
        self.task = dict(id="z", inputs=[0, 1], domain="Nat", result="Nat",
                         name="Nat.succ", module="Init", path="Init.lean",
                         spec="Successor", sha256="0" * 64)
        self.batch = dict(commit="0" * 40, root="ingest.root:p:" + "1" * 40 + ":" + "2" * 64,
                          tasks=[self.task])
        self.raw = blind.encode(self.batch)
        self.h = blind.digest(self.raw)
        self.answers = {"z": [1, 2]}

    def record(self, role, answers):
        return blind.encode(dict(role=role, batch=self.h, answers=answers, salt="b" * 64))

    def validate_inputs(self, domain, inputs):
        self.task.update(domain=domain, inputs=inputs, sha256=blind.digest(b"source"))
        with patch.object(blind, "git", side_effect=[b"1" * 40, b"source"]):
            blind.validate(self.batch)

    def test_compiler_digest_comes_only_from_the_pinned_blob(self):
        def checked(blob):
            with patch.object(blind, "git", side_effect=[b"1" * 40, blob]) as git:
                task, = blind.validate(self.batch)["tasks"]
                git.assert_called_with(blind.REPO, "cat-file", "blob", self.batch["commit"] + ":Init.lean")
            return task

        for source, normalized in (("α\nβ", "α\nβ"), ("α\r\nβ", "α\nβ"),
                                   ("\ufeffα\rβ\r\r\nγ\r", "\ufeffα\rβ\r\nγ\r"),
                                   ("e\u0301\u2028😀\r\n", "e\u0301\u2028😀\n")):
            with self.subTest(source=source):
                blob = source.encode()
                self.task["sha256"] = blind.digest(blob)
                t = checked(blob)
                self.assertEqual(blind.encode(t), blind.encode(self.task))
                self.assertEqual(blind.source_lf(t), blind.digest(normalized.encode()))
                if source != normalized:
                    # Same compiler text does not grant ownership of a different Git blob.
                    with self.assertRaisesRegex(ValueError, "source hash differs"):
                        checked(normalized.encode())
        self.task["sha256"] = blind.digest(b"\xff")
        with self.assertRaises(UnicodeDecodeError):
            checked(b"\xff")
        for field in ("sourceLF", "source_lf"):
            with self.subTest(field=field), self.assertRaisesRegex(ValueError, "invalid challenge fields"):
                checked_task = dict(self.task, **{field: "a" * 64})
                with patch.object(blind, "git", return_value=b"1" * 40):
                    blind.validate(dict(self.batch, tasks=[checked_task]))

    def test_wide_integer_challenges_and_results(self):
        top = (1 << blind.MAX_INTEGER_BITS) - 1
        self.validate_inputs("Nat", [1 << 256, top])
        blind.validate_answers(self.batch, {"z": [1 << 300, top]})
        blind.check_value("Int", -top)
        for ty, value in (("Nat", top + 1), ("Int", -top - 1), ("List Nat", [top + 1])):
            with self.subTest(ty=ty), self.assertRaisesRegex(ValueError, "bit budget"):
                blind.check_value(ty, value)
        with self.assertRaisesRegex(ValueError, "bit budget"):
            blind.validate_answers(self.batch, {"z": [top + 1, 0]})
        for ty, value in (("Nat", -1), ("Int", True), ("UInt8", 256)):
            with self.subTest(ty=ty), self.assertRaises(ValueError):
                blind.check_value(ty, value)

    def test_subtree_pins(self):
        self.task["path"] = "src/Init.lean"
        original = self.batch["root"]
        for scope in ("src", "src/Init.lean"):
            self.batch["root"] = original[:-65] + ":" + scope + original[-65:]
            self.validate_inputs("Nat", [1, 2])
        for scope in ("s", "src2", "src/..", "/src", "src//", "src\\bad", ".", "src:other"):
            self.batch["root"] = original[:-65] + ":" + scope + original[-65:]
            with self.assertRaises(ValueError):
                self.validate_inputs("Nat", [1, 2])

    def test_unary_list_and_curried_arguments(self):
        self.validate_inputs("List Nat", [[], [1, 2]])
        self.assertEqual(blind.typed_arguments("List Nat", [1, 2]), [("List Nat", [1, 2])])
        self.validate_inputs(["List Nat"], [[[]], [[1, 2]]])
        self.validate_inputs(["Nat", "UInt8", "List Nat"], [[256, 255, []], [0, 0, [1, 2]]])
        _, _, proof = blind.obligations(self.batch, self.answers)
        self.assertIn(b"(256 : Nat) (255 : UInt8) ([] : List Nat)", proof)
        self.assertIn(b"(0 : Nat) (0 : UInt8) ([1, 2] : List Nat)", proof)

    def test_reject_invalid_domains_and_argument_rows(self):
        for domain in [[], {}, None, "Float", ["Nat", "Float"], ["Nat", ["UInt8"]], ["Nat", True]]:
            with self.subTest(domain=domain), self.assertRaises(ValueError):
                self.validate_inputs(domain, [[]] if domain == [] else [[0, 1]])
        for row in [0, [], [0], [1, 2, 3], [True, 1], [1, False], [1, 256], [[1], 2], [1, [2]]]:
            with self.subTest(row=row), self.assertRaises(ValueError):
                self.validate_inputs(["Nat", "UInt8"], [[0, 1], row])
        with self.assertRaises(ValueError):
            self.validate_inputs(["List UInt8", "Nat"], [[[1, True], 0]])
        with self.assertRaises(ValueError):
            self.validate_inputs("Nat", [1, [2, 3]])
        self.task["result"] = ["Nat"]
        with self.assertRaises(ValueError):
            self.validate_inputs(["Nat", "Nat"], [[0, 1]])

    def test_typed_record_is_one_argument(self):
        domain = dict(record="Probe.Frame", fields=["Nat", "UInt8"])
        self.validate_inputs(domain, [[256, 255], [1, 0]])
        self.assertEqual(blind.wire(domain, [256, 255], "p."), {
            "con": dict(type="p.Probe.Frame", ctor=0, args=[{"int": 256}, {"u8": 255}])})
        _, _, proof = blind.obligations(self.batch, self.answers)
        self.assertIn(b"@_root_.Probe.Frame.mk (256 : Nat) (255 : UInt8)", proof)
        for row in [[1], [0, 256], [True, 1], [0, 1, 2]]:
            with self.assertRaises(ValueError):
                self.validate_inputs(domain, [row])
        with self.assertRaises(ValueError):
            self.validate_inputs(dict(domain, record="X)\n#eval 0"), [[1, 2]])

    def test_nested_record_input_output_and_literal_safety(self):
        inner = dict(record="Box", fields=["String", "Bool", "Int"])
        outer = dict(record="Pair", fields=[inner, inner, "Nat"])
        left = ['"\n#eval 1\n\x00λ😀', True, -42]
        right = ["", False, 0]
        row = [left, right, 1]
        self.task.update(name="Pair.first", result=inner)
        self.validate_inputs(outer, [row])
        self.assertEqual(blind.record_types(outer), [inner, outer])
        wire = blind.wire(outer, row, "q.")
        self.assertEqual(blind.unpack(outer, wire, "q."), row)
        wire["con"]["args"][1]["con"]["type"] = "q.Other"
        with self.assertRaises(ValueError):
            blind.unpack(outer, wire, "q.")
        prelude = b"""structure Box where
  text : String
  flag : Bool
  signed : Int
structure Pair where
  first : Box
  second : Box
  count : Nat
"""
        for value, valid in [(left, True), (right, False)]:
            _, _, source = blind.obligations(self.batch, {"z": [value]})
            self.assertNotIn(b"#eval", source)
            p = subprocess.run(["lean", "-t0", "--stdin"], capture_output=True,
                               input=source.replace(b"set_option", prelude + b"set_option", 1))
            self.assertEqual(p.returncode == 0, valid, p.stdout + p.stderr)
        for bad in [[["", True, -1], ["", 1, 0], 0], [left, right, -1], [left, right, False]]:
            with self.assertRaises(ValueError):
                self.validate_inputs(outer, [bad])
        with self.assertRaises(ValueError):
            blind.check_value("String", "\ud800")

    def test_layout_conflicts_and_cycles(self):
        a = dict(record="A", fields=["Int"])
        b = dict(a, fields=["Nat"])
        with self.assertRaisesRegex(ValueError, "conflicting"):
            blind.record_types(dict(record="B", fields=[a, b]))
        with self.assertRaisesRegex(ValueError, "cyclic"):
            blind.record_types(dict(record="A", fields=[a]))
        self.task.update(result=b)
        with self.assertRaisesRegex(ValueError, "conflicting"):
            self.validate_inputs(a, [[3]])

    def test_concrete_projection_requires_exact_type_arguments(self):
        domain = dict(record="Probe.Box", args=["Nat"], fields=["String", "Nat"])
        self.task.update(name="Probe.Box.val")
        for args in [[], "Nat", ["List Nat"], ["Nat)\n#eval 1"], [1]]:
            with self.assertRaisesRegex(ValueError, "scalar parameters"):
                self.validate_inputs(dict(domain, args=args), [["", 1]])
        self.validate_inputs(domain, [["", 1]])
        _, _, source = blind.obligations(self.batch, {"z": [1]})
        self.assertIn(b"@_root_.Probe.Box.val Nat", source)
        self.assertIn(b"@_root_.Probe.Box.mk Nat", source)
        t = self.task
        prefix = "lean.eval." + t["sha256"] + "."
        pin = {k: t[k] for k in ("path", "module", "sha256")}
        call = dict(args=[blind.wire(domain, t["inputs"][0], prefix)],
                    typeArguments=["Nat"], result={"int": 1})
        row = dict(module=t["module"], name=t["name"], id=prefix + t["name"],
                   agreement="parametricProjection", invocation=call)
        with patch.object(blind.subprocess, "Popen") as popen:
            proc = popen.return_value.__enter__.return_value
            proc.wait.return_value = 0
            proc.stdout.readline.side_effect = lambda: blind.encode(
                dict(id=1, result=dict(sources=[pin], checkedDefinitions=[row])))
            self.assertEqual(blind.observe(self.batch, Path(__file__)), {"z": [1]})
            request = blind.parse(proc.stdin.write.call_args.args[0])
            self.assertEqual(request["params"]["typeArguments"], ["Nat"])
            call["typeArguments"] = ["Int"]
            with self.assertRaisesRegex(ValueError, "different input"):
                blind.observe(self.batch, Path(__file__))
            row["agreement"] = "kernelDefEq"
            with self.assertRaisesRegex(ValueError, "wrong projection agreement"):
                blind.observe(self.batch, Path(__file__))

    def test_curried_rpc_preserves_argument_order_and_list_boundaries(self):
        self.validate_inputs(["UInt8", "List Nat", "Nat"], [[255, [7], 300]])
        t = self.task
        prefix = "lean.eval." + t["sha256"] + "."
        nil = {"con": dict(type=prefix + "List", ctor=0, args=[])}
        cons = {"con": dict(type=prefix + "List", ctor=1, args=[{"int": 7}, nil])}
        expected = [{"u8": 255}, cons, {"int": 300}]
        source = {k: t[k] for k in ("path", "module", "sha256")}
        row = dict(module=t["module"], name=t["name"], id=prefix + t["name"],
                   invocation=dict(args=expected, result={"int": 1}))
        with patch.object(blind.subprocess, "Popen") as popen:
            proc = popen.return_value.__enter__.return_value
            proc.wait.return_value = 0
            proc.stdout.readline.return_value = blind.encode(
                dict(id=1, result=dict(sources=[source], checkedDefinitions=[row])))
            self.assertEqual(blind.observe(self.batch, Path(__file__)), {"z": [1]})
            request = blind.parse(proc.stdin.write.call_args.args[0])
            self.assertEqual(request["params"]["arguments"], expected)

    def test_closed_record_requires_a_single_empty_call(self):
        result = dict(record="Probe.Item", fields=["String", "Nat"])
        self.task.update(result=result, name="Probe.instInhabitedItem.default")
        for bad in [[], [[], []], [[False]], [None]]:
            with self.assertRaises(ValueError):
                self.validate_inputs([], bad)
        self.validate_inputs([], [[]])
        _, _, proof = blind.obligations(self.batch, {"z": [["", 0]]})
        self.assertIn(b"@_root_.Probe.instInhabitedItem.default", proof)
        self.assertIn(b"@_root_.Probe.Item.mk", proof)
        with self.assertRaisesRegex(ValueError, "closed result"):
            blind.check_agreement(self.task, {"agreement": "structuralKernelDefEq"})

    def test_container_fields_preserve_nested_tags_and_element_types(self):
        nested = dict(record="Probe.Box", fields=[{"option": {"list": "UInt8"}}, {"list": {"option": "Nat"}}])
        value = [[[0, 255]], [[], [0], [2**80]]]
        self.assertEqual(blind.record_types(nested), [nested])
        wire = blind.wire(nested, value, "p.")
        self.assertEqual(blind.unpack(nested, wire, "p."), value)
        self.assertIn("(Option (List UInt8))", blind.source_arg(nested, value))
        wire["con"]["args"][0]["con"]["type"] = "q.Option"
        with self.assertRaises(ValueError):
            blind.unpack(nested, wire, "p.")
        for invalid in [[[[256]], []], [[[], []], []], [[], [[True]]]]:
            with self.assertRaises(ValueError):
                blind.check_value(nested, invalid)
        with self.assertRaises(ValueError):
            blind.record_types(dict(record="Probe.Box", fields=[{"option": {"list": "Bogus"}}]))

    def test_decision_is_not_an_executable_dictionary(self):
        t = self.task
        record = dict(record="Probe.Item", fields=["Nat"])
        t.update(result="Bool", name="Probe.instDecidableEqItem", observation="Decidable.decide")
        self.validate_inputs([record, record], [[[0], [1]]])
        row = dict(name=t["name"], method=t["name"] + ".decEq", module=t["module"],
                   carrier=record["record"], observation=t["observation"], agreement="derivedDecision",
                   id="lean.eval." + t["sha256"] + "." + t["name"] + ".decEq._decision")
        report = dict(checkedDefinitions=[], checkedObservations=[row])
        self.assertEqual(blind.checked_row(t, report), row)
        self.assertIn("@Decidable.decide (x = y) (@_root_.Probe.instDecidableEqItem x y)", blind.source_function(t))
        for k in row:
            with self.subTest(key=k), self.assertRaises(ValueError):
                blind.checked_row(t, dict(report, checkedObservations=[{**row, k: "Other"}]))
        with self.assertRaises(ValueError):
            blind.checked_row(t, dict(report, checkedDefinitions=[row]))
        t.update(dictionary="Other")
        with self.assertRaises(ValueError):
            self.validate_inputs(t["domain"], t["inputs"])

    def test_dictionary_projection_pins_instance_method_and_carrier(self):
        t = self.task
        record = dict(record="Probe.Item", fields=["String", "Nat"])
        t.update(result="Bool", name="Probe.instBEqItem.beq", dictionary="Probe.instBEqItem")
        self.validate_inputs([record, record], [[["x", 3], ["x", 4]]])
        self.assertEqual(blind.query_binding(t), dict(name=t["dictionary"], observation="BEq.beq"))
        _, names, proof = blind.obligations(self.batch, {"z": [False]})
        self.assertIn(b"@BEq.beq _root_.Probe.Item (@_root_.Probe.instBEqItem)", proof)
        self.assertIn("blindProjection_z", names)
        row = dict(name=t["dictionary"], method=t["name"], module=t["module"],
                   carrier=record["record"], observation="BEq.beq",
                   id="lean.eval." + t["sha256"] + "." + t["name"], agreement="structuralKernelDefEq")
        report = dict(checkedDefinitions=[], checkedObservations=[row])
        self.assertEqual(blind.checked_row(t, report), row)
        for field in ["name", "method", "module", "carrier", "observation", "id"]:
            with self.subTest(field=field), self.assertRaises(ValueError):
                blind.checked_row(t, dict(report, checkedObservations=[{**row, field: "Other"}]))
        with self.assertRaises(ValueError):
            blind.checked_row(t, dict(report, checkedDefinitions=[row]))
        t["dictionary"] = "x)\\n#eval 0"
        with self.assertRaises(ValueError):
            self.validate_inputs([record, record], t["inputs"])

    def test_axioms_are_exact_pins_for_the_source_and_every_equation(self):
        t = self.task
        for pin in [[], ["sorryAx"], ["propext", "propext"], ["arbitraryAxiom"], "propext", [True]]:
            t.update(sourceAxioms=pin)
            with self.assertRaisesRegex(ValueError, "axiom pin"):
                self.validate_inputs("Nat", [0, 1])
        t.update(sourceAxioms=["propext"])
        self.validate_inputs("Nat", [0, 1])
        _, names, proof = blind.obligations(self.batch, self.answers)
        self.assertIn(("#print axioms _root_." + t["name"]).encode(), proof)
        rows = [f"'{name}' depends on axioms: [propext]" for name in [t["name"], *names]]
        result = blind.audit_equalities(self.batch, names, rows)
        self.assertEqual((result["axiomFreeEqualities"], result["dependentEqualities"]), (0, 2))
        for index in range(len(rows)):
            for mismatch in ["sorryAx", "propext, Classical.choice", "propext, propext", "Quot.sound"]:
                altered = rows.copy()
                altered[index] = altered[index].replace("propext", mismatch)
                with self.assertRaisesRegex(ValueError, "differ"):
                    blind.audit_equalities(self.batch, names, altered)
        for bad in [rows[1:], rows + rows[:1], rows[::-1]]:
            with self.assertRaises(ValueError):
                blind.audit_equalities(self.batch, names, bad)
        del t["sourceAxioms"]
        with self.assertRaisesRegex(ValueError, "unexpected axioms"):
            blind.audit_equalities(self.batch, names, rows[1:])

    def test_reject_invalid_answers(self):
        for bad in [{}, {"z": [1]}, {"z": [True, 2]}, {"z": [1, -1]}, {"z": [1, 2], "other": []}]:
            with self.assertRaises(ValueError):
                blind.validate_answers(self.batch, bad)
        with self.assertRaises(ValueError):
            blind.parse('{"z":[1,2],"z":[1,3]}')

    def test_reject_swaps_stale_inputs_and_changed_commitments(self):
        r = self.record("reviewer", self.answers)
        p = self.record("producer", self.answers)
        pins = list(map(blind.digest, [self.raw, r, p]))
        for data in [[self.raw, p, r], [self.raw, r + b" ", p], [self.raw, r, p + b" "],
                     [self.raw.replace(b"[0,1]", b"[1,0]"), r, p]]:
            with self.assertRaisesRegex(ValueError, "commitment changed"):
                blind.judge(self.batch, data, pins, None)
        with self.assertRaises(ValueError):
            blind.reveal(p, "reviewer", self.batch, self.h)
        with self.assertRaises(ValueError):
            blind.reveal(r, "reviewer", self.batch, "3" * 64)

    def test_wrong_source_and_injection(self):
        with patch.object(blind, "git", side_effect=[b"1" * 40, b"changed"]):
            with self.assertRaisesRegex(ValueError, "source hash"):
                blind.validate(self.batch)
        self.task["name"] = "Nat.succ\n#eval 1"
        with patch.object(blind, "git", return_value=b"1" * 40):
            with self.assertRaisesRegex(ValueError, "identifier"):
                blind.validate(self.batch)

    def test_disagreement_and_changed_replay(self):
        other = {"z": [1, 3]}
        data = [self.raw, self.record("reviewer", other), self.record("producer", self.answers)]
        pins = list(map(blind.digest, data))
        with patch.object(blind, "observe", return_value=self.answers), patch.object(blind, "kernel", return_value={}):
            report = blind.judge(self.batch, data, pins, None)
            self.assertFalse(report["ok"])
            self.assertEqual(report["differences"], [{"id": "z", "case": 1}])
        with patch.object(blind, "observe", return_value=other):
            with self.assertRaisesRegex(ValueError, "live replay changed"):
                blind.judge(self.batch, data, pins, None)

    def test_rejects_coerced_source_domain(self):
        self.task.update(name="Int.toNat")
        _, _, proof = blind.obligations(self.batch, {"z": [0, 1]})
        # Both equations hold by coercion. Only the full source type check fails.
        calls = b"\n".join(line for line in proof.splitlines() if not line.startswith(b"example :"))
        for program, valid in [(calls, True), (proof, False)]:
            result = subprocess.run(["lean", "-t0", "--stdin"], input=program, capture_output=True)
            self.assertEqual(result.returncode == 0, valid, result.stdout + result.stderr)

    def test_kernel_rejects_false_result_even_if_both_roles_agree(self):
        self.batch["tasks"].append(dict(self.task, id="s", name="Nat.sub", domain=["Nat", "Nat"],
                                        inputs=[[7, 2], [2, 7]]))
        for outputs, expected in [([5, 0], True), ([0, 5], False)]:
            _, _, proof = blind.obligations(self.batch, {"z": [1, 2], "s": outputs})
            result = subprocess.run(["lean", "-t0", "--stdin"], input=proof, capture_output=True)
            self.assertEqual(result.returncode == 0, expected, result.stdout + result.stderr)
            if expected:
                self.assertEqual(result.stdout.count(b"does not depend on any axioms"), 4)


if __name__ == "__main__":
    unittest.main()
