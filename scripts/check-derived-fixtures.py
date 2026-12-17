"""Check exact derivation replay, source anchors and refusals on the built stack."""

import json
import os
import runpy
from pathlib import Path
import subprocess
import tempfile


SOURCE = """namespace DerivedFixture
structure Row where
  left : String
  right : String
  index : Nat
  deriving Repr, Inhabited, BEq, DecidableEq
end DerivedFixture
"""

# The compiler uses project-local instances for the later groups. Only
# the earlier group may be retained by isolated derivation replay.
TRAP = """namespace DerivedTrap
structure Before where
  index : Nat
  deriving Inhabited
local instance (priority := high) allEqual : BEq Nat where
  beq _ _ := true
structure Changed where
  index : Nat
  deriving BEq
example : (Changed.mk 1 == Changed.mk 2) = true := rfl
local instance (priority := high) altered : Inhabited Nat where
  default := 37
structure ChangedDefault where
  index : Nat
  deriving Inhabited
example : (default : ChangedDefault).index = 37 := rfl
end DerivedTrap
"""

PROBE = r"""
import LeanElab.ProofWorker
import LeanElab.FiniteWorker
open Lean LeanElab.Proof
run_meta do
  let parser ← getEnv
  let load (mn : Name) : CoreM (Environment × ModuleData × String) := do
    let env ← importModules #[{module := mn}] {} (loadExts := false)
    let some idx := env.getModuleIdx? mn | throwError "missing module {mn}"
    let some md := env.header.moduleData[idx.toNat]? | throwError "no module data for {mn}"
    return (env, md, ← IO.FS.readFile (mn.toString ++ ".lean"))
  let checkDefault (env : Environment) (text : String) (defs : NameSet) (inst record : Name)
      (fields : List Noema.DataVal) : CoreM Unit := do
    let n := inst ++ `default
    let some ci := env.find? n | throwError "missing default {n}"
    let some dictionary := env.find? inst | throwError "missing instance {inst}"
    let digest := Noema.Hash.sha256HexBA text.toUTF8
    let pre := "lean.eval." ++ digest ++ "."
    let id := pre ++ n.toString
    unless (LeanElab.rangeOf env ci).isNone &&
        (← LeanElab.Finite.verified env #[ci] digest).isEmpty do
      throwError "spanless default admitted without replay {n}"
    let (verified, failures) ← LeanElab.Finite.diagnose env #[ci, dictionary] digest defs
    unless failures.isEmpty && verified.size == 2 do
      throwError "missing separate agreements for {n} and {inst}"
    let objects ← IO.ofExcept (LeanElab.Finite.unpack (Noema.Layer1.SourceSeq.pack verified))
    let snap := Noema.Snapshot.ofList objects
    let some first := verified[0]? | throwError "missing default program"
    let (table, _) ← IO.ofExcept (LeanElab.Finite.program first)
    let .con tag 0 [.lit (.str name), .lit (.str entry), hash, _] := table
      | throwError "malformed default program"
    let expected := Noema.DataVal.con (pre ++ record.toString) 0 fields
    unless tag == LeanElab.Finite.dataTy && name == n.toString && entry == id &&
        LeanElab.Finite.dataResult snap id == some expected do
      throwError "wrong default identity or result {n}"
    let wrong := Noema.DataVal.con (pre ++ record.toString) 0 (fields.dropLast ++ [.lit (.int 37)])
    let altered := Noema.DataVal.con tag 0
      [.lit (.str name), .lit (.str entry), hash, .lit (.bytes (Noema.Fast.encodeDataBA wrong))]
    if (LeanElab.Finite.replay snap altered).isOk then throwError "accepted altered result {n}"
  let mn := `DerivedFixture
  let (env, md, src) ← load mn
  let check (label : String) (data : ModuleData) (text : String) (expected : Bool) : CoreM Unit := do
    let generated ← IO.mkRef ({} : NameSet)
    let (ok, proofOnly, why) ← commands parser mn data text env none (some generated)
    unless ok == expected && (!ok || !proofOnly) do
      throwError "unexpected command coverage {ok} ({why}) for {label}"
    let defs ← derivedRecordDefinitions parser mn data text env
    if expected then
      let names := [`instReprRow, `instReprRow.repr, `instInhabitedRow, `instInhabitedRow.default,
        `instBEqRow, `instBEqRow.beq, `instBEqRow.beq.match_1, `instDecidableEqRow,
        `instDecidableEqRow.decEq, `instDecidableEqRow.decEq.match_1]
      unless defs.toList.length == names.length && names.all (fun n => defs.contains (mn ++ n)) do
        throwError "unexpected generated definitions {defs.toList}"
      checkDefault env text (← generated.get) `DerivedFixture.instInhabitedRow `DerivedFixture.Row
        [.lit (.str ""), .lit (.str ""), .lit (.int 0)]
    else unless defs.isEmpty do
      throwError "isolated derivation accepted for {label}"
  check "complete record" md src true
  for (before, after) in [
      ("Repr, Inhabited", "Inhabited, Repr"),
      ("Repr, Inhabited", "Repr, Repr"),
      ("BEq, DecidableEq", "BEq"),
      ("Inhabited", "Other.Inhabited"),
      ("Repr,", "@[expose] Repr,"),
      ("BEq,", "Hashable,"),
      ("left : String", "left : Nat"),
      ("left : String\n  right : String", "right : String\n  left : String"),
      ("namespace DerivedFixture", "namespace Wrong")] do
    let updated := src.replace before after
    if updated == src then throwError "unchanged control {before}"
    check after md updated false
  for leaf in [`instReprRow.repr, `instInhabitedRow.default, `instBEqRow.beq.match_1,
      `instDecidableEqRow.decEq._proof_1, `instDecidableEqRow] do
    let n := mn ++ leaf
    let subset := md.constants.filter (·.name != n)
    unless subset.size < md.constants.size do throwError "missing control {n}"
    check n.toString {md with constants := subset, constNames := subset.map (·.name)} src false
  let row := mkConst (mn ++ `Row)
  let constantTrue := mkLambda `a .default row (mkLambda `b .default row (mkConst ``Bool.true))
  let changed := md.constants.map fun ci => match ci with
    | .defnInfo d => if d.name == mn ++ `instBEqRow.beq then
        .defnInfo {d with value := constantTrue} else ci
    | _ => ci
  check "replaced equality" {md with constants := changed} src false
  let bad := `DerivedTrap
  let (mixed, data, text) ← load bad
  let (ok, _, _) ← commands parser bad data text mixed
  if ok then throwError "claimed complete mixed module"
  let defs ← derivedRecordDefinitions parser bad data text mixed
  unless defs.toList.length == 2 && defs.contains `DerivedTrap.instInhabitedBefore &&
      defs.contains `DerivedTrap.instInhabitedBefore.default do
    throwError "retained altered instance or lost the independently checked group {defs.toList}"
  checkDefault mixed text defs `DerivedTrap.instInhabitedBefore `DerivedTrap.Before [.lit (.int 0)]
  let some changedDefault := mixed.find? `DerivedTrap.instInhabitedChangedDefault.default
    | throwError "missing altered default"
  unless (← LeanElab.Finite.verified mixed #[changedDefault] (Noema.Hash.sha256HexBA text.toUTF8) defs).isEmpty do
    throwError "accepted an unregenerated default from a local instance"
  unless (← derivedRecordDefinitions parser `Lean md src env).isEmpty do
    throwError "accepted wrong module owner"
"""


def main():
    root = Path(__file__).resolve().parents[1]
    with tempfile.TemporaryDirectory(prefix="derived-records-") as temp:
        folder = Path(temp)
        env = dict(os.environ, LEAN_PATH=os.pathsep.join((temp, str(root / ".lake/build/lib/lean"))))
        (folder / "lean-toolchain").write_bytes((root / "lean-toolchain").read_bytes())
        lean = ["lean", "-DwarningAsError=true"]
        for name, source in (("DerivedFixture", SOURCE), ("DerivedTrap", TRAP)):
            (folder / f"{name}.lean").write_bytes(source.encode())
            subprocess.run([*lean, "-o", f"{name}.olean", f"{name}.lean"],
                           cwd=folder, env=env, check=True)
        subprocess.run([*lean, "--stdin"], input=PROBE.encode(), cwd=folder, env=env, check=True)
        judge = runpy.run_path(str(root / "scripts/check-logical-claims.py"))
        targets = ["DerivedFixture.instReprRow","DerivedFixture.instDecidableEqRow","DerivedFixture.instBEqRow","DerivedFixture.instInhabitedRow"]
        probe = judge["probe"]({"tasks": [{"module": "DerivedFixture", "name": n} for n in targets]})
        result = subprocess.run([*lean, "--stdin"], input=probe, cwd=folder, env=env,
                                stdout=subprocess.PIPE, check=True)
        rows = [json.loads(line) for line in result.stdout.splitlines()]
        assert [(r["name"], r["role"]) for r in rows] == [(n, "derived-operation") for n in targets]
    print("PASS: derived records, closed default programs, class anchors, missing helpers and altered instances")


if __name__ == "__main__":
    main()
