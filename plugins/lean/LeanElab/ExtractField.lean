import NoemaShell.Ingest

/-!
# Quoting record projections from the Lean frontend

`extract_field% R.y` quotes the full ingestion of an ordinary monomorphic
structure projection. `record_fields% R.mk` gives the qualified projection
names in constructor order, so a certificate can check a separately supplied
layout even when several fields have the same type. The entire record graph
must be acyclic, with Nat, Int, UInt8, String or Bool leaves. Both are metaprograms.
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

private structure Layout where
  name : Name
  ctor : Name
  /-- Projection and source carrier, in constructor order. -/
  fields : Array (Name × Name)

/-- Verify the raw constructor telescope and every projection, including
its body, before comparing the source dependencies to IR names. -/
private def checkRecord (ctor : Name) : MetaM Layout := do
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
  unless !iv.isUnsafe && !cv.isUnsafe && !iv.type.isProp && !NoemaShell.Ingest.builtinRepr r &&
      iv.levelParams.isEmpty && cv.levelParams.isEmpty &&
      iv.numParams == 0 && iv.numIndices == 0 && cv.numParams == 0 &&
      iv.ctors == [ctor] && ctor.getPrefix == r && cv.numFields == info.fieldNames.size do
    throwError "extract_field%: expected a safe monomorphic record at {r}"
  let mut fields := #[]
  let mut ty := cv.type
  for i in [:cv.numFields] do
    let .forallE x (.const t []) rest .default := ty
      | throwError "extract_field%: expected an explicit closed field at {ctor} index {i}"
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
  return ⟨r, ctor, fields⟩

private def isScalar (t : Name) : Bool :=
  [``Nat, ``Int, ``UInt8, ``String, ``Bool].contains t

private def quoteCarrier (expected : Name) (ty : IngestTy) : MetaM Expr := do
  match ty with
  | .nat => if expected == ``Nat then return mkConst ``IngestTy.nat
  | .int => if expected == ``Int then return mkConst ``IngestTy.int
  | .u8 => if expected == ``UInt8 then return mkConst ``IngestTy.u8
  | .str => if expected == ``String then return mkConst ``IngestTy.str
  | .bool => if expected == ``Bool then return mkConst ``IngestTy.bool
  | .adt n [] =>
    if !isScalar expected && n == irName expected then
      return mkApp2 (mkConst ``IngestTy.adt) (mkStrLit n) (← mkListLit (mkConst ``IngestTy) [])
  | _ => pure ()
  throwError "extract_field%: expected {expected} in frontend IR, got {ty.fmt}"

/-- Follow raw constructor field constants, never the frontend's unfolded
abbreviations. Each active record needs a distinct declaration in the IR,
so its length bounds the traversal depth even with shared children. -/
private def checkLayouts (path : NameSet) (done : NameMap Layout) (layout : Layout) :
    Nat → MetaM (NameMap Layout)
  | 0 => throwError "extract_field%: incomplete frontend closure at {layout.name}"
  | fuel + 1 => do
    let path := path.insert layout.name
    let mut layouts := done
    for (p, t) in layout.fields do
      if isScalar t || layouts.contains t then continue
      if path.contains t then throwError "extract_field%: cyclic record field {p} of type {t}"
      let some (.inductInfo iv) := (← getEnv).find? t
        | throwError "extract_field%: unsupported field carrier {t} at {p}"
      let [child] := iv.ctors
        | throwError "extract_field%: expected a record at {p}, got {t}"
      let dep ← checkRecord child
      unless dep.name == t do throwError "extract_field%: inconsistent constructor {child} for {t}"
      layouts ← checkLayouts path layouts dep fuel
    return layouts.insert layout.name layout

private def frontend (root : Name) : MetaM (List IngestDecl) := do
  let ir ← ingest [root]
  if let u :: _ := ir.unsupported then
    throwError "extract_field%: {u.name} ({u.head}): {u.reason}"
  return ir.decls

elab "record_fields% " ident:ident : term => do
  let ctor ← realizeGlobalConstNoOverloadWithInfo ident
  let layout ← checkRecord ctor
  let _ ← checkLayouts {} {} layout (← frontend layout.name).length
  return toExpr (layout.fields.toList.map fun (p, _) => irName p)

/-- Consume each checked source layout exactly once, retaining the frontend's
order. A record-valued projection can put the child before its parent. -/
private def quoteRecords (layouts : NameMap Layout) (ds : List IngestDecl) : MetaM (List Expr) := do
  let mut remaining := layouts
  let mut records := #[]
  for d in ds do
    let .type rn [] [⟨ctor, tys⟩] := d
      | throwError "extract_field%: unexpected frontend declaration {d.name}"
    let some ⟨name, c, fields⟩ := remaining.find? rn.toName
      | throwError "extract_field%: unexpected or duplicate record {rn}"
    unless rn == irName name && ctor == c.toString && tys.length == fields.size do
      throwError "extract_field%: inconsistent frontend constructor for {rn}"
    remaining := remaining.erase name
    let ts ← (fields.toList.zip tys).mapM fun ((_, expected), ty) => quoteCarrier expected ty
    let ctorExpr := mkApp2 (mkConst ``IngestCtor.mk) (mkStrLit ctor)
      (← mkListLit (mkConst ``IngestTy) ts)
    records := records.push (mkApp3 (mkConst ``IngestDecl.type) (mkStrLit rn) (toExpr ([] : List String))
      (← mkListLit (mkConst ``IngestCtor) [ctorExpr]))
  unless remaining.isEmpty do throwError "extract_field%: missing frontend record declaration"
  return records.toList

private def quoteProjection (root : Name) : MetaM Expr := do
  let some pi := (← getEnv).getProjectionFnInfo? root
    | throwError "extract_field%: expected a structure projection at {root}"
  let layout ← checkRecord pi.ctorName
  let some (p, t) := layout.fields[pi.i]?
    | throwError "extract_field%: invalid field index for {root}"
  unless p == root do throwError "extract_field%: unexpected projection {root}"
  for ax in ← collectAxioms root do
    unless [``propext, ``Classical.choice, ``Quot.sound].contains ax do
      throwError "extract_field%: {root} depends on disallowed axiom {ax}"

  let .func n [] [(x, .adt dom [])] res (.matchE scrut (.var y) [.mk c xs (.var z)]) :: ds
      ← frontend root
    | throwError "extract_field%: unexpected frontend projection closure for {root}"
  unless n == irName root && dom == irName layout.name && scrut == dom && c == pi.ctorName.toString &&
      !x.isEmpty && !x.contains '$' && x == y &&
      xs == (List.range layout.fields.size).map (fun i => s!"$f{i}") && xs[pi.i]? == some z do
    throwError "extract_field%: inconsistent frontend projection for {root}"

  let layouts ← checkLayouts {} {} layout ds.length
  let records ← quoteRecords layouts ds
  let empty := toExpr ([] : List String)
  let domain := mkApp2 (mkConst ``IngestTy.adt) (mkStrLit dom) (← mkListLit (mkConst ``IngestTy) [])
  let param ← mkAppM ``Prod.mk #[mkStrLit x, domain]
  let varExpr := fun v => mkApp (mkConst ``IngestTerm.var) (mkStrLit v)
  let alt := mkApp3 (mkConst ``IngestAlt.mk) (mkStrLit c) (toExpr xs) (varExpr z)
  let body := mkApp3 (mkConst ``IngestTerm.matchE) (mkStrLit scrut) (varExpr y)
    (← mkListLit (mkConst ``IngestAlt) [alt])
  let fn := mkApp5 (mkConst ``IngestDecl.func) (mkStrLit n) empty
    (← mkListLit (← inferType param) [param]) (← quoteCarrier t res) body
  mkListLit (mkConst ``IngestDecl) (fn :: records)

elab "extract_field% " ident:ident : term => do
  quoteProjection (← realizeGlobalConstNoOverloadWithInfo ident)

end LeanElab.ExtractField
