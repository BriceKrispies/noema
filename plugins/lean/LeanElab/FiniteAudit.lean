module

public import LeanElab.AxiomIndex

/-! Keep each finite verifier's assumption table with the private environment
that supplied its proof bodies. A missing entry can indicate a refused proof
or a helper outside the audited closure. Neither is an axiom-free result. -/
namespace LeanElab.Finite
open Lean

public structure Audit where
  private mk ::
  env : Environment
  private result : Except String (NameMap (Array Name))

public def Audit.roots (defs : Array ConstantInfo) : Array Name :=
  defs.filterMap fun ci => match ci with
    | .defnInfo d => if d.safety == .safe then some d.name else none
    | _ => none

public def Audit.ofScope (scope : ImportPool.Scope) (roots : Array Name) : Audit :=
  ⟨scope.env, Proof.auditScope scope roots (includeDependencies := true)⟩

public def Audit.create (env : Environment) (roots : Array Name) : Audit :=
  ofScope (.unindexed env) roots

public def Audit.axioms (audit : Audit) (n : Name) : Except String (Array Name) := do
  let some axs := (← audit.result).find? n | throw s!"missing or refused axiom audit for {n}"
  return axs

end LeanElab.Finite
