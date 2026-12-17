"""Exercise nested indexed families and local predicates on the combined Lean build."""
import json
import os
import runpy
from pathlib import Path
import subprocess
import tempfile


SOURCE = """namespace Laws
inductive Across (r : Nat → Prop) : List Nat → Prop where
  | nil : Across r []
  | cons (x : Nat) (xs : List Nat) : r x → Across r xs → Across r (x :: xs)

mutual
inductive Tree (p : Nat) : Nat → Prop where
  | leaf : Tree p p
  | branch (xs : List Nat) : Across (Tree p) xs → Tree p xs.length
  | mark (x : Nat) : Mark p x → Tree p x
inductive Mark (p : Nat) : Nat → Prop where
  | tag (x : Nat) : Tree p x → Mark p (Nat.succ x)
end

abbrev Trees (p : Nat) := Across (Tree p)
def Accepts (p : Nat) (xs : List Nat) : Prop := Trees p xs
inductive Done (p : Nat) : List Nat → Prop where
  | finish (xs : List Nat) : Accepts p xs → Done p (p :: xs)
end Laws
"""


PROBE = r"""import LeanElab.ProofWorker
import NestedFixture
open Lean
run_meta do
  let env ← getEnv
  let mn := `NestedFixture
  let some i := env.getModuleIdx? mn | throwError "no fixture module"
  let some md := env.header.moduleData[i.toNat]? | throwError "no fixture module data"
  let src ← IO.FS.readFile "NestedFixture.lean"
  let base ← importModules md.imports {}
  let load := fun (imports : Array Import) => do
    unless imports == md.imports do throw (IO.userError "unexpected imports")
    pure base
  let check (label : String) (text : String) (constants : Array ConstantInfo) (expected : Bool) :
      CoreM Unit := do
    let data := { md with constants, constNames := constants.map (·.name) }
    let (ok, _, why) ← LeanElab.Proof.commands env mn data text env (some load)
    unless ok == expected do throwError "{label}: coverage {ok}, expected {expected}, reason {why}"
  check "complete" src md.constants true
  let change := fun (old new : String) => do
    let changed := src.replace old new
    if changed == src then throwError "unchanged control {old}"
    check old changed md.constants false
  change "Across (Tree p) xs" "Across (Mark p) xs"
  change "abbrev Trees (p : Nat)" "abbrev Trees (p : Bool)"
  change "abbrev Trees" "def Trees"
  change ":= Across (Tree p)" ":= Across (Mark p)"
  change ":= Trees p xs" ":= Trees (Nat.succ p) xs"
  change "Accepts p xs →" "Trees p xs →"
  change "def Accepts" "private def Accepts"
  let defn := "def Accepts (p : Nat) (xs : List Nat) : Prop := Trees p xs\n"
  check "forward dependency" ((src.replace defn "").replace "end Laws" (defn ++ "end Laws"))
    md.constants false
  for name in [`Laws.Tree.rec_1, `Laws.Tree.below_1, `Laws.Tree.below_1.nil,
      `Laws.Tree.below_1.cons, `Laws.Tree.below_1.rec, `Laws.Tree.below_1.casesOn,
      `Laws.Tree.brecOn_1, `Laws.Mark.below, `Laws.Accepts, `Laws.Trees] do
    let subset := md.constants.filter (·.name != name)
    unless subset.size + 1 == md.constants.size do throwError "no declaration {name}"
    check name.toString src subset false
  let mutate := fun (replacement : ConstantInfo) => do
    let changed := md.constants.map fun ci => if ci.name == replacement.name then replacement else ci
    if changed == md.constants then throwError "unchanged declaration {replacement.name}"
    check replacement.name.toString src changed false
  let some (.recInfo recVal) := env.find? `Laws.Tree.rec_1 | throwError "missing nested recursor"
  let [nilRule, consRule] := recVal.rules | throwError "missing nested rules"
  mutate (.recInfo {recVal with rules := [nilRule]})
  mutate (.recInfo {recVal with rules := [consRule, nilRule]})
  mutate (.recInfo {recVal with rules := [nilRule, {consRule with rhs := nilRule.rhs}]})
  let some (.inductInfo iv) := env.find? `Laws.Mark | throwError "missing mutual predicate"
  mutate (.inductInfo {iv with numNested := 0})
  for name in [`Laws.Tree.below_1.casesOn, `Laws.Trees, `Laws.Accepts] do
    let some (.defnInfo d) := env.find? name | throwError "missing helper {name}"
    mutate (.defnInfo {d with value := .letE `unused (mkConst ``True) (mkConst ``True.intro) d.value false})
  let some (.thmInfo th) := env.find? `Laws.Tree.brecOn_1 | throwError "missing nested theorem"
  mutate (.thmInfo {th with value := .letE `unused (mkConst ``True) (mkConst ``True.intro) th.value false})
"""


def main():
    root = Path(__file__).resolve().parents[1]
    with tempfile.TemporaryDirectory(prefix="lean-nested-") as tmp:
        folder = Path(tmp)
        env = dict(os.environ, LEAN_PATH=os.pathsep.join(
            [str(folder), str(root / ".lake/build/lib/lean")]))
        (folder / "lean-toolchain").write_bytes((root / "lean-toolchain").read_bytes())
        (folder / "NestedFixture.lean").write_bytes(SOURCE.encode())
        lean = ["lean", "-DwarningAsError=true"]
        subprocess.run([*lean, "-o", "NestedFixture.olean", "NestedFixture.lean"],
                       cwd=folder, env=env, check=True)
        subprocess.run([*lean, "--stdin"], cwd=folder, env=env, input=PROBE.encode(), check=True)
        judge = runpy.run_path(str(root / "scripts/check-logical-claims.py"))
        targets = ["Laws.Tree.rec_1","Laws.Tree.rec","Laws.Mark.rec","Laws.Tree.below_1.rec"]
        probe = judge["probe"]({"tasks": [{"module": "NestedFixture", "name": n} for n in targets]})
        result = subprocess.run([*lean, "--stdin"], input=probe, cwd=folder, env=env,
                                stdout=subprocess.PIPE, check=True)
        rows = [json.loads(line) for line in result.stdout.splitlines()]
        assert [(r["name"], r["role"]) for r in rows] == [(n, "recursor") for n in targets]
    print("PASS: nested relation recursors, below families and local dependencies")


if __name__ == "__main__":
    main()
