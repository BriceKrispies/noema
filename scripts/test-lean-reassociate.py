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
SUM = "( /- lhs -/ a + 2 * β) + c"
PRODUCT = "a * β * (c + 1)"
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
    "theorem permuted (a b c : Nat) : a + b + c = b + (a + c) := by\r\n"
    "  rw [Nat.add_comm a b, Nat.add_assoc]\r\n"
    "def arithmetic (a β c : Nat) : Nat × Nat :=\r\n"
    f"  ({SUM}, {PRODUCT})\r\n"
    "def fragile (a b c : Nat) := a + b + c\r\n"
    "example (a b c : Nat) : fragile a b c = a + b + c := rfl\r\n"
    "local instance : HAdd Nat Nat Nat where\r\n"
    "  hAdd := Nat.add\r\n"
    "def shadow (a b c : Nat) := a + b + c\r\n"
    "local instance : HAppend (List Nat) (List Nat) (List Nat) where\r\n"
    "  hAppend xs _ := xs.reverse\r\n"
    "def excluded (a β c : List Nat) (x y z : String) (p q r : Array Nat) :=\r\n"
    "  (a ++ β ++ c, x ++ y ++ z, p ++ q ++ r)\r\n"
    "end Probe\r\n"
).encode("utf-8")

# A genuine theorem declaration whose proof depends on an extra assumption.
UNTRUSTED = b"""axiom missing (a b c : Nat) : a + b + c = a + (b + c)
theorem assumed (a b c : Nat) : a + b + c = a + (b + c) := missing a b c
def add (a b c : Nat) := a + b + c
"""

# Append a driver to the unchanged source for --stdin. All calls share a Lean
# process, and the compiler leaves no generated modules in the checkout.
DRIVER = r"""
-- Use the generic proof matcher on a non-infix theorem independently of
-- the punctuation inverse. None of the arguments are supplied by name.
private def exerciseMatcher : Lean.MetaM Unit := do
  let xs ← Lean.Meta.mkListLit (Lean.mkConst ``Nat) [Lean.mkNatLit 7]
  let once ← Lean.Meta.mkAppM ``List.reverse #[xs]
  let twice ← Lean.Meta.mkAppM ``List.reverse #[once]
  let some result ← LeanReassociate.rewriteBy? ``List.reverse_reverse twice
    | throwError "double reverse was not matched"
  unless result.rhs == xs do throwError "double reverse returned another list"
  let .ok eq := Lean.Kernel.check (← Lean.getEnv) (← Lean.getLCtx) result.proof
    | throwError "bad proof"
  unless eq == (← Lean.Meta.mkEq twice xs) do throwError "wrong proof endpoints"

private def exerciseWriter : IO Unit := do
  let some dir ← IO.getEnv "NOEMA_REASSOCIATE_TMP" | throw (IO.userError "missing test root")
  let root := System.FilePath.mk dir
  let path := (root / "Fixture.lean").toString
  let requests : List (String × String × Option Nat × Lean.Name) := [
    ("sites", "Probe.choose", none, ``List.append_assoc),
    ("duplicate", "Probe.choose", some 1, ``List.append_assoc),
    ("grouped", "Probe.choose", some 2, ``List.append_assoc),
    ("wrongDecl", "Other.choose", some 0, ``List.append_assoc),
    ("pastEnd", "Probe.choose", some 3, ``List.append_assoc),
    ("excluded", "Probe.excluded", none, ``List.append_assoc),
    ("sum", "Probe.arithmetic", some 0, ``Nat.add_assoc),
    ("product", "Probe.arithmetic", some 0, ``Nat.mul_assoc),
    ("permuted", "Probe.arithmetic", none, `Probe.permuted),
    ("shadow", "Probe.shadow", none, ``Nat.add_assoc),
    ("fragile", "Probe.fragile", some 0, ``Nat.add_assoc),
    ("untrusted", "add", some 0, `assumed)]
  let mut results := #[]
  for (key, decl, ordinal, rule) in requests do
    let source := if key == "untrusted" then (root / "Bad.lean").toString else path
    let output := (root / (key ++ ".lean")).toString
    let row ← try LeanReassociate.run source decl (ordinal.map (output, ·)) rule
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
            (root / "Bad.lean").write_bytes(UNTRUSTED)
            env = dict(os.environ, NOEMA_REASSOCIATE_TMP=folder)
            env.setdefault("LEAN_PATH", str(ROOT / ".lake/build/lib/lean"))
            program = WRITER.read_bytes() + (DRIVER + "\n#eval exerciseMatcher\n#eval exerciseWriter\n").encode()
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
            for key, old, new, operands in [
                ("sum", SUM, " /- lhs -/ a + (2 * β + c)", ["a", "2 * β", "c"]),
                ("product", PRODUCT, "a * (β * (c + 1))", ["a", "β", "(c + 1)"]),
            ]:
                start = SOURCE.index(old.encode())
                stop = start + len(old.encode())
                self.assertEqual(results[key], dict(
                    declaration="Probe.arithmetic", ordinal=0, startByte=start,
                    endByte=stop, before=old, after=new, operands=operands,
                ))
                self.assertEqual((root / f"{key}.lean").read_bytes(),
                                 SOURCE[:start] + new.encode() + SOURCE[stop:])
            self.assertEqual(results["permuted"], [])
            self.assertEqual(results["shadow"], [])
            self.assertIsInstance(results["fragile"], str)
            self.assertNotIn("no Nat.add_assoc reassociation", results["fragile"])
            self.assertIn("unapproved axiom missing in assumed", results["untrusted"])
            for key in ("fragile", "untrusted"):
                self.assertFalse((root / f"{key}.lean").exists())
            self.assertEqual(fixture.read_bytes(), SOURCE)


if __name__ == "__main__":
    unittest.main()
