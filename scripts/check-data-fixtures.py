"""Exercise checked data-family commands against isolated, locally compiled fixtures.

Run on the combined stack with python -B scripts/check-data-fixtures.py.
The fixtures are imported as data, outside the command parser's environment.
"""

import os
from pathlib import Path
import subprocess
import tempfile


SOURCE = """namespace DataFixture
structure Triple where
  left : String
  right : String
  index : Nat
structure Pair (A : Type) {B : Type} : Type where
  pack ::
  item : A
  other : B
  rest : List A
end DataFixture
"""

PROBE = r"""
import LeanElab.ProofWorker
open Lean
run_meta do
  let parser ← getEnv
  let mn := `DataFixture
  let env ← importModules #[{module := mn}] {} (loadExts := false)
  let some idx := env.getModuleIdx? mn | throwError "missing test module"
  let some md := env.header.moduleData[idx.toNat]? | throwError "missing module data"
  let src ← IO.FS.readFile "DataFixture.lean"
  let check (label : String) (data : ModuleData) (text : String) (expected : Bool) : CoreM Unit := do
    let (ok, proofOnly, why) ← LeanElab.Proof.commands parser mn data text env
    unless ok == expected && (!ok || !proofOnly) do
      throwError "unexpected data record coverage {ok} ({why}) for {label}, expected {expected}"
  check "complete" md src true
  for (before, after) in [
      ("left : String", "left : Other.String"),
      ("left : String", "left : Nat"),
      ("left : String", "left : String := \"\""),
      ("left : String\n  right : String", "right : String\n  left : String"),
      ("  right : String\n", ""),
      ("index : Nat", "index : Nat\n  deriving Repr"),
      ("(A : Type)", "(A : Prop)"),
      ("{B : Type}", "(B : Type)"),
      ("item : A", "item : B"),
      ("rest : List A", "rest : List B"),
      ("pack ::", "otherCtor ::"),
      (": Type where", ": Prop where")] do
    let updated := src.replace before after
    if updated == src then throwError "unchanged negative control: {before}"
    check after md updated false
  let triple := `DataFixture.Triple
  for leaf in [`mk, `rec, `left, `casesOn, `recOn, `ctorIdx, `mk._flat_ctor,
      `noConfusion, `noConfusionType, `mk.noConfusion, `_sizeOf_1, `_sizeOf_inst,
      `mk.sizeOf_spec, `mk.inj, `mk.injEq] do
    let n := triple ++ leaf
    let subset := md.constants.filter (·.name != n)
    unless subset.size < md.constants.size do throwError "missing control declaration {n}"
    check n.toString {md with constants := subset, constNames := subset.map (·.name)} src false
  let some (.defnInfo right) := env.find? (triple ++ `right) | throwError "missing right projection"
  let changed := md.constants.map fun ci => match ci with
    | .defnInfo d => if d.name == triple ++ `left then
        ConstantInfo.defnInfo {d with value := right.value} else ci
    | _ => ci
  check "changed equal-typed projection body" {md with constants := changed} src false
  let (wrongOwner, _, _) ← LeanElab.Proof.commands parser `Lean md src env
  if wrongOwner then throwError "wrong module owner accepted"
"""


def main():
    root = Path(__file__).resolve().parents[1]
    with tempfile.TemporaryDirectory(prefix="checked-data-") as temp:
        folder = Path(temp)
        env = dict(os.environ, LEAN_PATH=os.pathsep.join((temp, str(root / ".lake/build/lib/lean"))))
        (folder / "lean-toolchain").write_bytes((root / "lean-toolchain").read_bytes())
        (folder / "DataFixture.lean").write_bytes(SOURCE.encode())
        lean = ["lean", "-DwarningAsError=true"]
        subprocess.run([*lean, "-o", "DataFixture.olean", "DataFixture.lean"],
                       cwd=folder, env=env, check=True)
        subprocess.run([*lean, "--stdin"], input=PROBE.encode(), cwd=folder, env=env, check=True)
    print("PASS: regenerated data families, source signatures, owners and ordered projection bodies")


if __name__ == "__main__":
    main()
