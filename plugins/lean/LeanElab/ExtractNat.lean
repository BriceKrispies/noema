import NoemaShell.Ingest

/-!
# Quoting the Lean frontend's natural arithmetic fragment

`extract_nat% Foo.bar` elaborates to a list of IR constructors in frontend
order. The result is data. A separate proof must relate it to the original
Lean definition and to the stored program.
-/
namespace LeanElab.ExtractNat
open Lean Meta Elab Noema.Ingest
open NoemaShell.Ingest (ingest irName baseName isMachinery primArity)

private def checkSource (n : Name) : MetaM Unit := do
  let env ← getEnv
  unless (irName n).toName == n && baseName n == n && !n.isInternal &&
      !n.hasMacroScopes && !isPrivateName n && !isMachinery n do
    throwError "extract_nat%: noncanonical dependency name {n}"
  let some (.defnInfo d) := env.find? n
    | throwError "extract_nat%: expected a definition at {n}"
  unless d.safety == .safe && d.levelParams.isEmpty do
    throwError "extract_nat%: expected a safe monomorphic definition at {n}"
  if env.contains (n ++ `_unsafe_rec) then
    throwError "extract_nat%: recursive companion for {n}"
  for ax in ← collectAxioms n do
    unless [``propext, ``Classical.choice, ``Quot.sound].contains ax do
      throwError "extract_nat%: {n} depends on disallowed axiom {ax}"

/-- The frontend's IR names omit escaping. Recover the actual worklist names
before accepting any string lookup, including for calls hidden by projection
reduction. Only the public frontend result supplies the quoted terms. -/
private def checkClosure (root : Name) (ds : List IngestDecl) : MetaM Unit := do
  let (result, st) ← NoemaShell.Ingest.drain.run.run {pending := [root], seen := {root}}
  unless result.isOk && st.unsupported.isEmpty && st.seen.size == ds.length do
    throwError "extract_nat%: incomplete dependency closure for {root}"
  let mut names : Std.HashSet String := {}
  for n in st.seen do
    checkSource n
    if names.contains (irName n) then throwError "extract_nat%: ambiguous dependency {n}"
    names := names.insert (irName n)
  for d in ds do
    unless names.contains d.name do throwError "extract_nat%: unexpected declaration {d.name}"
    names := names.erase d.name
  let mut done : Std.HashSet String := {}
  for _ in [:ds.length] do
    let before := done.size
    for d in ds do
      if d.refs.all done.contains then done := done.insert d.name
    if done.size == before then break
  unless done.size == ds.length do
    throwError "extract_nat%: missing or cyclic dependency in {root}"

private def checkBinder (ctx : List String) (x : String) : MetaM Unit := do
  if x.isEmpty || x.contains '$' || ctx.contains x then
    throwError "extract_nat%: reserved or ambiguous binder {x}"

mutual
private def quoteTerm (ds : List IngestDecl) (ctx : List String) : IngestTerm → MetaM Expr
  | .var x => do
    unless ctx.contains x do throwError "extract_nat%: unbound variable {x}"
    return mkApp (mkConst ``IngestTerm.var) (mkStrLit x)
  | .natLit n => pure (mkApp (mkConst ``IngestTerm.natLit) (mkRawNatLit n))
  | .prim op args => do
    unless ["Nat.add", "Nat.sub", "Nat.mul", "Nat.div", "Nat.mod", "Nat.succ", "Nat.pred"].contains op &&
        args.length == primArity op do
      throwError "extract_nat%: unsupported primitive or arity for {op}"
    return mkApp2 (mkConst ``IngestTerm.prim) (mkStrLit op) (← quoteArgs ds ctx args)
  | .letE x v body => do
    checkBinder ctx x
    return mkApp3 (mkConst ``IngestTerm.letE) (mkStrLit x)
      (← quoteTerm ds ctx v) (← quoteTerm ds (x :: ctx) body)
  | .call n [] args => do
    let some (.func _ [] ps .nat _) := ds.find? (·.name == n)
      | throwError "extract_nat%: missing natural function {n}"
    unless args.length == ps.length do throwError "extract_nat%: wrong arity for {n}"
    return mkApp3 (mkConst ``IngestTerm.call) (mkStrLit n)
      (← mkListLit (mkConst ``IngestTy) []) (← quoteArgs ds ctx args)
  | _ => throwError "extract_nat%: term outside the monomorphic natural arithmetic fragment"
private def quoteArgs (ds : List IngestDecl) (ctx : List String) : List IngestTerm → MetaM Expr
  | [] => mkListLit (mkConst ``IngestTerm) []
  | t :: ts => do
    return mkApp3 (mkConst ``List.cons [.zero]) (mkConst ``IngestTerm)
      (← quoteTerm ds ctx t) (← quoteArgs ds ctx ts)
end

private def quoteDecl (ds : List IngestDecl) (d : IngestDecl) : MetaM Expr := do
  let .func n [] params .nat body := d
    | throwError "extract_nat%: expected a monomorphic natural function at {d.name}"
  let mut ctx := []
  let mut ps := #[]
  for (x, ty) in params do
    unless ty matches .nat do throwError "extract_nat%: expected Nat parameter {x} at {n}"
    checkBinder ctx x
    ctx := x :: ctx
    ps := ps.push (← mkAppM ``Prod.mk #[mkStrLit x, mkConst ``IngestTy.nat])
  let pair := mkApp2 (mkConst ``Prod [.zero, .zero]) (mkConst ``String) (mkConst ``IngestTy)
  return mkApp5 (mkConst ``IngestDecl.func) (mkStrLit n) (toExpr ([] : List String))
    (← mkListLit pair ps.toList) (mkConst ``IngestTy.nat) (← quoteTerm ds ctx body)

elab "extract_nat% " ident:ident : term => do
  let root ← realizeGlobalConstNoOverloadWithInfo ident
  checkSource root
  let ir ← ingest [root]
  if let u :: _ := ir.unsupported then
    throwError "extract_nat%: {u.name} ({u.head}): {u.reason}"
  unless ir.decls.any (·.name == irName root) do
    throwError "extract_nat%: missing requested definition {root}"
  checkClosure root ir.decls
  let decls ← (ir.decls.mapM (quoteDecl ir.decls) : MetaM (List Expr))
  mkListLit (mkConst ``IngestDecl) decls

end LeanElab.ExtractNat
