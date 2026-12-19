"""Exercise strict and diagnostic store selection on the combined Rust build.

Requires noemacli, noemarustagree and the pinned compiler for --run.
"""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest


BIN = Path(".lake/build/bin").resolve()
AGREE = BIN / "noema-rust-agree.exe"


def definition(ty, expr):
    return dict(defn=dict(params=0, ty=dict(arrow=["unit", [], ty]),
                          body=dict(fn=dict(dom="unit", eff=[], cod=ty, body=expr))))


class AgreementSelection(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(tmp.cleanup)
        cls.store = Path(tmp.name) / "cases.db"
        good = definition("bytes", {"lit": {"bytes": "0080ff"}})
        refused = definition("f32", {"prim": ["f32.fma", [{"lit": {"f32bits": 0}}] * 3]})
        depends = definition("f32", {"if": [{"lit": {"bool": False}},
                                           {"app": [{"ref": ["main", []]}, {"lit": {"unit": None}}]},
                                           {"lit": {"f32bits": 0}}]})
        alias = definition("bytes", {})
        alias["defn"]["body"] = {"ref": ["case.valid", []]}
        def call(key):
            return {"app": [{"ref": [key, []]}, {"lit": {"unit": None}}]}
        repeated = call("last")
        for _ in range(32):
            repeated = {"let": [call("case.valid"), repeated]}
        ops = [{"put": ["case.valid", good]}, {"put": ["case.unsupported", refused]},
               {"put": ["alias.entry", alias]}, {"put": ["last", good]},
               {"put": ["repeated.entry", definition("bytes", repeated)]},
               {"put": ["main", refused]}, {"put": ["other.entry", depends]}]
        req = dict(jsonrpc="2.0", id=1, method="txn.commit", params=dict(base=1, ops=ops))
        raw = subprocess.check_output([BIN / "noema.exe", "--db", cls.store, "rpc"],
                                      input=json.dumps(req).encode() + b"\n")
        if not json.loads(raw).get("result", {}).get("committed"):
            raise RuntimeError(raw)

    def check(self, flags, rc, detail):
        result = subprocess.run([AGREE, "--store", self.store, *flags], capture_output=True)
        output = (result.stdout + result.stderr).decode()
        self.assertEqual(result.returncode, rc, output)
        self.assertIn(detail, output)

    def test_compiled_exact_set(self):
        self.check(["--cases", "case.val", "--expect", "case.valid", "--run", "--debug"],
                   0, "2 runs agree, 0 trapped, 0 failed")

    def test_real_main_is_preserved(self):
        for prefix in ["main", "other."]:
            with self.subTest(prefix=prefix):
                self.check(["--cases", prefix], 1, "prim.fFma")

    def test_alias_and_repeated_dependency(self):
        for name in ("alias.entry", "repeated.entry"):
            with self.subTest(name=name):
                self.check(["--cases", name, "--expect", name, "--run", "--debug"],
                           0, "2 runs agree, 0 trapped, 0 failed")

    def test_empty_and_partial_sets(self):
        self.check(["--cases", "absent.", "--run", "--debug"], 1, "no agreement cases")
        self.check(["--only", "valid", "--expect", "case.valid", "--expect", "case.absent", "--run"],
                   1, "selection differs")
        self.check(["--only", "valid", "--expect", "case.other", "--run"], 1, "selection differs")

    def test_invalid_options(self):
        for flags, detail in [(["--cases"], "missing value"), (["--debug"], "requires --run"),
                              (["--expect", "a", "--expect", "a", "--run"], "duplicate case"),
                              (["--diagnostic", "--expect", "a", "--run"], "cannot certify"),
                              (["--strict"], "requires --run"), (["--runs"], "unknown option")]:
            with self.subTest(flags=flags):
                self.check(flags, 2, detail)

    def test_mixed_store(self):
        self.check(["--cases", "case."], 1, "incomplete Rust agreement")
        self.check(["--cases", "case.", "--diagnostic"], 0, "1 refused by the scan")


if __name__ == "__main__":
    unittest.main()
