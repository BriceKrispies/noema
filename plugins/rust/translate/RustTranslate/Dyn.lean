import RustTranslate.Ty
/-!
# Trait objects (WG-6441)

A `dyn Trait` value is one of finitely many concrete values: the types the workspace unsizes to it.  The translation
makes that closed world explicit: for each `dyn` type there is an algebraic type `rust.dyn.<dyn type>` with one
constructor per concrete type found at an unsizing cast (`&T`, `Box<T>`, `Rc<T>` and `Arc<T>` to the same pointer of
`dyn`), in key order; a cast is the constructor, and a virtual call is a case over the constructors that calls the
implementation of each (`Fn.lean`).  The pointers are transparent (`Ty.lean`), so the sum is the whole value.

The rule is faithful for the translated code because every value of `dyn` type there is made by one of those casts.
A standard-library model must not produce a trait-object value (`NAMING.md`).
-/
namespace RustTranslate
open RustMir

/-- The type a pointer (`&`, `&mut`, `Box`, `Rc`, `Arc`) points to. -/
def pointee? (c : TCtx) (ix : Nat) : Option Nat :=
  match c.cv.tys[ix]? with
  | some (.ref _ e) => some e
  | some (.adt d a) =>
    match (c.cv.def? d).map (·.path) with
    | some "alloc::boxed::Box" | some "alloc::rc::Rc" | some "alloc::sync::Arc" =>
      a.findSome? fun g => match g with | .ty t => some t | _ => none
    | _ => none
  | _ => none

/-- The key of the `dyn` type at `ix`, if it is one. -/
def dynKey? (c : TCtx) (ix : Nat) : Option String :=
  match c.cv.tys[ix]? with
  | some (.dyn _) => some (showTy c 8 ix)
  | _ => none

private def constTy : Constant → Nat
  | .value t _ => t
  | .unevaluated t _ _ _ => t
  | .typeLevel t _ => t

/-- The unsizing casts of the workspace from a concrete type to a `dyn` type (the source and the pointee). -/
def collectDyns (w : World) : Std.HashMap String (Array DynSrc) := Id.run do
  let mut m : Std.HashMap String (Array DynSrc) := {}
  -- every `dyn` type mentioned has an entry, possibly with no constructor
  for cv in w.crates do
    let c : TCtx := { w, cv }
    for t in cv.tys.zipIdx do
      match t.1 with
      | .dyn _ => let k := showTy c 8 t.2; if !m.contains k then m := m.insert k #[]
      | _ => pure ()
  for (cv, ci) in w.crates.zipIdx do
    let c : TCtx := { w, cv }
    for b in cv.bodies do
      for blk in b.blocks do
        for s in blk.stmts do
          match s.kind with
          | .assign _ (.cast (.ptrCoercion k _) o dst) =>
            if k.val == 5 then
              let srcTy : Option Nat := match o with
                | .copy p | .move p => if p.projs.isEmpty then (b.locals[p.loc]?).map (·.ty) else none
                | .const k => some (constTy k)
                | _ => none
              match srcTy.bind (pointee? c), pointee? c dst with
              | some sp, some dp =>
                match dynKey? c dp with
                | some key =>
                  if (dynFnSig? c dp).isNone && tyClosed c 16 sp && (match tyTr c 64 sp with | .ok _ => true | .error _ => false) && !(match cv.tys[sp]? with | some (.dyn _) | some (.slice _) | some (.str) => true | _ => false) then
                    let sk := showTy c 8 sp
                    let cur := m.getD key #[]
                    if !cur.any (·.key == sk) then m := m.insert key (cur.push ⟨sk, ci, sp⟩)
                | none => pure ()
              | _, _ => pure ()
          | _ => pure ()
  -- constructor order is key order
  return m.fold (fun acc k v => acc.insert k (v.qsort (fun a b => a.key < b.key))) {}

def World.withDyns (w : World) : World := { w with dyns := collectDyns w }

/-- The constructor index of the concrete type `sp` (an index in this crate) in the `dyn` type `key`. -/
def dynCtor? (c : TCtx) (key : String) (sp : Nat) : Option Nat :=
  let sk := showTy c 8 sp
  ((c.w.dyns.getD key #[]).findIdx? (·.key == sk))

/-- The algebraic type of one `dyn` type: a constructor per concrete type, holding its value. -/
def dynDecl (w : World) (key : String) : Tr Noema.TypeDecl := do
  let srcs := w.dyns.getD key #[]
  let ctors ← srcs.toList.mapM fun s => do
    let t ← match w.crates[s.crate]? with
      | some cv => tyTr { w, cv } 64 s.ty
      | none => refuse "type:unbound" "crate"
    pure (⟨s!"D{s.key}", [t]⟩ : Noema.CtorDecl)
  pure ⟨0, ctors⟩

end RustTranslate
