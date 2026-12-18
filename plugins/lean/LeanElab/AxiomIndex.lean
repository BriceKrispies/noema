module

public import Lean.Environment
public import LeanElab.ImportPool
import Lean.Util.FoldConsts
import Lean.Util.SCC

/-! Lean 4.36 can keep the first module index while replacing a compatible
theorem with a later proof. The exported axiom index follows the first
index. Even a unique declaration's entry can describe a different choice
of a transitive proof. Read the actual private kernel bodies throughout. -/
namespace LeanElab.Proof
open Lean

/-- The same edges as Lean.Util.CollectAxioms.collect. In particular an
inductive depends on every constructor, and opaque bodies count. -/
private def dependencies : ConstantInfo → Array Name
  | .quotInfo _ => #[]
  | .inductInfo v => v.type.getUsedConstants ++ v.ctors.toArray
  | .defnInfo v => v.type.getUsedConstants ++ v.value.getUsedConstants
  | .thmInfo v => v.type.getUsedConstants ++ v.value.getUsedConstants
  | .opaqueInfo v => v.type.getUsedConstants ++ v.value.getUsedConstants
  | ci => ci.type.getUsedConstants

/-- Reconstruct the owner's private import order, including the owner.
The enclosing consumer can have visited those imports in a different order. -/
private def ownerOrder (env : Environment) (owner : Nat) : Except String (Std.HashMap Nat Nat) := do
  let mut order : Std.HashMap Nat Nat := {}
  let mut work := [(owner,false)]
  while !work.isEmpty do
    let (i,visited) :: rest := work | break
    work := rest
    if order.contains i then continue
    if visited then
      order := order.insert i order.size
    else
      let some md := env.header.moduleData[i]? | throw "missing owner module"
      work := (i,true) :: work
      for imp in md.imports.reverse do
        let some idx := env.getModuleIdx? imp.module | throw s!"missing import: {imp.module}"
        unless idx.toNat < i do throw s!"invalid import order: {imp.module}"
        work := (idx.toNat,false) :: work
  return order

private def sameProof (a b : ConstantInfo) : Bool :=
  match a,b with
  | .thmInfo x,.thmInfo y =>
    x.name == y.name && x.levelParams == y.levelParams && x.all == y.all &&
      x.type.equal y.type && x.value.equal y.value
  | _,_ => false

/-- Environments supplied outside ImportPool still use the full table
scan. An indexed lookup error is never interpreted as a local proof. -/
private def theoremRecords (scope : ImportPool.Scope) (theorems : NameHashSet) :
    Except String (Std.HashMap Name (List (Nat × ConstantInfo))) := do
  if let some result := scope.records? theorems then return ← result
  let env := scope.env
  let mut records : Std.HashMap Name (List (Nat × ConstantInfo)) := {}
  for md in env.header.moduleData, i in [:env.header.moduleData.size] do
    unless md.constNames.size == md.constants.size do throw "incomplete module constants"
    for n in md.constNames, ci in md.constants do
      unless theorems.contains n do continue
      unless ci.name == n do throw s!"mismatched theorem name: {n}"
      records := records.insert n ((i,ci) :: records.getD n [])
  return records

/-- Both record readers return reverse import order. Require a strict
decrease throughout, including owners that did not supply the final proof.
Two slots in one module have no unambiguous owner-local selection. -/
public def validTheoremOwners (copies : List (Nat × ConstantInfo)) : Bool := Id.run do
  let (first,ci) :: rest := copies | return false
  unless ci.isTheorem do return false
  let mut previous := first
  for (i,c) in rest do
    unless i < previous && c.isTheorem do return false
    previous := i
  return true

/-- A unique imported declaration can refer to a shared theorem whose
selected body has changed since that declaration was checked. Verify each
such edge in its original owner's scope. If identical bodies come from
different owners, also verify their respective edges recursively. -/
private def changedProofs (scope : ImportPool.Scope) (theorems : NameHashSet)
    (users : Std.HashMap Name (List Name)) : Except String NameHashSet := do
  let mut bad : NameHashSet := {}
  if theorems.isEmpty then return bad
  let env := scope.env
  let records ← theoremRecords scope theorems
  let mut targets : Std.HashMap Name (List Name) := {}
  for n in theorems.toList do
    let copies := records.getD n []
    let (_,t) :: rest := copies | do
      if (env.getModuleIdxFor? n).isSome then bad := bad.insert n
      continue
    let some actual := env.toKernelEnv.find? n | throw s!"missing theorem: {n}"
    unless sameProof t actual do bad := bad.insert n
    if rest.isEmpty then continue
    unless validTheoremOwners copies do bad := bad.insert n
    for user in users.getD n [] do
      targets := targets.insert user (n :: targets.getD user [])
  let mut work : List (Name × Nat) := []
  for (user,_) in targets do
    if let (owner,_) :: _ := records.getD user [] then
      work := (user,owner) :: work
    else if let some idx := env.getModuleIdxFor? user then
      -- An IR-only module index cannot establish ownership.
      let some md := env.header.moduleData[idx.toNat]? | throw "missing user module"
      if md.constNames.contains user then work := (user,idx.toNat) :: work
      else bad := bad.insert user
    -- Local replay declarations already use exactly this import scope.
  -- Identical theorem records can have different owner histories.
  -- Only callers that depended on a failed history inherit its refusal.
  let selected := work
  let mut callers : Std.HashMap (Name × Nat) (List (Name × Nat)) := {}
  let mut refused : Std.HashSet (Name × Nat) := {}
  let mut visited : Std.HashSet (Name × Nat) := {}
  let mut orders : Std.HashMap Nat (Std.HashMap Nat Nat) := {}
  while !work.isEmpty do
    let (user,owner) :: rest := work | break
    work := rest
    if visited.contains (user,owner) then continue
    visited := visited.insert (user,owner)
    let order ← match orders[owner]? with
      | some order => pure order
      | none => ownerOrder env owner
    orders := orders.insert owner order
    for n in targets.getD user [] do
      let copies := records.getD n []
      let (last,t) :: _ := copies | throw s!"missing proof owners: {n}"
      let mut chosen : Option (Nat × Nat × ConstantInfo) := none
      for (i,ci) in copies do
        let some pos := order[i]? | continue
        if chosen.all (fun (p,_,_) => p < pos) then chosen := some (pos,i,ci)
      let some (_,i,ci) := chosen | do
        refused := refused.insert (user,owner)
        continue
      if !sameProof ci t then refused := refused.insert (user,owner)
      else if i != last && targets.contains n then
        callers := callers.insert (n,i) ((user,owner) :: callers.getD (n,i) [])
        work := (n,i) :: work
  -- Propagate over alternate histories before returning to the kernel's
  -- selected name graph. Record all incoming edges even for visited nodes.
  work := refused.toList
  while !work.isEmpty do
    let node :: rest := work | break
    work := rest
    for parent in callers.getD node [] do
      unless refused.contains parent do
        refused := refused.insert parent
        work := parent :: work
  for node in selected do
    if refused.contains node then bad := bad.insert node.1
  return bad

/-- Index a batch of roots in one replay. Walk the reachable bodies once,
then propagate each axiom to its users. A cycle (e.g. a constructor and
its inductive) cannot leave an incomplete cached answer for a later root.
By default only roots get entries. Callers checking their helpers can opt
into all reachable declarations within this environment. An empty array
denotes a successful audit with no assumptions.
An absent requested root means a refused proof. Missing input records
and malformed module metadata invalidate the entire audit. -/
public def auditScope (scope : ImportPool.Scope) (roots : Array Name) (includeDependencies : Bool := false) :
    Except String (NameMap (Array Name)) := do
  let kernel := scope.env.toKernelEnv
  let mut users : Std.HashMap Name (List Name) := {}
  let mut seen : NameHashSet := {}
  let mut origins := #[]
  let mut theorems : NameHashSet := {}
  let mut pending := roots.toList
  while !pending.isEmpty do
    let n :: rest := pending | break
    pending := rest
    if seen.contains n then continue
    seen := seen.insert n
    let some ci := kernel.find? n | throw s!"missing axiom dependency: {n}"
    if ci.isTheorem then theorems := theorems.insert n
    if ci matches .axiomInfo _ then origins := origins.push n
    for dep in dependencies ci do
      users := users.insert dep (n :: users.getD dep [])
      pending := dep :: pending
  -- Individually valid imports can replace proofs so that X now uses Y
  -- and Y uses X. Neither original assumption need remain reachable.
  -- Reversing the edges preserves strongly connected components. Start
  -- from every reachable theorem and allow ordinary inductive cycles.
  let mut bad ← changedProofs scope theorems users
  for component in SCC.scc theorems.toList (users.getD · []) do
    let some t := component.find? theorems.contains | continue
    if !component.tail.isEmpty || (users.getD t []).contains t then
      bad := bad.insert t
  -- Refuse only roots reaching an invalid proof. Unrelated roots remain
  -- eligible, including a direct use of an independently clean realization.
  pending := bad.toList
  while !pending.isEmpty do
    let n :: rest := pending | break
    pending := rest
    for user in users.getD n [] do
      unless bad.contains user do
        bad := bad.insert user
        pending := user :: pending
  let mut result : NameMap (Array Name) := {}
  for n in (if includeDependencies then seen.toList else roots.toList) do
    unless bad.contains n do result := result.insert n #[]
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

/-- Reference path for arbitrary environments and differential checks. -/
public def auditAxioms (env : Environment) (roots : Array Name) (includeDependencies : Bool := false) :
    Except String (NameMap (Array Name)) :=
  auditScope (.unindexed env) roots includeDependencies

/-- Omit a root if any proof it depends on is circular or has changed. -/
public def axiomIndex (env : Environment) (roots : Array Name) : IO (NameMap (Array Name)) :=
  IO.ofExcept (auditAxioms env roots)

/-- A standalone query follows the same checks as a proof receipt. An
unresolved declaration or a circular proof is never an empty axiom list. -/
public def axiomDependencies (env : Environment) (n : Name) : Except String (Array Name) := do
  let some axs := (← auditAxioms env #[n]).find? n | throw s!"cyclic or changed proof dependency: {n}"
  return axs

end LeanElab.Proof
