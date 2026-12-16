module
public import Lean.Environment
import all Lean.Environment

/-! Read each compiled artifact once during the catalog worker's lifetime.
Only the immutable module data are shared. Each kernel replay receives
exactly the transitive closure of the imports named in that module.
No environment extensions or project initializers are executed. -/
namespace LeanElab.ImportPool
open Lean

public structure Pool where
  modules : Array (Name × ModuleData)
  environment : Array Import → IO Environment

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
  let environment := fun (imports : Array Import) => withImporting do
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
    finalizeImport localState imports {} (leakEnv := false) (loadExts := false)
  -- The worker is a single-use process. Individual environments must never
  -- free the compacted regions owned by the common pool.
  return ⟨modules,environment⟩

end LeanElab.ImportPool
