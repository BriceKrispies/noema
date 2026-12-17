"""Check indexed Lean source bindings and regenerated families on the combined build."""
import os
from pathlib import Path
import subprocess
import tempfile


SOURCE = """namespace Laws
inductive Reach (p : Nat) : Nat → Nat → Prop where
  | stop (x : Nat) : Reach p x x
  | next (x y : Nat) : Reach p x y → Reach p y x

inductive Marked : List Bool → List Bool → Nat → Bool → Prop where
  | seen (xs ys : List Bool) : Marked xs ys xs.length .true

inductive Offset : Int → Prop where
  | minus : Offset (-3)
  | plus (x : Int) : Offset (x + 7)

mutual
inductive Even : Nat → Prop where
  | zero : Even 0
  | step (x : Nat) : Odd x → Even (Nat.succ x)
inductive Odd : Nat → Prop where
  | step (x : Nat) : Even x → Odd (Nat.succ x)
end
end Laws
"""


PROBE = r"""
import LeanElab.ProofWorker
import RelationFixture
open Lean
run_meta do
  let env ← getEnv
  let mn := `RelationFixture
  let some i := env.getModuleIdx? mn | throwError "missing relation fixture"
  let some md := env.header.moduleData[i.toNat]? | throwError "missing relation data"
  let src ← IO.FS.readFile "RelationFixture.lean"
  let base ← importModules md.imports {}
  let load := fun (imports : Array Import) => do
    unless imports == md.imports do throw (IO.userError "relation probe changed imports")
    pure base
  let check (label : String) (text : String) (constants : Array ConstantInfo) (expected : Bool) :
      CoreM Unit := do
    let data := { md with constants, constNames := constants.map (·.name) }
    let (covered, _, why) ← LeanElab.Proof.commands env mn data text env (some load)
    unless covered == expected do
      throwError "relation coverage {label}: {covered}, reason {why}, expected {expected}"
  check "complete" src md.constants true
  let change := fun (old new : String) => do
    let changed := src.replace old new
    if changed == src then throwError "unchanged relation fixture {old}"
    check old changed md.constants false
  change "Nat → Nat → Prop" "Bool → Nat → Prop"
  change "Nat → Nat → Prop" "Nat → Prop"
  change "(p : Nat)" "(p : Bool)"
  change "Reach (p : Nat) : Nat → Nat" "Reach : Nat → Nat → Nat"
  change "stop (x : Nat)" "stop (x : Bool)"
  change "stop (x : Nat)" "stop {x : Nat}"
  change "Reach p y x" "Reach p x y"
  change "Reach p x y →" "Reach p y x →"
  change "Even 0" "Even 1"
  change "Even (Nat.succ x)" "Even (Nat.pred x)"
  change "Odd x →" "Odd (Nat.succ x) →"
  change "List Bool" "List Nat"
  change "Marked xs ys" "Marked ys xs"
  change "Offset (-3)" "Offset (-4)"
  change "Offset (x + 7)" "Offset (x + 8)"
  change "xs.length .true" "ys.length .true"
  change "xs.length .true" "xs.length .false"
  change "xs.length .true" "xs.reverse .true"
  change "Odd x →" "Even x →"
  change "Nat → Nat → Prop" "Nat → Nat → Type"
  change "inductive Reach" "unsafe inductive Reach"
  change "  | stop (x : Nat) : Reach p x x\n  | next (x y : Nat) : Reach p x y → Reach p y x"
    "  | next (x y : Nat) : Reach p x y → Reach p y x\n  | stop (x : Nat) : Reach p x x"
  for name in [`Laws.Reach, `Laws.Reach.stop, `Laws.Reach.rec, `Laws.Reach.casesOn,
      `Laws.Reach.recOn, `Laws.Reach.below, `Laws.Reach.below.next, `Laws.Reach.below.rec,
      `Laws.Reach.below.casesOn, `Laws.Reach.brecOn, `Laws.Odd, `Laws.Even.step] do
    let subset := md.constants.filter (·.name != name)
    unless subset.size + 1 == md.constants.size do throwError "missing probe declaration {name}"
    check name.toString src subset false
  let some (.defnInfo d) := md.constants.find? (·.name == `Laws.Reach.casesOn) |
    throwError "missing helper"
  let altered := ConstantInfo.defnInfo { d with
    value := .letE `unused (.const ``True []) (.const ``True.intro []) d.value false }
  check "altered helper" src (md.constants.map fun ci => if ci.name == d.name then altered else ci) false
  for name in [`Laws.Reach.stray, mkPrivateName (env.setMainModule mn) `Laws.Reach.unrelated] do
    let extra := ConstantInfo.defnInfo { d with name, all := [name] }
    check name.toString src (md.constants.push extra) false
"""


def main():
    root = Path(__file__).resolve().parents[1]
    with tempfile.TemporaryDirectory(prefix="lean-relation-") as tmp:
        folder = Path(tmp)
        env = dict(os.environ, LEAN_PATH=os.pathsep.join(
            [str(folder), str(root / ".lake/build/lib/lean")]))
        (folder / "lean-toolchain").write_bytes((root / "lean-toolchain").read_bytes())
        (folder / "RelationFixture.lean").write_bytes(SOURCE.encode())
        lean = ["lean", "-DwarningAsError=true"]
        subprocess.run([*lean, "-o", "RelationFixture.olean", "RelationFixture.lean"],
                       cwd=folder, env=env, check=True)
        subprocess.run([*lean, "--stdin"], cwd=folder, env=env, input=PROBE.encode(), check=True)
    print("PASS: indexed relation bindings, mutual groups and generated members")


if __name__ == "__main__":
    main()
