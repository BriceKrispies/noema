import RustMir.Blob
import Noema.Core.Syntax
import Std.Data.HashMap
/-!
# The decoded crates as one world (WG-6441)

The translation rules read an NMRX blob through its tables (`RustMir.Crate`).  Lists are slow to index, so a crate is
viewed through arrays (`CV`), and the crates of one workspace are held together (`World`) because a body refers to
items of other crates by their unique path, and an enum defined in another crate has the variant list and the
discriminants only its own blob holds.  Everything here is pure.
-/
namespace RustTranslate
open RustMir

/-- A def reference with its strings resolved. -/
structure DefInfo where
  kind : Nat
  cls : Nat
  crate : String
  path : String
  display : String

/-- One crate seen through arrays. -/
structure CV where
  name : String
  overflow : Bool
  strs : Array String
  defs : Array DefInfo
  tys : Array RustMir.Ty
  consts : Array RustMir.Const
  allocs : Array RustMir.Alloc
  adts : Array AdtDef
  adtDefs : Array String
  impls : Array ImplDef
  traits : Array TraitDef
  bodies : Array Body
  /-- Unique path of the def of each body. -/
  bodyPaths : Array String
  /-- The callee records (declarations without bodies: standard-library items and trait methods). -/
  callees : Array CalleeDef
  /-- The promoted bodies. -/
  promoted : Array PromotedBody

def utf8 (b : ByteArray) : String := (String.fromUTF8? b).getD "<invalid utf8>"

def CV.str (c : CV) (i : Nat) : String := c.strs.getD i "<bad string index>"

def CV.ofCrate (c : Crate) : CV :=
  let strs := c.strings.toArray.map utf8
  let sg := fun (i : Nat) => strs.getD i "<bad string index>"
  let defs := c.defs.toArray.map fun d =>
    { kind := d.kind.val, cls := d.cls.val, crate := sg d.crate, path := sg d.path, display := sg d.display }
  let adts := c.adts.toArray
  { name := sg c.crateName, overflow := c.overflowChecks, strs, defs,
    tys := c.types.toArray, consts := c.consts.toArray, allocs := c.allocs.toArray,
    adts, adtDefs := adts.map fun a => (defs.getD a.def_ { kind := 0, cls := 0, crate := "", path := "", display := "" }).path,
    impls := c.impls.toArray, traits := c.traits.toArray, bodies := c.bodies.toArray,
    bodyPaths := c.bodies.toArray.map fun b => (defs.getD b.def_ { kind := 0, cls := 0, crate := "", path := "", display := "" }).path,
    callees := c.callees.toArray, promoted := c.promoted.toArray }

/-- Standard items that hold interior mutability: a shared borrow of one cannot be the referent's value. -/
def interiorPaths : List String :=
  ["core::cell::", "core::sync::atomic::", "std::sync::", "std::thread::", "core::sync::exclusive::"]

/-- The heap kind of a standard type: a cell (`Cell`, `RefCell`, `Atomic`, `Mutex`, `Once`) or a guard of one (`Ref`,
`RefMut`, `MutexGuard`), whose value is the id of a cell of the heap part of the model.  The content type is the last
type argument of the type (see `Ty.lean`). -/
def cellKind? (path : String) : Option (String × Bool) :=
  match path with
  | "core::cell::Cell" => some ("Cell", false)
  | "core::cell::RefCell" => some ("RefCell", false)
  | "core::cell::Ref" | "core::cell::RefMut" => some ("RefCell", true)
  | "core::sync::atomic::Atomic" => some ("Atomic", false)
  | "std::sync::poison::mutex::Mutex" => some ("Mutex", false)
  | "std::sync::poison::mutex::MutexGuard" => some ("Mutex", true)
  | "core::cell::once::OnceCell" | "std::sync::once_lock::OnceLock" => some ("Once", false)
  | _ => none

/-- The guard types: the cell kind they guard and the operation that releases the borrow. -/
def guardDrop? (path : String) : Option (String × String) :=
  match path with
  | "core::cell::Ref" => some ("RefCell", "guard_drop_ref")
  | "core::cell::RefMut" => some ("RefCell", "guard_drop_mut")
  | "std::sync::poison::mutex::MutexGuard" => some ("Mutex", "guard_drop_mut")
  | _ => none

/-- Standard types of the interior-mutable paths that are plain data (no cell inside). -/
def plainInterior : List String :=
  ["core::cell::BorrowError", "core::cell::BorrowMutError", "core::sync::atomic::Ordering",
   "std::sync::poison::PoisonError"]

/-- Interior mutability the rules do not cover (the cells above are covered): a shared borrow of one is refused. -/
def interiorMutable (path : String) : Bool :=
  interiorPaths.any (fun p => path.startsWith p) && (cellKind? path).isNone && !plainInterior.contains path

/-- An operation of the heap part: the cell kind, the operation, and for the atomics the integer type (they have no
type argument at the call: `Atomic::<u64>::load`). -/
structure HeapOp where
  kind : String
  op : String
  ty : Option String := none

/-- The standard items that act on the heap: by readable path (see `Heap.lean`). -/
def heapOp? (display : String) : Option HeapOp :=
  let h := fun (k o : String) => some { kind := k, op := o : HeapOp }
  match display with
  | "std::cell::Cell::<T>::new" => h "Cell" "new"
  | "std::cell::Cell::<T>::get" => h "Cell" "get"
  | "std::cell::Cell::<T>::set" => h "Cell" "set"
  | "std::cell::Cell::<T>::replace" => h "Cell" "replace"
  | "std::cell::Cell::<T>::into_inner" => h "Cell" "into_inner"
  | "<std::cell::Cell<T> as std::clone::Clone>::clone" => h "Cell" "clone"
  | "std::cell::RefCell::<T>::new" => h "RefCell" "new"
  | "std::cell::RefCell::<T>::into_inner" => h "RefCell" "into_inner"
  | "std::cell::RefCell::<T>::borrow" => h "RefCell" "borrow"
  | "std::cell::RefCell::<T>::borrow_mut" => h "RefCell" "borrow_mut"
  | "std::cell::RefCell::<T>::try_borrow" => h "RefCell" "try_borrow"
  | "std::cell::RefCell::<T>::try_borrow_mut" => h "RefCell" "try_borrow_mut"
  | "std::cell::RefCell::<T>::replace" => h "RefCell" "replace"
  | "<std::cell::Ref<'_, T> as std::ops::Deref>::deref" => h "RefCell" "guard_deref"
  | "<std::cell::RefMut<'_, T> as std::ops::Deref>::deref" => h "RefCell" "guard_deref"
  | "<std::cell::RefMut<'_, T> as std::ops::DerefMut>::deref_mut" => h "RefCell" "guard_deref_mut"
  | "std::sync::Mutex::<T>::new" => h "Mutex" "new"
  | "std::sync::Mutex::<T>::into_inner" => h "Mutex" "into_inner"
  | "std::sync::Mutex::<T>::lock" => h "Mutex" "lock"
  | "<std::sync::MutexGuard<'_, T> as std::ops::Deref>::deref" => h "Mutex" "guard_deref"
  | "<std::sync::MutexGuard<'_, T> as std::ops::DerefMut>::deref_mut" => h "Mutex" "guard_deref_mut"
  | "std::sync::OnceLock::<T>::new" | "std::cell::OnceCell::<T>::new"
  | "<std::cell::OnceCell<T> as std::default::Default>::default"
  | "<std::sync::OnceLock<T> as std::default::Default>::default" => h "Once" "new"
  | "std::sync::OnceLock::<T>::get" | "std::cell::OnceCell::<T>::get" => h "Once" "get"
  | "std::sync::OnceLock::<T>::get_or_init" | "std::cell::OnceCell::<T>::get_or_init" => h "Once" "get_or_init"
  | "std::sync::OnceLock::<T>::into_inner" | "std::cell::OnceCell::<T>::into_inner" => h "Once" "into_inner"
  | "<std::cell::OnceCell<T> as std::clone::Clone>::clone" => h "Once" "clone"
  | _ =>
    let pre := "std::sync::atomic::Atomic::<"
    let dpre := "<std::sync::atomic::Atomic<"
    if display.startsWith pre then
      match (display.drop pre.length).toString.splitOn ">::" with
      | [t, op] => if ["new", "load", "store", "fetch_add", "fetch_sub", "swap"].contains op then some { kind := "Atomic", op, ty := some t } else none
      | _ => none
    else if display.startsWith dpre then
      match (display.drop dpre.length).toString.splitOn "> as std::default::Default>::default" with
      | [t, ""] => some { kind := "Atomic", op := "default", ty := some t }
      | _ => none
    else none

/-- The type has interior mutability reachable by value (or is a shape the Freeze rule cannot judge: raw pointers,
`dyn`).  `nf` holds the workspace algebraic types already known to have it.  Type parameters are assumed Freeze: a
generic definition is translated for those instantiations only, and a call that instantiates one with a type that is
not Freeze is refused where the call is. -/
def tyNonFree (cv : CV) (nf : Std.HashMap String Unit) : Nat → Nat → Bool
  | 0, _ => false
  | fuel + 1, ix =>
    let args := fun (l : List GArg) => l.any fun a => match a with | .ty t => tyNonFree cv nf fuel t | _ => false
    match cv.tys[ix]? with
    | none => true
    | some t =>
      match t with
      | .adt d a =>
        match cv.defs[d]? with
        | some di => interiorMutable di.path || nf.contains di.path || args a
        | none => true
      | .ref true _ => false
      | .array e _ | .slice e | .ref false e => tyNonFree cv nf fuel e
      | .tuple ts => ts.any (tyNonFree cv nf fuel)
      | .closure _ a | .coroutine _ a => args a
      | .rawPtr _ _ => true
      | _ => false

/-- The type holds a `&mut` at its top or in a field of a value it contains (`carries` holds the workspace algebraic
types known to).  Such a value is in-out wherever it is passed by value, because mutations through the reference it
holds must reach the referent. -/
def tyCarries (cv : CV) (cr : Std.HashMap String Unit) : Nat → Nat → Bool
  | 0, _ => false
  | fuel + 1, ix =>
    let args := fun (l : List GArg) => l.any fun a => match a with | .ty t => tyCarries cv cr fuel t | _ => false
    match cv.tys[ix]? with
    | none => false
    | some t =>
      match t with
      | .ref true _ => true
      | .adt d a =>
        match cv.defs[d]? with
        | some di => cr.contains di.path || args a
        | none => false
      | .array e _ | .slice e => tyCarries cv cr fuel e
      | .tuple ts => ts.any (tyCarries cv cr fuel)
      | .closure _ a => args a
      | _ => false

/-- A closure bound on a type parameter: parameter index, closure kind (0 `Fn`, 1 `FnMut`, 2 `FnOnce`), the argument
types and the result type (indices into the tables of the crate the bound is read in). -/
structure FnBound where
  param : Nat
  kind : Nat
  ins : List Nat
  out : Nat

/-- The closure bounds among where-clauses: `F: Fn(A, B) -> C` is a trait clause on `F` with the tuple of arguments and
a projection clause giving the output. -/
def fnBoundsOf (cv : CV) (preds : List Pred) : List FnBound :=
  preds.filterMap fun p =>
    match p with
    | .trait 0 d [.ty self, .ty tup] =>
      let k := match (cv.defs[d]?).map (·.path) with
        | some "core::ops::function::Fn" => some 0
        | some "core::ops::function::FnMut" => some 1
        | some "core::ops::function::FnOnce" => some 2
        | _ => none
      match k, cv.tys[self]?, cv.tys[tup]? with
      | some k, some (.param i _), some (.tuple xs) =>
        let out := preds.findSome? fun q => match q with
          | .proj _ [.ty s2, .ty t2] (.ty o) => if s2 == self && t2 == tup then some o else none
          | _ => none
        out.map fun o => ⟨i, k, xs, o⟩
      | _, _, _ => none
    | .trait 0 d [.ty self] =>
      -- `H: Hasher`: the models have one hasher, `rust.std.h.Sip`, so the parameter stands for it (kind 9)
      match (cv.defs[d]?).map (·.path), cv.tys[self]? with
      | some "core::hash::Hasher", some (.param i _) => some ⟨i, 9, [], 0⟩
      | _, _ => none
    | _ => none

/-- Where an item with a declaration lives: crate number and index in that crate's table. -/
structure Loc where
  crate : Nat
  idx : Nat

/-- A concrete type a `dyn` type can hold: found at an unsizing cast of the workspace. -/
structure DynSrc where
  key : String
  crate : Nat
  ty : Nat

/-- A standard-library model as the translation sees it: the names of its type parameters (matched by name against
the parameters of the called item, `NAMING.md`) and its type. -/
structure ModelSig where
  tparams : List String
  ty : Noema.Ty

/-- The crates of a workspace, with lookups by unique path. -/
structure World where
  crates : Array CV
  adt : Std.HashMap String Loc
  body : Std.HashMap String Loc
  /-- Unique paths of the algebraic types that implement `Drop`. -/
  dropAdts : Std.HashMap String Unit
  /-- Unique paths of the workspace algebraic types with interior mutability reachable by value. -/
  nonFree : Std.HashMap String Unit
  /-- Unique paths of the workspace algebraic types that carry a `&mut` (see `tyCarries`). -/
  carries : Std.HashMap String Unit
  /-- Unique paths of the bodies that thread the heap (they use a cell operation, or call a body that does). -/
  heapBodies : Std.HashMap String Unit
  /-- Per body: its path, whether it uses the heap directly, and the paths it calls (the input of `heapBodies`). -/
  heapCalls : Array (String × Bool × List String) := #[]
  /-- The function-pointer types (the kernel rendering of their pure signature) that a function threading the heap is
  coerced to: a pointer of such a type threads the heap, and a pure function stored in one is wrapped (`NAMING.md`). -/
  heapPtrs : Std.HashMap String Unit := {}
  /-- Unique paths of the workspace algebraic types the rules refuse (a body that mentions one is refused). -/
  badAdts : Std.HashMap String Unit := {}
  /-- Promoted bodies by owner path and index (`<path>#<index>`). -/
  promotedAt : Std.HashMap String Loc := {}
  /-- Callee records by unique path of the callee. -/
  calleeRec : Std.HashMap String Loc := {}
  /-- The standard-library models by kernel name (`rust.std.<id>`), when they are linked. -/
  models : Std.HashMap String ModelSig := {}
  /-- Standard-library items by kernel name (`rust.std.<path>`) to their readable path. -/
  stdDisplay : Std.HashMap String String
  /-- For each `dyn` type (by its rendering) the concrete types it can hold, in constructor order (see `Dyn.lean`). -/
  dyns : Std.HashMap String (Array DynSrc) := {}

/-- Does the body of a closure write to what it captures?  A conservative scan of its statements: a local is tied to
the captures when it is the environment (local 1) or is assigned from a place of a tied local; a write is an
assignment through a tied local (a field or a dereference), a mutable borrow of a place of a tied local, or setting a
discriminant of one.  A closure that does not write needs no state-passing, whatever its kind says. -/
def bodyWritesCaptures (b : RustMir.Body) : Bool := Id.run do
  let rooted := fun (tied : List Nat) (p : Place) => tied.contains p.loc
  let opRooted := fun (tied : List Nat) (o : Operand) => match o with
    | .copy p | .move p => rooted tied p
    | _ => false
  let rvRooted := fun (tied : List Nat) (r : Rvalue) => match r with
    | .use o | .cast _ o _ | .unary _ o | .repeat_ o _ => opRooted tied o
    | .ref _ p | .rawPtr _ p | .copyForDeref p | .discriminant p => rooted tied p
    | .aggregate _ os => os.any (opRooted tied)
    | .binary _ a c => opRooted tied a || opRooted tied c
    | _ => false
  -- tie the locals to the captures, to a fixed point
  let mut tied : List Nat := [1]
  for _ in [0:8] do
    for blk in b.blocks do
      for st in blk.stmts do
        match st.kind with
        -- storing a value computed from the captures into the place of another local (`*param = v`) does not tie that local
        | .assign d r => if d.projs.isEmpty && rvRooted tied r && !tied.contains d.loc then tied := d.loc :: tied
        | _ => pure ()
      match blk.term.kind with
      | .call _ args d _ _ _ _ => if args.any (opRooted tied) && !tied.contains d.loc then tied := d.loc :: tied
      | _ => pure ()
  let mut writes := false
  for blk in b.blocks do
    for st in blk.stmts do
      match st.kind with
      | .assign d r =>
        if rooted tied d && !d.projs.isEmpty then writes := true
        match r with
        | .ref k p => if k.val ≥ 3 && rooted tied p then writes := true
        | _ => pure ()
      | .setDiscriminant p _ => if rooted tied p then writes := true
      | _ => pure ()
    match blk.term.kind with
    | .call _ _ d _ _ _ _ => if rooted tied d && !d.projs.isEmpty then writes := true
    | _ => pure ()
  return writes

def World.ofCrates (cs : Array Crate) (heapClosures : Bool := false) : World :=
  let cvs : Array CV := cs.map CV.ofCrate
  let step := fun (acc : Std.HashMap String Loc × Std.HashMap String Loc) (ci : Nat) (c : CV) =>
    let adt := (c.adtDefs.zipIdx).foldl (fun m (p, i) => m.insert p ⟨ci, i⟩) acc.1
    let body := (c.bodyPaths.zipIdx).foldl (fun m (p, i) => m.insert p ⟨ci, i⟩) acc.2
    (adt, body)
  let r := (cvs.zipIdx).foldl (fun acc (c, ci) => step acc ci c) ({}, {})
  let drops := cvs.foldl (fun (m : Std.HashMap String Unit) c =>
    c.impls.foldl (fun m i =>
      match i.traitRef with
      | some tr =>
        if ((c.defs[tr.trait]?).map (·.path)) == some "core::ops::drop::Drop" then
          match c.tys[i.selfTy]? with
          | some (.adt d _) => match c.defs[d]? with | some di => m.insert di.path () | none => m
          | _ => m
        else m
      | none => m) m) {}
  let round := fun (nf : Std.HashMap String Unit) =>
    cvs.foldl (fun nf cv =>
      (cv.adts.zip cv.adtDefs).foldl (fun nf (a, path) =>
        if nf.contains path then nf
        else if a.variants.any (fun v => v.fields.any fun f => tyNonFree cv nf 64 f.ty) then nf.insert path ()
        else nf) nf) nf
  let nf := (List.range 12).foldl (fun nf _ => round nf) {}
  let roundC := fun (cr : Std.HashMap String Unit) =>
    cvs.foldl (fun cr cv =>
      (cv.adts.zip cv.adtDefs).foldl (fun cr (a, path) =>
        if cr.contains path then cr
        else if a.variants.any (fun v => v.fields.any fun f => tyCarries cv cr 64 f.ty) then cr.insert path ()
        else cr) cr) cr
  let cr := (List.range 12).foldl (fun cr _ => roundC cr) {}
  let disp := cvs.foldl (fun (m : Std.HashMap String String) c =>
    c.defs.foldl (fun m d => if d.cls == 2 || d.cls == 3 then m.insert ("rust.std." ++ d.path) d.display else m) m) {}
  -- the bodies that use the heap: directly (a cell operation, a drop of a guard) or through a call, to a fixed point
  let info := cvs.foldl (fun (acc : Array (String × Bool × List String)) cv =>
    cv.bodies.foldl (fun acc b =>
      let path := (cv.defs[b.def_]?).map (·.path) |>.getD ""
      let calleeOf := fun (res : Resolution) (func : Operand) =>
        match res with
        | .item d _ =>
          match cv.defs[d]? with
          | some di =>
            if di.cls == 2 || di.cls == 3 then ((heapOp? di.display).isSome, [])
            else if di.cls == 0 || di.cls == 1 then (false, [di.path]) else (false, [])
          | none => (false, [])
        | .closure =>
          match func with
          | .const (.value t .zeroSized) =>
            match cv.tys[t]? with
            | some (.fnItem _ (.ty f :: _)) =>
              match cv.tys[f]? with
              | some (.closure cd _) => (false, [((cv.defs[cd]?).map (fun (di : DefInfo) => di.path)).getD ""])
              | _ => (false, [])
            | _ => (false, [])
          | _ => (false, [])
        | _ => (false, [])
      let (direct, calls) := b.blocks.foldl (fun (st : Bool × List String) blk =>
        match blk.term.kind with
        | .call func args _ _ _ _ res =>
          let (d, c) := calleeOf res func
          -- a closure that writes its captures, passed to a standard-library item: the items take it as a closure that
          -- threads the heap (`NAMING.md`), so the body threads it
          let stdCall := match res with
            | .item cd _ => ((cv.defs[cd]?).map (fun di => di.cls == 2 && !di.path.startsWith "core::ops::function::" && di.kind != 30)).getD false
            | _ => false
          let writing := fun (o : Operand) =>
            match o with
            | .move p | .copy p =>
              if !p.projs.isEmpty then false else
              let cl := (b.locals[p.loc]?).bind fun lc => cv.tys[lc.ty]?
              let cl := match cl with
                | some (.ref _ t) => cv.tys[t]?
                | o => o
              match cl with
              | some (.closure cd2 _) =>
                match (cv.defs[cd2]?).bind fun di => r.2.get? di.path with
                | some l => match (cvs[l.crate]?).bind fun c2 => c2.bodies[l.idx]? with
                  | some cb => bodyWritesCaptures cb
                  | none => false
                | none => false
              | _ => false
            | _ => false
          -- a closure passed to a standard-library item that uses a cell makes the caller thread the heap too
          let closPaths := if !stdCall then [] else args.filterMap fun o =>
            match o with
            | .move p | .copy p =>
              if !p.projs.isEmpty then none else
              let cl := (b.locals[p.loc]?).bind fun lc => cv.tys[lc.ty]?
              let cl := match cl with
                | some (.ref _ t) => cv.tys[t]?
                | o => o
              match cl with
              | some (.closure cd2 _) => (cv.defs[cd2]?).map (·.path)
              | _ => none
            | _ => none
          (st.1 || d || (heapClosures && stdCall && args.any writing), closPaths ++ c ++ st.2)
        | .drop p _ _ _ =>
          let guard := p.projs.isEmpty && (match (b.locals[p.loc]?).bind fun lc => cv.tys[lc.ty]? with
            | some (.adt d _) => match cv.defs[d]? with
              | some di => (guardDrop? di.path).isSome
              | none => false
            | _ => false)
          (st.1 || guard, st.2)
        | _ => st) (false, [])
      acc.push (path, direct, calls)) acc) #[]
  let h0 := info.foldl (fun (m : Std.HashMap String Unit) (p, d, _) => if d then m.insert p () else m) {}
  let h := (List.range 60).foldl (fun (m : Std.HashMap String Unit) _ =>
    info.foldl (fun m (p, _, cs) => if !m.contains p && cs.any m.contains then m.insert p () else m) m) h0
  let callees := (cvs.zipIdx).foldl (fun (m : Std.HashMap String Loc) (cv, ci) =>
    (cv.callees.zipIdx).foldl (fun m (cd, i) =>
      match cv.defs[cd.def_]? with
      | some di => if m.contains di.path then m else m.insert di.path ⟨ci, i⟩
      | none => m) m) {}
  let proms := (cvs.zipIdx).foldl (fun (m : Std.HashMap String Loc) (cv, ci) =>
    (cv.promoted.zipIdx).foldl (fun m (pb, i) =>
      match cv.defs[pb.owner]? with
      | some di => m.insert (di.path ++ "#" ++ toString pb.index) ⟨ci, i⟩
      | none => m) m) {}
  { crates := cvs, adt := r.1, body := r.2, dropAdts := drops, nonFree := nf, carries := cr, heapBodies := h, heapCalls := info,
    stdDisplay := disp, calleeRec := callees, promotedAt := proms }

/-- The closure bounds in force in the definition at `path` of crate `cv`: its own where-clauses and those of every
enclosing item (function, impl, trait) in the same crate. -/
def World.boundsFor (w : World) (cv : CV) (path : String) (own : List Pred) : List FnBound := Id.run do
  let mut preds := own
  let segs := path.splitOn "::"
  for n in [1:segs.length] do
    let pre := "::".intercalate (segs.take n)
    match w.body.get? pre with
    | some l =>
      if let some c2 := w.crates[l.crate]? then
        if c2.name == cv.name then
          if let some b := c2.bodies[l.idx]? then preds := preds ++ b.generics.preds
    | none => pure ()
    for im in cv.impls do
      if ((cv.defs[im.def_]?).map (·.path)) == some pre then preds := preds ++ im.generics.preds
    for tr in cv.traits do
      if ((cv.defs[tr.def_]?).map (·.path)) == some pre then preds := preds ++ tr.generics.preds
  return fnBoundsOf cv preds

def World.adtOf? (w : World) (path : String) : Option AdtDef :=
  match w.adt.get? path with
  | some l => (w.crates[l.crate]?).bind fun c => c.adts[l.idx]?
  | none => none

end RustTranslate
