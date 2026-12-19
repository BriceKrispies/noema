"""WG-7179. Run python -B scripts/test-lean-reassociate.py after building LeanElab.GrammarWorker."""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
WRITER = ROOT / "scripts/LeanReassociate.lean"

# Distinct physical line endings and an earlier comment and sibling with the
# same text make a normalized offset or a first-text-match edit observable.
DUPLICATE = "a ++ /- π -/ β ++ c"
GROUPED = "(a ++ β /- inner -/) ++ -- outer\r\n           c"
SOURCE = (
    f"-- λ {DUPLICATE}\n"
    "namespace Probe\r\n"
    "mutual\r\n"
    "def sibling (a β c : List Nat) : List Nat := " + DUPLICATE + "\r\n"
    "def choose (a β c : List Nat) (n : Nat) : List Nat :=\r\n"
    "  match n with\r\n"
    f"  | 0 => {DUPLICATE}\r\n"
    f"  | 1 => {DUPLICATE}\r\n"
    "  | 2 => a ++ (β ++ c)\r\n"
    f"  | _ => {GROUPED}\r\n"
    "end\r\n"
    "local instance : HAppend (List Nat) (List Nat) (List Nat) where\r\n"
    "  hAppend xs _ := xs.reverse\r\n"
    "def excluded (a β c : List Nat) (x y z : String) (p q r : Array Nat) :=\r\n"
    "  (a ++ β ++ c, x ++ y ++ z, p ++ q ++ r)\r\n"
    "end Probe\r\n"
).encode("utf-8")

# Append a driver to the unchanged source for --stdin. All calls share a Lean
# process, and the compiler leaves no generated modules in the checkout.
DRIVER = r"""
private def exerciseWriter : IO Unit := do
  let some dir ← IO.getEnv "NOEMA_REASSOCIATE_TMP" | throw (IO.userError "missing test root")
  let root := System.FilePath.mk dir
  let path := (root / "Fixture.lean").toString
  let requests : List (String × String × Option Nat) := [
    ("sites", "Probe.choose", none),
    ("duplicate", "Probe.choose", some 1),
    ("grouped", "Probe.choose", some 2),
    ("wrongDecl", "Other.choose", some 0),
    ("pastEnd", "Probe.choose", some 3),
    ("excluded", "Probe.excluded", none)]
  let mut results := #[]
  for (key, decl, ordinal) in requests do
    let output := (root / (key ++ ".lean")).toString
    let row ← try LeanReassociate.run path decl (ordinal.map (output, ·))
              catch e => pure (Lean.Json.str e.toString)
    results := results.push (key, row)
  IO.FS.writeFile (root / "results.json") (Lean.Json.mkObj results.toList).compress
"""


class Reassociate(unittest.TestCase):
    def test_typed_writer(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            fixture = root / "Fixture.lean"
            fixture.write_bytes(SOURCE)
            env = dict(os.environ, NOEMA_REASSOCIATE_TMP=folder)
            env.setdefault("LEAN_PATH", str(ROOT / ".lake/build/lib/lean"))
            program = WRITER.read_bytes() + (DRIVER + "\n#eval exerciseWriter\n").encode()
            run = subprocess.run(
                ["lean", "-DwarningAsError=true", "--stdin"], cwd=ROOT,
                input=program, env=env, capture_output=True,
            )
            self.assertEqual(run.returncode, 0, (run.stdout + run.stderr).decode("utf-8", "replace"))
            results = json.loads((root / "results.json").read_bytes())
            sites = results["sites"]
            self.assertEqual(len(sites), 3)
            for i, (branch, old, new) in enumerate([
                ("0", DUPLICATE, "a ++ /- π -/ (β ++ c)"),
                ("1", DUPLICATE, "a ++ /- π -/ (β ++ c)"),
                ("_", GROUPED, "a ++ (β /- inner -/ ++ -- outer\r\n           c)"),
            ]):
                marker = f"| {branch} => ".encode()
                start = SOURCE.index(marker) + len(marker)
                stop = start + len(old.encode())
                self.assertEqual(sites[i], dict(
                    declaration="Probe.choose", ordinal=i, startByte=start, endByte=stop,
                    before=old, after=new, operands=["a", "β", "c"],
                ))
                if i:
                    key = "duplicate" if i == 1 else "grouped"
                    self.assertEqual(results[key], sites[i])
                    self.assertEqual((root / f"{key}.lean").read_bytes(),
                                     SOURCE[:start] + new.encode() + SOURCE[stop:])
            self.assertEqual(results["excluded"], [])
            self.assertIn("expected a local definition Other.choose", results["wrongDecl"])
            self.assertIn("no list append reassociation 3 in Probe.choose", results["pastEnd"])
            self.assertFalse((root / "wrongDecl.lean").exists())
            self.assertFalse((root / "pastEnd.lean").exists())
            self.assertEqual(fixture.read_bytes(), SOURCE)


if __name__ == "__main__":
    unittest.main()
