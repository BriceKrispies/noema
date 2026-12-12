import Lean
import Noema.Core.Syntax
/-!
# Constructor tables read from the declarations themselves (WG-6771)

`noema-docs` lists the primitives, the types and the width and operator enumerations of the kernel.  These elaborators
read the constructors of an inductive type when this module is compiled, so a constructor added to `Prim`, `Ty` or one of
the enumerations appears in the generated documents with no edit here.
-/
open Lean Elab Term Meta

namespace NoemaShell.DocsMeta

/-- A value to put in a constructor field to build a sample: `Ty.int`, `[]`, `""`, `0`, else the first constructor with
sampled fields. -/
partial def sampleOf (ty : Expr) : MetaM Expr := do
  let ty ← whnf ty
  match ty.getAppFn.constName? with
  | some ``List => mkAppOptM ``List.nil #[ty.appArg!]
  | some ``String => pure (mkStrLit "")
  | some ``Nat => pure (toExpr (0 : Nat))
  | some ``Noema.Ty => pure (mkConst ``Noema.Ty.int)
  | some n =>
    let info ← getConstInfoInduct n
    let some c := info.ctors.head? | throwError "no constructor of {n}"
    let ci ← getConstInfoCtor c
    let args ← forallTelescope ci.type fun xs _ => xs.toList.drop info.numParams |>.mapM fun x => do
      sampleOf (← x.fvarId!.getDecl).type
    pure (mkAppN (mkConst c) args.toArray)
  | none => throwError "no sample value for {ty}"

/-- `ctorSamples% T`: `List (String × List String × T)`: each constructor's name, its parameters as `name: Type`, and a
sample value built from the first value of each parameter's type. -/
elab "ctorSamples% " n:ident : term => do
  let nm ← realizeGlobalConstNoOverloadWithInfo n
  let info ← getConstInfoInduct nm
  let mut items : Array Expr := #[]
  for c in info.ctors do
    let ci ← getConstInfoCtor c
    let (ps, args) ← forallTelescope ci.type fun xs _ => do
      let mut ps : Array String := #[]
      let mut args : Array Expr := #[]
      for x in xs.toList.drop info.numParams do
        let d ← x.fvarId!.getDecl
        ps := ps.push s!"{d.userName}: {← ppExpr d.type}"
        args := args.push (← sampleOf d.type)
      pure (ps, args)
    let sample := mkAppN (mkConst c) args
    let inner ← mkAppM ``Prod.mk #[toExpr ps.toList, sample]
    items := items.push (← mkAppM ``Prod.mk #[toExpr c.getString!, inner])
  let some first := items[0]? | throwError "{nm} has no constructors"
  mkListLit (← inferType first) items.toList

/-- `enumNames% T`: the constructor names of `T`, in order. -/
elab "enumNames% " n:ident : term => do
  let nm ← realizeGlobalConstNoOverloadWithInfo n
  let info ← getConstInfoInduct nm
  return toExpr (info.ctors.map fun c => c.getString!)

end NoemaShell.DocsMeta
