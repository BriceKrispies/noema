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
  -- the alias slots are type variables after the ADT's own parameters (FORMAT.md 5.9, `NAMING.md`)
  let n := a.generics.parentCount + a.generics.params.length
  let slots := declSlots t.cv.tys a
  let t := { t with aliasVars := slots.zipIdx.map fun (ix, j) => (ix, n + j) }
  let ctors ← a.variants.mapM fun v => do
    let fs ← v.fields.mapM fun f => valTyIx t 64 f.ty
    pure ({ name := t.cv.str v.name, fields := fs } : CtorDecl)
  pure { arity := n + slots.length, ctors }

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

/-- The kernel rendering of the pure signature of the function-pointer type `ix` (the key of `World.heapPtrs`). -/
def fnPtrKey (t : TCtx) (ix : Nat) : Option String :=
  match t.cv.tys[ix]? with
  | some (.fnPtr _ false _ tys) => match sigTr t 64 tys with | .ok nt => some nt.fmt | .error _ => none
  | _ => none

/-- Function pointers that thread the heap, to a fixed point with the bodies that do: a pointer type that a body threading
the heap is coerced to threads the heap, and a body that calls through a pointer of such a type threads it too. -/
def World.withHeapPtrs (w0 : World) : World := Id.run do
  let mut w := w0
  for _ in [0:6] do
    let mut sigs := w.heapPtrs
    let mut extra : Std.HashMap String Unit := {}
    for cv in w.crates do
      let t : TCtx := { w, cv }
      for b in cv.bodies do
        let path := ((cv.defs[b.def_]?).map (·.path)).getD ""
        let opTy? : Operand → Option Nat := fun o => match o with
          | .const (.value ty _) => some ty
          | .move p | .copy p => if p.projs.isEmpty then (b.locals[p.loc]?).map (·.ty) else none
          | _ => none
        for blk in b.blocks do
          for st in blk.stmts do
            match st.kind with
            | .assign _ (.cast (.ptrCoercion c _) o dst) =>
              if c.val ≤ 2 then
                let heapFn := match (opTy? o).bind (cv.tys[·]?) with
                  | some (.fnItem d _) => ((cv.defs[d]?).map fun (di : DefInfo) => w.heapBodies.contains di.path).getD false
                  | some (.closure cd _) => closureHeap t cd
                  | _ => false
                if heapFn then
                  if let some k := fnPtrKey t dst then sigs := sigs.insert k ()
            | _ => pure ()
          match blk.term.kind with
          | .call func _ _ _ _ _ .fnPointer =>
            match (opTy? func).bind (fnPtrKey t) with
            | some k => if w.heapPtrs.contains k then extra := extra.insert path ()
            | none => pure ()
          -- such a pointer passed to a standard-library item goes to its `@heap` model
          | .call _ args _ _ _ _ (.item d _) =>
            if ((cv.defs[d]?).map (fun (di : DefInfo) => di.cls == 2)).getD false &&
                args.any (fun o => ((opTy? o).bind (fnPtrKey t)).any w.heapPtrs.contains) then
              extra := extra.insert path ()
          | _ => pure ()
    let h0 := w.heapCalls.foldl (fun (m : Std.HashMap String Unit) (p, d, _) =>
      if d || extra.contains p || w.heapBodies.contains p then m.insert p () else m) {}
    let h := (List.range 60).foldl (fun (m : Std.HashMap String Unit) _ =>
      w.heapCalls.foldl (fun m (p, _, cs) => if !m.contains p && cs.any m.contains then m.insert p () else m) m) h0
    let done := sigs.size == w.heapPtrs.size && h.size == w.heapBodies.size
    w := { w with heapPtrs := sigs, heapBodies := h }
    if done then break
  return w

/-- The host effects of every body, to a fixed point (WG-6519, `NAMING.md` "Effects"): a body performs what the models
it calls perform (their spines' latent effects) and what the bodies and closures it calls, or passes to a model,
perform.  The calls are those of `World.heapCalls`. -/
def World.withEffects (w : World) : World := Id.run do
  if w.models.isEmpty then return w
  let modelEffs := fun (di : DefInfo) =>
    match w.models.get? (defName di) with
    | some ms => spineEffs ms.ty
    | none => []
  let mut direct : Std.HashMap String (List String) := {}
  for cv in w.crates do
    for b in cv.bodies do
      let path := ((cv.defs[b.def_]?).map (·.path)).getD ""
      let mut e : List String := []
      for blk in b.blocks do
        match blk.term.kind with
        | .call _ _ _ _ _ _ (.item d _) =>
          match cv.defs[d]? with
          | some di => if di.cls == 2 || di.cls == 3 then e := effUnion e (modelEffs di)
          | none => pure ()
        | _ => pure ()
      if !e.isEmpty then direct := direct.insert path e
  -- the program effect list: what the effect models perform, together (`harness/effs.py` writes the `@eff` models with it)
  let effAll := w.models.fold (fun acc _ ms => effUnion acc (spineEffs ms.ty)) []
  -- the calls of a standard-library item, per body: the types of the arguments and of the result.  A call where one of
  -- them holds a function that performs effects goes to the item's `@eff` model (`Fn.callTr`), so the body performs
  -- the whole list.
  let mut stdCalls : Array (String × Nat × List Nat) := #[]
  for (cv, ci) in w.crates.zipIdx do
    for b in cv.bodies do
      let path := ((cv.defs[b.def_]?).map (·.path)).getD ""
      let mut tys : List Nat := []
      for blk in b.blocks do
        match blk.term.kind with
        | .call func args dest _ _ _ (.item d _) =>
          match cv.defs[d]? with
          | some di =>
            if di.cls == 2 && di.kind != 30 && !di.path.startsWith "core::ops::function::" then
              let opTy := fun (o : Operand) => match o with
                | .move p | .copy p => if p.projs.isEmpty then (b.locals[p.loc]?).map (·.ty) else none
                | .const (.value t _) => some t
                | _ => none
              tys := tys ++ args.filterMap opTy ++ (if dest.projs.isEmpty then ((b.locals[dest.loc]?).map (·.ty)).toList else [])
              let _ := func
          | none => pure ()
        | _ => pure ()
      if !tys.isEmpty then stdCalls := stdCalls.push (path, ci, tys)
  let rec holds (cv : CV) (effs : Std.HashMap String (List String)) : Nat → Nat → Bool
    | 0, _ => false
    | f + 1, ix =>
      match cv.tys[ix]? with
      | some (.closure cd a) =>
        !(effs.getD (((cv.defs[cd]?).map (·.path)).getD "") []).isEmpty ||
          a.any fun g => match g with | .ty t => holds cv effs f t | _ => false
      | some (.fnItem d _) => !(effs.getD (((cv.defs[d]?).map (·.path)).getD "") []).isEmpty
      | some (.ref _ t) => holds cv effs f t
      | some (.adt _ a) => a.any fun g => match g with | .ty t => holds cv effs f t | _ => false
      | some (.tuple ts) => ts.any (holds cv effs f)
      | _ => false
  let mut effs := direct
  for _ in [0:60] do
    let mut changed := false
    for (p, _, cs) in w.heapCalls do
      let cur := effs.getD p []
      let nxt := cs.foldl (fun acc c => effUnion acc (effs.getD c [])) cur
      if nxt.length != cur.length then
        effs := effs.insert p nxt
        changed := true
    for (p, ci, tys) in stdCalls do
      let cur := effs.getD p []
      if cur.length != effAll.length then
        match w.crates[ci]? with
        | some cv =>
          if tys.any (holds cv effs 8) then
            effs := effs.insert p effAll
            changed := true
        | none => pure ()
    if !changed then break
  return { w with effs, effAll }

def sortedCounts (m : Std.HashMap String Nat) : List (String × Nat) :=
  (m.toList.toArray.qsort fun a b => a.2 > b.2 || (a.2 == b.2 && a.1 < b.1)).toList

end RustTranslate
