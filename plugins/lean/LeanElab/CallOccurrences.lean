import NoemaShell.Ingest

/-! Observe occurrences directly in the original compiler bodies. The
frontend supplies the domain of translated names only. The walk deliberately
revisits shared expressions, including two references to the same constant.
Type annotations, implicit arguments and let values are visited too. -/
namespace LeanElab.CallOccurrences
open Lean Meta Elab
open NoemaShell.Ingest (ingest irName)

private def walk (names : List Name) (rev : List Nat) : Expr → List (List Nat × String)
  | .const n _ => if names.contains n then [(rev.reverse, irName n)] else []
  | .app f a => walk names (0 :: rev) f ++ walk names (1 :: rev) a
  | .lam _ t b _ => walk names (2 :: rev) t ++ walk names (3 :: rev) b
  | .forallE _ t b _ => walk names (4 :: rev) t ++ walk names (5 :: rev) b
  | .letE _ t v b _ => walk names (6 :: rev) t ++ walk names (7 :: rev) v ++ walk names (8 :: rev) b
  | .mdata _ b => walk names (9 :: rev) b
  | .proj _ _ b => walk names (10 :: rev) b
  | .bvar _ | .fvar _ | .mvar _ | .sort _ | .lit _ => []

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
    return (irName n, walk names [] d.value)
  return toExpr rows

end LeanElab.CallOccurrences
