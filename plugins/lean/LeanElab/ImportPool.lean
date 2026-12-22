module
public import Lean.Environment
import all Lean.Environment
import Lean.Replay
import Lean.Util.FoldConsts

/-! Read each compiled artifact once during the catalog worker's lifetime.
Only the immutable module data are shared. Each kernel replay receives
exactly the transitive closure of the imports named in that module.
No environment extensions or project initializers are executed. -/
namespace LeanElab.ImportPool
open Lean

/-- Direct syntax edges used by Lean.Util.CollectAxioms.collect. In particular
an inductive depends on every constructor, and opaque bodies count. Neither
the selected proof of a reference nor its assumptions are computed here. -/
private def directEdges : ConstantInfo → Array Name
  | .quotInfo _ => #[]
  | .inductInfo v => v.type.getUsedConstants ++ v.ctors.toArray
  | .defnInfo v => v.type.getUsedConstants ++ v.value.getUsedConstants
  | .thmInfo v => v.type.getUsedConstants ++ v.value.getUsedConstants
  | .opaqueInfo v => v.type.getUsedConstants ++ v.value.getUsedConstants
  | ci => ci.type.getUsedConstants

-- Match every input read by directEdges. The selected kernel body can
-- differ from the declaration at its first recorded module index.
private def sameEdgeInputs (a b : ConstantInfo) : Bool :=
  a.name == b.name && a.type.equal b.type && match a, b with
    | .defnInfo x, .defnInfo y => x.value.equal y.value
    | .thmInfo x, .thmInfo y => x.value.equal y.value
    | .opaqueInfo x, .opaqueInfo y => x.value.equal y.value
    | .inductInfo x, .inductInfo y => x.ctors == y.ctors
    | .quotInfo _, .quotInfo _ | .axiomInfo _, .axiomInfo _
    | .ctorInfo _, .ctorInfo _ | .recInfo _, .recInfo _ => true
    | _, _ => false

-- Each slot owns its immutable syntax and a lazy projection of that syntax.
-- Include every kind so an earlier axiom cannot disappear behind a theorem.
private abbrev Owners := Std.HashMap Name (List (Name × Nat × ConstantInfo × Thunk (Array Name)))

private def indexOwners (modules : Array (Name × ModuleData)) : Except String Owners := do
  let mut seen : NameHashSet := {}
  let mut owners : Owners := {}
  for (mn,md) in modules do
    unless !seen.contains mn && md.constNames.size == md.constants.size do
      throw s!"invalid pooled module: {mn}"
    seen := seen.insert mn
    for n in md.constNames, ci in md.constants, j in [:md.constants.size] do
      unless ci.name == n do throw s!"mislabeled pooled constant: {mn}.{n}"
      let edges := Thunk.mk fun _ => directEdges ci
      owners := owners.insert n ((mn,j,ci,edges) :: owners.getD n [])
  return owners

/-- Only the pool can pair an owner index with its private environment.
Replay adds local declarations without changing the imported tables.
The unindexed constructor always uses the reference audit. -/
public structure Scope where
  private mk ::
  private state : Environment × Option (Std.HashMap Name (List (Name × Nat × ConstantInfo × Thunk (Array Name))))

public def Scope.env (s : Scope) : Environment := s.state.1

public def Scope.unindexed (env : Environment) : Scope := ⟨env,none⟩

public def Scope.replay (s : Scope) (decls : Std.HashMap Name ConstantInfo) : IO Scope := do
  let checked ← s.env.toKernelEnv.replay decls
  return ⟨Environment.ofKernelEnv checked,s.state.2⟩

/-- The caller has already resolved this declaration in its kernel. Use
the pool's projection only for an unambiguous, matching import. Replay
locals, absent owners and altered selections always take the raw fold. -/
public def Scope.directDependencies (s : Scope) (ci : ConstantInfo) : Array Name := Id.run do
  let some owners := s.state.2 | return directEdges ci
  let [(mn,j,original,edges)] := owners.getD ci.name [] | return directEdges ci
  let some idx := s.env.getModuleIdxFor? ci.name | return directEdges ci
  let some md := s.env.header.moduleData[idx.toNat]? | return directEdges ci
  unless s.env.header.moduleNames[idx.toNat]? == some mn &&
      md.constNames[j]? == some ci.name && sameEdgeInputs original ci do
    return directEdges ci
  return edges.get

/-- Read the actual records from the current private tables in reverse
import order. The pool's order and module indices need not match this scope. -/
public def Scope.records? (s : Scope) (wanted : NameHashSet) :
    Option (Except String (Std.HashMap Name (List (Nat × ConstantInfo)))) :=
  s.state.2.map fun owners => do
    let env := s.env
    let mut records := {}
    for n in wanted.toList do
      let mut copies := []
      for (mn,j,_,_) in owners.getD n [] do
        let some idx := env.getModuleIdx? mn | continue
        let i := idx.toNat
        let some md := env.header.moduleData[i]? | throw s!"missing owner module {mn}"
        let some ci := md.constants[j]? | throw s!"missing owner record {mn}.{n}"
        unless env.header.moduleNames[i]? == some mn && md.constNames[j]? == some n && ci.name == n do
          throw s!"stale owner record {mn}.{n}"
        copies := (i,ci) :: copies
      unless copies.isEmpty do
        records := Std.HashMap.insert records n (copies.mergeSort fun a b => a.1 >= b.1)
    return records

public structure Pool where
  modules : Array (Name × ModuleData)
  environment : Array Import → IO Environment
  scopedEnvironment : Array Import → IO Scope
  privateOrder : Array Import → IO (Array Name)

/-- Allocate once per catalog module. Share only successful loads of its
exact ordered header, including importAll, isExported and isMeta. -/
public def Pool.moduleLoader (pool : Pool) (imports : Array Import) :
    IO (Array Import → IO Scope) := do
  let cached ← IO.mkRef (none : Option Scope)
  return fun requested => do
    unless requested == imports do throw (IO.userError "unexpected module imports")
    if let some scope ← cached.get then return scope
    let scope ← pool.scopedEnvironment requested
    unless scope.env.header.imports == requested && !scope.env.header.isModule do
      throw (IO.userError "wrong private module scope")
    cached.set (some scope)
    return scope

/-- At the private import level Lean follows every edge and loads all
data and IR, even for non-exported imports. Revisit the edges in header
order to preserve the native importer's postorder and module indices.
Never finalize the union, as independent executables can each define main. -/
public def load (roots : Array Import) : IO Pool := withImporting do
  let (_, pool) ← (importModulesCore roots (globalLevel := .private)).run
  let modules ← pool.moduleNames.mapM fun name => do
    let some md := pool.moduleNameMap[name]?.bind (·.mainModule?)
      | throw (IO.userError s!"missing compiled data for {name}")
    return (name,md)
  let imported : Array Import → IO ImportState := fun imports => do
    let mut localState : ImportState := default
    let mut pending := imports.toList.map fun i => (i.module,false)
    while !pending.isEmpty do
      let (name,visited) :: rest := pending | break
      pending := rest
      if localState.moduleNameMap.contains name then continue
      let some m := pool.moduleNameMap[name]? | throw (IO.userError s!"missing import {name}")
      if visited then
        localState := {localState with
          moduleNameMap := localState.moduleNameMap.insert name m
          moduleNames := localState.moduleNames.push name}
      else
        let some md := m.mainModule? | throw (IO.userError s!"missing data for {name}")
        pending := md.imports.toList.map (fun i => (i.module,false)) ++ (name,true) :: pending
    return localState
  let environment := fun (imports : Array Import) => withImporting do
    finalizeImport (← imported imports) imports {} (leakEnv := false) (loadExts := false)
  -- Observe the exact pre-finalization order without rebuilding an environment
  -- for each consumer. In particular this includes non-project intermediates.
  let privateOrder := fun (imports : Array Import) => do
    return (← imported imports).moduleNames
  -- Keep the index lazy for callers that only need ordinary environments.
  -- Both closures capture the very same immutable imported module tables.
  let owners := Thunk.mk fun _ => indexOwners modules
  let scopedEnvironment := fun (imports : Array Import) => do
    let index ← IO.ofExcept owners.get
    let env ← environment imports
    return Scope.mk (env,some index)
  -- The worker is a single-use process. Individual environments must never
  -- free the compacted regions owned by the common pool.
  return ⟨modules,environment,scopedEnvironment,privateOrder⟩

end LeanElab.ImportPool
