import NoemaShell.SortAnalysis

/-! Structural controls for diagnostics of Lean sort dependencies (WG-7179). -/
namespace CheckSortAnalysis
open Lean Meta NoemaShell.SortAnalysis

abbrev Scalar := Nat
def Flag := True
def choose (n : Nat) : Type := Fin n
def condition (n : Nat) : Prop := n = 0
def withProof (_ : True) := 0

-- The spelling suggests elimination, but this is just a rank-1 identity.
def fake.elim (α : Type) (x : α) := x
def delayed (_ : Nat) (α : Type) (x : α) := x
def wrapped (xs : List Type) := xs
def unusedFamily (f : Nat → Type) (n : Nat) (_ : f n) := n
def select.{u} (f : Nat → Sort u) (n : Nat) (h : f n) : f n := h
def renamed.{u} (g : Nat → Sort u) (k : Nat) (v : g k) : g k := v
def localProp (n : Nat) : Nat :=
  let p := n = 0
  if p then 1 else 0
def caller (n : Nat) := Nat.bitwise and n 7

private def expect (n : Name) (kind : String) : MetaM Diagnostic := do
  let d ← analyze n n
  unless d.kind == kind && d.firstSort.isSome == (kind != "ordinary") do
    throwError "unexpected sort diagnostic for {n}: {(toJson d).compress}"
  return d

private def check : MetaM Unit := do
  let a ← expect ``Scalar "typeAlias"
  unless a.isAbbrev && a.result.level == some "1" do throwError "lost abbreviation or level"
  let _ ← expect ``Flag "propAlias"
  let _ ← expect ``choose "typeFamily"
  let p ← expect ``condition "propFamily"
  unless p.result.level == some "0" do throwError "lost Prop universe"
  let w ← expect ``withProof "ordinary"
  unless w.binders.map (·.role) == #["proof"] do throwError "proof classified as a proposition"
  let id ← expect ``fake.elim "ordinary"
  unless id.binders.map (·.role) == #["leadingParameter", "value"] &&
      id.result.dependencies == #[0] do throwError "failed to skip supported parameter"
  let late ← expect ``delayed "sortParameter"
  unless late.firstSort.bind (·.index) == some 1 do throwError "lost nonleading type binder"
  let box ← expect ``wrapped "nestedSort"
  unless box.firstSort.map (·.path) == some ["argument"] do throwError "lost nested sort path"
  let _ ← expect ``unusedFamily "nestedSort"
  for n in [``select, ``renamed] do
    let d ← expect n "dependentMotive"
    unless d.binders.map (·.role) == #["motive", "value", "sortPolymorphic"] &&
        d.binders.map (·.dependencies) == #[#[], #[], #[0, 1]] &&
        d.result.dependencies == #[0, 1] && d.universes == ["u"] &&
        d.firstSort.map (·.sort) == some "sort" do throwError "motive dependencies for {n}"
  let l ← expect ``localProp "bodySort"
  unless l.firstSort.bind (·.localName) == some "p" do throwError "lost local proposition"
  let c ← analyze ``caller ``Nat.bitwise
  let some s := c.firstSort | throwError "missing sort in recursive dependency"
  unless c.kind == "runtimeConsumer" && c.binders.size == 1 &&
      s.owner == (Compiler.mkUnsafeRecName ``Nat.bitwise).toString &&
      s.sort == "prop" && s.path.getLast? == some "letType" do
    throwError "confused caller and recursive dependency: {(toJson c).compress}"

run_meta check

end CheckSortAnalysis
