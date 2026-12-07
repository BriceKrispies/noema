import RustTranslate.Fn
/-!
# Coverage census (WG-6441)

For every crate: how many bodies the rules translate, and for those they do not, which named refusals stop them, counted
per occurrence and per body.  The same pass declares the crate's algebraic types.
-/
namespace RustTranslate
open RustMir Noema

mutual
/-- The names of the definitions an expression refers to. -/
def refsOf : Expr → List String
  | .ref d _ => [d]
  | .fn _ _ _ b => refsOf b
  | .app f a => refsOf f ++ refsOf a
  | .letE v b => refsOf v ++ refsOf b
  | .con _ _ _ as => refsOfList as
  | .case s as => refsOf s ++ refsOfList as
  | .prim _ as => refsOfList as
  | .ite c t e => refsOf c ++ refsOf t ++ refsOf e
  | .perform _ a => refsOf a
  | _ => []
def refsOfList : List Expr → List String
  | [] => []
  | e :: es => refsOf e ++ refsOfList es
end

def adtDecl (t : TCtx) (a : AdtDef) : Tr TypeDecl := do
  if a.kind.val == 2 then refuse "type:union" else
  let ctors ← a.variants.mapM fun v => do
    let fs ← v.fields.mapM fun f => valTyIx t 64 f.ty
    pure ({ name := t.cv.str v.name, fields := fs } : CtorDecl)
  pure { arity := a.generics.parentCount + a.generics.params.length, ctors }

structure CrateReport where
  crate : String := ""
  bodies : Nat := 0
  translated : Nat := 0
  defs : Nat := 0
  adts : Nat := 0
  adtsRefused : Nat := 0
  /-- Refusal name to occurrences. -/
  occ : Std.HashMap String Nat := {}
  /-- Refusal name to the number of bodies it stops. -/
  inBodies : Std.HashMap String Nat := {}
  /-- Refusal name and detail to occurrences (for the heaviest callees and types). -/
  details : Std.HashMap String Nat := {}

def CrateReport.addBody (r : CrateReport) (o : Out) : CrateReport :=
  let names := o.refusals.map (·.name)
  let uniq := names.eraseDups
  let occ := names.foldl (fun m n => m.insert n (m.getD n 0 + 1)) r.occ
  let inB := uniq.foldl (fun m n => m.insert n (m.getD n 0 + 1)) r.inBodies
  let det := o.refusals.foldl (fun m e =>
    if e.detail == "" then m else
    let k := e.name ++ " | " ++ e.detail
    m.insert k (m.getD k 0 + 1)) r.details
  { r with bodies := r.bodies + 1, translated := r.translated + (if o.refusals.isEmpty then 1 else 0),
           defs := r.defs + o.defs.length, occ, inBodies := inB, details := det }

def reportCrate (w : World) (ci : Nat) (instances : Std.HashMap String Unit := {}) :
    CrateReport × List (DefId × DefDecl) × List (TypeId × TypeDecl) := Id.run do
  match w.crates[ci]? with
  | none => return ({}, [], [])
  | some cv =>
    let t : TCtx := { w, cv, instances }
    let mut r : CrateReport := { crate := cv.name }
    let mut defs : List (DefId × DefDecl) := []
    let mut types : List (TypeId × TypeDecl) := []
    for a in cv.adts do
      let name := (cv.def? a.def_).map defName |>.getD "?"
      r := { r with adts := r.adts + 1 }
      match adtDecl t a with
      | .ok d => types := (name, d) :: types
      | .error e =>
        r := { r with adtsRefused := r.adtsRefused + 1,
                      occ := r.occ.insert e.name (r.occ.getD e.name 0 + 1) }
    for b in cv.bodies do
      let o := translateBody t b
      r := r.addBody o
      if o.refusals.isEmpty then defs := o.defs ++ defs
    for pb in cv.promoted do
      let o := translatePromoted t pb
      r := r.addBody o
      if o.refusals.isEmpty then defs := o.defs ++ defs
    return (r, defs, types)

/-- The workspace with its trait objects and its refused algebraic types worked out: an algebraic type whose
declaration is refused (it holds an unsupported type, or a refused type) is recorded, to a fixed point. -/
def World.finish (w0 : World) : World := Id.run do
  let mut w := w0.withDyns
  for _ in [0:6] do
    let mut bad := w.badAdts
    for cv in w.crates do
      let t : TCtx := { w, cv }
      for a in cv.adts do
        match adtDecl t a, cv.def? a.def_ with
        | .error _, some di => bad := bad.insert di.path ()
        | _, _ => pure ()
    if bad.size == w.badAdts.size then break
    w := { w with badAdts := bad }
  return w

def sortedCounts (m : Std.HashMap String Nat) : List (String × Nat) :=
  (m.toList.toArray.qsort fun a b => a.2 > b.2 || (a.2 == b.2 && a.1 < b.1)).toList

end RustTranslate
