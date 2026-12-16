"""Check source-driven projection discovery on a fresh, unrelated Lean module."""
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch


HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("planner", HERE / "plan-lean-projections.py")
plan = importlib.util.module_from_spec(spec)
spec.loader.exec_module(plan)

SOURCE = b"""
namespace Specimen
structure Pair where
  a : Nat
  b : Nat
structure Bundle where
  items : Pair
  tag : Bool
  offset : Int
  text : String
  byte : UInt8
structure Loop where
  next : Loop
abbrev Index := Nat
structure Alias where
  field : Index
structure Unsupported where
  first : Nat
  unused : List Nat
def plain (p : Pair) : Nat := p.b
end Specimen
"""
PAIR = dict(record="Specimen.Pair", fields=["Nat", "Nat"])
BUNDLE = dict(record="Specimen.Bundle", fields=[PAIR, "Bool", "Int", "String", "UInt8"])


class ProjectionPlanner(unittest.TestCase):
    def test_original_declaration_and_owner(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            (root / "Specimen.lean").write_bytes(SOURCE)
            env = dict(os.environ, LEAN_PATH=str(root))
            subprocess.run(["lean", "-DwarningAsError=true", "-o", "Specimen.olean", "Specimen.lean"],
                           env=env, cwd=root, check=True)
            requests = [dict(module="Specimen", name="Specimen." + field)
                        for field in ["Pair.b", "Bundle.items", "Bundle.offset", "Loop.next",
                                      "Alias.field", "Unsupported.first", "plain", "missing"]]
            requests.append(dict(module="Init", name="Specimen.Pair.b"))
            result = subprocess.run(["lean", "--run", HERE / "ProjectionShapes.lean"],
                                    env=env, cwd=root, input=json.dumps(requests).encode(),
                                    stdout=subprocess.PIPE, check=True)
            rows = json.loads(result.stdout)
            self.assertEqual(len(rows), len(requests))
            for req, row in zip(requests, rows):
                self.assertEqual(req, {k: row[k] for k in req})
            self.assertEqual(rows[0], dict(**requests[0], domain=PAIR, result="Nat", index=1))
            self.assertEqual(rows[1], dict(**requests[1], domain=BUNDLE, result=PAIR, index=0))
            self.assertEqual(rows[2], dict(**requests[2], domain=BUNDLE, result="Int", index=2))
            for row in rows[3:]:
                self.assertTrue(row["reason"])
                self.assertNotIn("index", row)

    def test_varied_inputs(self):
        rows = plan.samples(BUNDLE)
        self.assertEqual(rows, plan.samples(BUNDLE))
        self.assertTrue(any(a != b for (a, b), *_ in rows))
        self.assertEqual({row[1] for row in rows}, {False, True})
        self.assertTrue(any(row[2] < 0 for row in rows))
        self.assertTrue(any(row[3] for row in rows))
        self.assertIn(255, [row[4] for row in rows])
        bits = dict(record="Bits", fields=["Bool"] * 64)
        self.assertEqual(len(set(zip(*plan.samples(bits)))), 64)

    def test_only_discovery_can_reuse_byte_identical_worktree_sources(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            out = root / "Specimen.olean"
            out.touch()
            original = plan.base.REPO / "Specimen.lean"
            cached = root / "Specimen.lean"
            cached.write_bytes(SOURCE)
            trace = out.with_suffix(".trace")
            trace.write_bytes(plan.base.encode(dict(synthetic=False, inputs=[[str(cached), "hash"]])))
            with patch.object(plan, "registered_roots", return_value=set()), self.assertRaises(ValueError):
                plan.discovery_origin(out, original, SOURCE)
            with patch.object(plan, "registered_roots", return_value={root}):
                self.assertEqual(plan.discovery_origin(out, original, SOURCE), cached)
                with self.assertRaises(ValueError):
                    plan.base.check_origin(out, original)
                with self.assertRaises(ValueError):
                    plan.discovery_origin(out, plan.base.REPO / "other" / cached.name, SOURCE)
                cached.write_bytes(SOURCE + b"\n")
                with self.assertRaises(ValueError):
                    plan.discovery_origin(out, original, SOURCE)

    def test_scope_omissions_and_identity(self):
        module = "Specimen"
        source = dict(module=module, path="Specimen.lean", sha256=plan.base.digest(SOURCE))
        def checked(name):
            return dict(module=module, name=name, id=f"lean.eval.{source['sha256']}.{name}")

        first, second = checked("Specimen.Pair.b"), checked("Specimen.plain")
        shape = dict(module=module, name=first["name"], domain=PAIR, result="Nat", index=1)
        reason = dict(module=module, name=second["name"], reason="not a structure projection")
        report = dict(sources=[source], checkedDefinitions=[second, first])
        pin = "a" * 40
        root = "ingest.root:test:" + "b" * 40 + ":" + "c" * 64
        with patch.object(plan, "check_pin", return_value=""), \
                patch.object(plan, "toolchain", return_value=("lean", {})), \
                patch.object(plan, "check_source"), \
                patch.object(plan, "read_shapes", return_value=[shape, reason]) as read, \
                patch.object(plan.base, "git", side_effect=[b"b" * 40, SOURCE]):
            inventory, batches = plan.plan(pin, root, report)
            self.assertEqual(inventory["checkedDefinitions"], 2)
            self.assertEqual(inventory["planned"], 1)
            self.assertEqual(inventory["omitted"], [reason])
            summary, = inventory["batches"]
            batch = batches[summary["file"]]
            self.assertEqual(plan.base.digest(plan.base.encode(batch)), summary["sha256"])
            self.assertEqual(batch["tasks"], [plan.challenge(source, shape)])
            for rows in [[shape], [reason, shape], [shape, dict(reason, reason="missing declaration")]]:
                read.return_value = rows
                with self.assertRaises(ValueError):
                    plan.plan(pin, root, report)
        for bad in [dict(first, id=second["id"]), dict(first, module="Wrong")]:
            with self.assertRaises(ValueError):
                plan.catalog(dict(report, checkedDefinitions=[bad]))
        for bad in [dict(shape, index=True), dict(shape, index=2), dict(shape, result="Int")]:
            with self.assertRaises(ValueError):
                plan.challenge(source, bad)


if __name__ == "__main__":
    unittest.main()
