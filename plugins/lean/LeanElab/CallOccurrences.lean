import NoemaShell.Ingest

/-! Observe constants in the original compiler bodies, revisiting shared
expressions, type annotations, implicit arguments and let values. The frontend
supplies the translated domain. Check missing names against Lean's module
ownership independently of that domain. -/
namespace LeanElab.CallOccurrences
open Lean Meta Elab
open NoemaShell.Ingest (ingest irName)

private def fromInit (env : Environment) (n : Name) : Bool :=
  ((env.getModuleIdxFor? n).bind fun i => env.header.moduleNames[i.toNat]?).any
    (fun m => m.getRoot == `Init)

private def walk (env : Environment) (names : List Name) (leading : Bool) (rev : List Nat) :
    Expr → Except String (List (List Nat × String))
  | .const n _ => do
    if names.contains n then return [(rev.reverse, irName n)]
    if fromInit env n then return []
    throw s!"constant outside translated domain at {rev.reverse}: {n}"
  | .app f a => do
    return (← walk env names false (0 :: rev) f) ++ (← walk env names false (1 :: rev) a)
  | .lam _ t b _ => do
    unless leading do throw s!"nested lambda at {rev.reverse}"
    return (← walk env names false (2 :: rev) t) ++ (← walk env names true (3 :: rev) b)
  | .forallE _ t b _ => do
    return (← walk env names false (4 :: rev) t) ++ (← walk env names false (5 :: rev) b)
  | .letE _ t v b _ => do
    return (← walk env names false (6 :: rev) t) ++ (← walk env names false (7 :: rev) v) ++
      (← walk env names false (8 :: rev) b)
  | .mdata _ b => walk env names leading (9 :: rev) b
  | .proj _ _ b => walk env names false (10 :: rev) b
  | .bvar _ | .sort _ | .lit _ => pure []
  | .fvar _ | .mvar _ => throw "open compiler body"

/-- Retain only the leading parameter lambdas. Beta reduction of any
inner lambda can duplicate, drop or reorder equal-target occurrences. -/
def observeBody (env : Environment) (names : List Name) (body : Expr) :=
  walk env names true [] body

elab "compiler_uses% " ident:ident : term => do
  let root ← realizeGlobalConstNoOverloadWithInfo ident
  let ir ← ingest [root]
  let names := ir.decls.map (fun d => d.name.toName)
  unless ir.unsupported.isEmpty && names.contains root && decide names.Nodup do
    throwError "compiler_uses%: unsupported or incomplete closure for {root}"
  let env ← getEnv
  let rows ← names.mapM fun n => do
    let some (.defnInfo d) := env.find? n
      | throwError "compiler_uses%: not a definition at {n}"
    unless irName n == n.toString && d.levelParams.isEmpty && d.safety == .safe &&
        !env.contains (n ++ `_unsafe_rec) do
      throwError "compiler_uses%: expected a monomorphic, nonrecursive definition at {n}"
    match observeBody env names d.value with
    | .ok sites => return (irName n, sites)
    | .error why => throwError "compiler_uses%: {n}: {why}"
  return toExpr rows

end LeanElab.CallOccurrences
