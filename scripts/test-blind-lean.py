"""Negative controls for check-blind-lean.py. Run from the trusted project root."""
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

    def test_kernel_rejects_false_result_even_if_both_roles_agree(self):
        for outputs, expected in [([1, 2], True), ([1, 3], False)]:
            _, _, proof = blind.obligations(self.batch, {"z": outputs})
            result = subprocess.run(["lean", "-t0", "--stdin"], input=proof, capture_output=True)
            self.assertEqual(result.returncode == 0, expected, result.stdout + result.stderr)
            if expected:
                self.assertEqual(result.stdout.count(b"does not depend on any axioms"), 2)


if __name__ == "__main__":
    unittest.main()
