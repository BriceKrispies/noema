import NoemaShell.Ingest

/-!
# Quoting record projections from the Lean frontend

`extract_field% R.y` quotes the full ingestion of an ordinary monomorphic
structure projection. `record_fields% R.mk` gives the qualified projection
names in constructor order, so a certificate can check a separately supplied
layout even when several fields have the same type. Both are metaprograms.
The source equation and the translation of the quoted data need separate proofs.
-/
namespace LeanElab.ExtractField
open Lean Meta Elab Noema.Ingest
open NoemaShell.Ingest (ingest irName baseName isMachinery)

private def checkName (n : Name) : MetaM Unit := do
  unless (irName n).toName == n && irName n == n.toString && baseName n == n &&
      !n.isInternal && !n.hasMacroScopes && !isPrivateName n && !isMachinery n do
    throwError "extract_field%: noncanonical dependency name {n}"
  if (← getEnv).contains (n ++ `_unsafe_rec) then
    throwError "extract_field%: recursive companion for {n}"

/-- Verify the raw constructor telescope and every projection, including
its body. This fixes the entire set of dependencies before using IR names. -/
private def checkRecord (ctor : Name) : MetaM (Name × Array (Name × Name)) := do
  let env ← getEnv
  checkName ctor
  let some (.ctorInfo cv) := env.find? ctor
    | throwError "extract_field%: expected a structure constructor at {ctor}"
  let r := cv.induct
  checkName r
  let some (.inductInfo iv) := env.find? r
    | throwError "extract_field%: expected an inductive type at {r}"
  let some info := getStructureInfo? env r
    | throwError "extract_field%: expected a structure at {r}"
  unless !iv.isUnsafe && !cv.isUnsafe && iv.levelParams.isEmpty && cv.levelParams.isEmpty &&
      iv.numParams == 0 && iv.numIndices == 0 && cv.numParams == 0 &&
      iv.ctors == [ctor] && ctor.getPrefix == r && cv.numFields == info.fieldNames.size do
    throwError "extract_field%: expected a safe monomorphic record at {r}"
  let mut fields := #[]
  let mut ty := cv.type
  for i in [:cv.numFields] do
    let .forallE x (.const t []) rest .default := ty
      | throwError "extract_field%: expected an explicit scalar field at {ctor} index {i}"
    unless t == ``Nat || t == ``UInt8 do
      throwError "extract_field%: expected Nat or UInt8 at {ctor} index {i}"
    let some p := info.getProjFn? i
      | throwError "extract_field%: missing projection at {ctor} index {i}"
    checkName p
    let some pi := env.getProjectionFnInfo? p
      | throwError "extract_field%: missing projection metadata for {p}"
    let some (.defnInfo d) := env.find? p
      | throwError "extract_field%: expected a definition at {p}"
    unless pi.ctorName == ctor && pi.i == i && pi.numParams == 0 && !pi.fromClass &&
        info.fieldNames[i]? == some x && p == r ++ x &&
        d.safety == .safe && d.levelParams.isEmpty &&
        d.type == mkForall `self .default (mkConst r) (mkConst t) &&
        d.value == mkLambda `self .default (mkConst r) (.proj r i (.bvar 0)) do
      throwError "extract_field%: inconsistent or unsafe projection {p} at {ctor} index {i}"
    fields := fields.push (p, t)
    ty := rest
  unless ty == mkConst r do throwError "extract_field%: unexpected constructor result for {ctor}"
  return (r, fields)

elab "record_fields% " ident:ident : term => do
  let ctor ← realizeGlobalConstNoOverloadWithInfo ident
  let (_, fields) ← checkRecord ctor
  return toExpr (fields.toList.map fun (p, _) => irName p)

private def quoteScalar (expected : Name) (ty : IngestTy) : MetaM Expr := do
  match ty with
  | .nat => if expected == ``Nat then return mkConst ``IngestTy.nat
  | .u8 => if expected == ``UInt8 then return mkConst ``IngestTy.u8
  | _ => pure ()
  throwError "extract_field%: expected {expected} in frontend IR, got {ty.fmt}"

private def quoteProjection (root : Name) : MetaM Expr := do
  let some pi := (← getEnv).getProjectionFnInfo? root
    | throwError "extract_field%: expected a structure projection at {root}"
  let (r, fields) ← checkRecord pi.ctorName
  let some (p, t) := fields[pi.i]?
    | throwError "extract_field%: invalid field index for {root}"
  unless p == root do throwError "extract_field%: unexpected projection {root}"
  for ax in ← collectAxioms root do
    unless [``propext, ``Classical.choice, ``Quot.sound].contains ax do
      throwError "extract_field%: {root} depends on disallowed axiom {ax}"

  let ir ← ingest [root]
  if let u :: _ := ir.unsupported then
    throwError "extract_field%: {u.name} ({u.head}): {u.reason}"
  let [.func n [] [(x, .adt dom [])] res (.matchE scrut (.var y) [.mk c xs (.var z)]),
       .type rn [] [⟨ctor, tys⟩]] := ir.decls
    | throwError "extract_field%: unexpected frontend projection closure for {root}"
  unless n == irName root && rn == irName r && dom == rn && scrut == rn &&
      ctor == pi.ctorName.toString && c == ctor && tys.length == fields.size &&
      !x.isEmpty && !x.contains '$' && x == y && xs.length == fields.size &&
      xs.Nodup && xs[pi.i]? == some z do
    throwError "extract_field%: inconsistent frontend projection for {root}"

  let scalarTys ← (fields.toList.zip tys).mapM fun ((_, expected), ty) => quoteScalar expected ty
  let ctorExpr := mkApp2 (mkConst ``IngestCtor.mk) (mkStrLit ctor)
    (← mkListLit (mkConst ``IngestTy) scalarTys)
  let empty := toExpr ([] : List String)
  let record := mkApp3 (mkConst ``IngestDecl.type) (mkStrLit rn) empty
    (← mkListLit (mkConst ``IngestCtor) [ctorExpr])
  let domain := mkApp2 (mkConst ``IngestTy.adt) (mkStrLit dom) (← mkListLit (mkConst ``IngestTy) [])
  let param ← mkAppM ``Prod.mk #[mkStrLit x, domain]
  let varExpr := fun v => mkApp (mkConst ``IngestTerm.var) (mkStrLit v)
  let alt := mkApp3 (mkConst ``IngestAlt.mk) (mkStrLit c) (toExpr xs) (varExpr z)
  let body := mkApp3 (mkConst ``IngestTerm.matchE) (mkStrLit scrut) (varExpr y)
    (← mkListLit (mkConst ``IngestAlt) [alt])
  let fn := mkApp5 (mkConst ``IngestDecl.func) (mkStrLit n) empty
    (← mkListLit (← inferType param) [param]) (← quoteScalar t res) body
  mkListLit (mkConst ``IngestDecl) [fn, record]

elab "extract_field% " ident:ident : term => do
  quoteProjection (← realizeGlobalConstNoOverloadWithInfo ident)

end LeanElab.ExtractField
