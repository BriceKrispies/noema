module

public import Lean.Environment
import all Lean.Util.CollectAxioms

/-! Lean 4.36 can keep the first module index while replacing a compatible
theorem with a later proof. The exported axiom index follows the first
index. Even a unique declaration's entry can describe a different choice
of a transitive proof. Read the actual private kernel bodies throughout. -/
namespace LeanElab.Proof
open Lean

/-- Use Lean's collector without any imported shortcuts. -/
public def axiomDependencies (env : Environment) (n : Name) : Array Name :=
  CollectAxioms.runM (env.setExporting false) (CollectAxioms.collectAndGet (fun _ _ => none) n)

/-- The same edges as Lean.Util.CollectAxioms.collect. In particular an
inductive depends on every constructor, and opaque bodies count. -/
private def dependencies : ConstantInfo → Array Name
  | .quotInfo _ => #[]
  | .inductInfo v => v.type.getUsedConstants ++ v.ctors.toArray
  | .defnInfo v => v.type.getUsedConstants ++ v.value.getUsedConstants
  | .thmInfo v => v.type.getUsedConstants ++ v.value.getUsedConstants
  | .opaqueInfo v => v.type.getUsedConstants ++ v.value.getUsedConstants
  | ci => ci.type.getUsedConstants

/-- Index a batch of roots in one replay. Walk the reachable bodies once,
then propagate each axiom to its users. A cycle (e.g. a constructor and
its inductive) cannot leave an incomplete cached answer for a later root.
Only roots get entries, including an explicit empty array when proved clean. -/
public def axiomIndex (env : Environment) (roots : Array Name) : IO (NameMap (Array Name)) := do
  let kernel := env.toKernelEnv
  let mut users : Std.HashMap Name (List Name) := {}
  let mut seen : NameHashSet := {}
  let mut origins := #[]
  let mut pending := roots.toList
  while !pending.isEmpty do
    let n :: rest := pending | break
    pending := rest
    if seen.contains n then continue
    seen := seen.insert n
    let some ci := kernel.find? n | throw (IO.userError s!"missing axiom dependency: {n}")
    if ci matches .axiomInfo _ then origins := origins.push n
    for dep in dependencies ci do
      users := users.insert dep (n :: users.getD dep [])
      pending := dep :: pending
  let mut result : NameMap (Array Name) := {}
  for n in roots do result := result.insert n #[]
  for ax in origins.qsort Name.lt do
    seen := {}
    pending := [ax]
    while !pending.isEmpty do
      let n :: rest := pending | break
      pending := rest
      if seen.contains n then continue
      seen := seen.insert n
      if let some axs := result.find? n then result := result.insert n (axs.push ax)
      for user in users.getD n [] do pending := user :: pending
  return result

end LeanElab.Proof
