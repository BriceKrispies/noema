module

public import Lean.Environment
import all Lean.Util.CollectAxioms

/-! Lean records per-declaration axiom sets in each compiled module. A
data-only import loads those entries without running extension initializers
to assemble the lookup state. Reuse Lean's index and collector directly. -/
namespace LeanElab.Proof
open Lean

private def indexedAxioms (env : Environment) (n : Name) : Option (Array Name) := do
  let idx ← env.getModuleIdxFor? n
  let entries := exportedAxiomsExt.getModuleEntries env idx
  let (_,axs) ← entries.binSearch (n, #[]) (fun a b => Name.quickLt a.1 b.1)
  return axs

/-- An absent entry (e.g. for a private declaration) is a cache miss,
never evidence of an empty assumption list. Traverse the declaration with
the same dependency collector as Lean's `collectAxioms` in that case. -/
public def axiomDependencies (env : Environment) (n : Name) : Array Name :=
  CollectAxioms.runM (env.setExporting false) (CollectAxioms.collectAndGet indexedAxioms n)

end LeanElab.Proof
