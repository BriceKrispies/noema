import RustTranslate.Ty
import RustTranslate.Build
import RustTranslate.IntRules
import RustTranslate.Cells
import RustTranslate.Dict
import RustTranslate.Dyn
/-!
# MIR bodies as Noema definitions (WG-6441)

The rules, stated once (docs/design/rust-translation.md):

* **A body is a family of definitions.**  Each reachable basic block is a definition `<path>::bbN` over the same type
  parameters as the body; its one parameter holds the locals live on entry to the block (none: `unit`, one: itself, more:
  `rust.tuple.N`); a `goto` is a call of the target's definition.  The body's own definition takes the arguments, curried,
  and enters block 0.
* **Locals are variables.**  An assignment rebinds the local (a `let`); an assignment to a projection rebuilds the
  value (`case` and `con`, `arrSet`).  Storage markers, fake reads, retags, coverage and the other statements that only
  steer the borrow checker or the optimiser have no effect and no rule.
* **Panics end the run.**  A failed assertion, `unreachable` and every `fail` of a callee is the kernel's structured failure;
  unwind and cleanup blocks are never entered, so they have no translation.
* **Borrows.**  A shared borrow is the value of the borrowed place (the Freeze rule: nothing reachable has interior
  mutability).  Mutable borrows, raw pointers, statics and thread locals have no rule yet: they are refusals.
-/
namespace RustTranslate
open RustMir Noema

/-- Where a `&mut` local writes through to: the place it borrows, or the content of a cell (a `RefMut` dereference). -/
inductive Home where
  | place (p : Place)
  | cell (key : String) (idLoc : Nat)

/-- A heap cell that holds the environment of a closure that lives on in a lazy iterator (WG-6441): created by the call
into `dest`, which takes the closure as an argument and returns the iterator that holds it.  Its id is kept in the
pseudo-local `pseudoBase + slot index`. -/
structure CellSlot where
  /-- The place that holds the closure value (the closure local, or what a `&mut` to it borrows). -/
  clo : Place
  /-- The local the creating call returns into. -/
  dest : Nat
  /-- 0: the heap cell of a closure's environment (`pseudo` holds its id); 1: the `back` function that a call returns
  with a `&mut` it derived from an argument (the (referent, back) encoding, `plugins/rust/std/NAMING.md`): `pseudo`
  holds it, `tgt` is the place of the argument it maps the referent's final value to, `argPos` that argument's position. -/
  kind : Nat := 0
  tgt : Place := ⟨0, []⟩
  argPos : Nat := 0

structure BCtx where
  t : TCtx
  body : Body
  path : String
  nTparams : Nat
  locals : Array Local
  blocks : Array RustMir.Block
  isClosure : Bool
  /-- Per local of type `&mut _`: the place it borrows (the borrow is a statically known alias of it), see `Fn.analyseRefs`. -/
  homes : Array (Option Home) := #[]
  /-- The pseudo-local that holds the heap, in a body that threads it. -/
  hLoc : Option Nat := none
  /-- Per local that holds `&mut` fields (a struct, tuple or closure built from borrows): for each such field its
  variant, position, type and the place it borrows.  A write to the local writes the fields back to those places. -/
  fieldHomes : Array (List (Option Nat × Nat × Nat × Place)) := #[]
  /-- The cells of closures that outlive the call that takes them (see `CellSlot`), the first pseudo-local that holds
  one of their ids, and per local the slots of the closures its value holds. -/
  slots : Array CellSlot := #[]
  /-- Per local: the slots of kind 1 whose `back` runs when the local is written. -/
  backsOf : Array (List Nat) := #[]
  pseudoBase : Nat := 0
  carry : Array (List Nat) := #[]
  /-- The parameters that are in-out (`&mut`), in order, and the types of their values. -/
  outLocals : List Nat := []
  outTys : List NTy := []
  /-- The declared result type (without the in-out components). -/
  retTy : NTy := .unit
  /-- The host effects the body may perform (`World.effs`): the latent effects of its innermost arrow and of each of its
  block definitions (WG-6519). -/
  effs : List String := []
  /-- The body is translated as a thread computation (WG-6545, `World.thrBodies`): each block is one step, a call of a
  thread computation passes the rest of the block as its continuation, and the body's continuation, which takes a
  `kArg`, is the variable `2000010`. -/
  thr : Bool := false
  kArg : NTy := .unit

def BCtx.c (x : BCtx) : TCtx := x.t

def BCtx.ty? (x : BCtx) (ix : Nat) : Option RustMir.Ty := x.t.cv.tys[ix]?

def BCtx.tyOf (x : BCtx) (ix : Nat) : Tr NTy := RustTranslate.tyOf x.t ix

def tvarsOf (n : Nat) : List NTy := (List.range n).map Noema.Ty.tvar

/-! ## Places -/

/-- The type of the place after one projection. -/
def projTy (x : BCtx) (ty : Nat) : Proj → Tr Nat
  | .deref =>
    match x.ty? ty with
    | some (.ref _ e) => pure e
    | some (.rawPtr _ _) => refuse "place:deref-raw-pointer"
    | some (.adt d a) =>
      -- `Box<T>` is its content (Ty.lean); any other smart pointer is a call to `deref`
      match (x.t.cv.def? d).map (·.path), a.findSome? (fun g => match g with | .ty t => some t | _ => none) with
      | some "alloc::boxed::Box", some t => pure t
      | _, _ => refuse "place:deref-box"
    | _ => refuse "place:deref-non-reference"
  | .field _ t => pure t
  | .index _ | .constIndex _ _ _ | .subslice _ _ _ =>
    match x.ty? ty with
    | some (.array e _) => pure e
    | some (.slice e) => pure e
    | some (.adt d a) =>
      match (x.t.cv.def? d).map (·.path), a.findSome? (fun g => match g with | .ty t => some t | _ => none) with
      | some "alloc::vec::Vec", some e => pure e
      | _, _ => refuse "place:index-unsupported"
    | _ => refuse "place:index-unsupported"
  | .downcast _ => pure ty
  | .opaqueCast _ => refuse "place:opaque-cast"
  | .unwrapBinder _ => refuse "place:unsafe-binder"

/-- A standard-library wrapper that is its content (`Box`, the pointer types it is built from, the `MaybeUninit` union
and the `ManuallyDrop` and `MaybeDangling` wrappers): a field projection of one is the value itself. -/
def transparentStd (x : BCtx) (ty : Nat) : Bool :=
  match x.ty? ty with
  | some (.adt d _) =>
    match (x.t.cv.def? d).map (·.path) with
    | some "alloc::boxed::Box" | some "core::ptr::unique::Unique" | some "core::ptr::non_null::NonNull"
    | some "core::mem::maybe_uninit::MaybeUninit" | some "core::mem::manually_drop::ManuallyDrop"
    | some "core::mem::maybe_dangling::MaybeDangling" => true
    | _ => false
  | _ => false

/-- The pointer inside a `Box` (`(b.0).0`): the place of a `Box` local read down to its raw pointer. -/
def boxInternal (x : BCtx) (m : Place) : Bool :=
  m.projs.length == 2 && m.projs.all (fun p => match p with | .field _ _ => true | _ => false) &&
    (match (x.locals[m.loc]?).bind (fun l => x.ty? l.ty) with
     | some (.adt d _) => ((x.t.cv.def? d).map (·.path)) == some "alloc::boxed::Box"
     | _ => false)

/-- A dereference of a raw pointer that is known to point into a `Box` local is that local (the pattern of `vec![..]`:
`Box::new_uninit`, a write through the pointer taken from the box, `box_assume_init_into_vec_unsafe`). -/
def normPlace (x : BCtx) (p : Place) : Place :=
  match p.projs with
  | .deref :: rest =>
    match (x.locals[p.loc]?).bind (fun l => x.ty? l.ty), (x.homes[p.loc]?).bind id with
    | some (.rawPtr _ _), some (.place h) => ⟨h.loc, h.projs ++ rest⟩
    | _, _ => p
  | _ => p

def placeTy (x : BCtx) (p0 : Place) : Tr Nat := do
  let p := normPlace x p0
  let l ← (x.locals[p.loc]?).elim (refuse "item:local-type" s!"local {p.loc}") pure
  p.projs.foldlM (fun ty pr => projTy x ty pr) l.ty

/-- The constructors a value of type `ty` can have: the kernel type name, its arguments and the field count of each. -/
def ctorsAt (x : BCtx) (ty : Nat) : Tr (String × List NTy × Array Nat) := do
  match x.ty? ty with
  | some (.tuple ts) =>
    let tys ← tysTr x.t 64 ts
    pure (tupleName ts.length, tys, #[ts.length])
  | some (.adt d a) =>
    let di ← (x.t.cv.def? d).elim (refuse "type:unbound") pure
    match adtShape? x.t di with
    | none => refuse "type:std-adt-shape" (di.path ++ " (fields)")
    | some sh =>
      let targs ← gargsTr x.t 64 a
      let sargs ← slotArgsTr x.t 64 d a di.path
      pure (defName di, targs ++ sargs, sh.variants.map (·.1))
  | some (.closure _ a) =>
    match closureUpvars? x.t a with
    | some us =>
      let tys ← us.mapM (valTyIx x.t 64)
      pure (tupleName us.length, tys, #[us.length])
    | none => refuse "type:unbound" "closure upvars"
  | _ => refuse "place:std-field" "field of a type with no known constructors"

/-- The field `i` (of type `fty`) of `cur`, a value of type `ty` known to be variant `var`. -/
def fieldGet (x : BCtx) (cur : B) (ty : Nat) (var : Option Nat) (i : Nat) (fty : Nat) : Tr B := do
  let (_, _, counts) ← ctorsAt x ty
  let k := var.getD 0
  let ft ← valTyIx x.t 64 fty
  if (counts[k]?).isNone then refuse "place:std-field" "variant out of range" else
  pure (B.caseF cur (counts.toList.zipIdx.map fun (n, v) =>
    (n, fun ns => if v == k then B.var (ns.getD i 0) else B.fail ft "field of another variant")))

/-- The value `cur` with field `i` replaced by `f (old field)`. -/
def fieldUpd (x : BCtx) (cur : B) (ty : Nat) (var : Option Nat) (i : Nat) (f : B → Tr B) : Tr B := do
  let (tname, targs, counts) ← ctorsAt x ty
  let k := var.getD 0
  let whole := Noema.Ty.adt tname targs
  let n ← (counts[k]?).elim (refuse "place:std-field" "variant out of range") pure
  -- the alternative of the active variant rebuilds the value; the new field is built where the old one is bound
  let _ ← f (B.var 0)   -- probe: a refusal of `f` does not depend on the environment
  pure (B.caseF cur (counts.toList.zipIdx.map fun (m, v) =>
    (m, fun ns =>
      if v == k then
        let newField : B := match f (B.var (ns.getD i 0)) with
          | .ok b => b
          | .error _ => B.fail whole "refused"
        B.con tname targs k ((List.range n).map fun j => if j == i then newField else B.var (ns.getD j 0))
      else B.fail whole "assignment through another variant")))

/-- Read a place: the local's value, then each projection. -/
def readProjs (x : BCtx) (e : B) (ty : Nat) (var : Option Nat) : List Proj → Tr B
  | [] => pure e
  | p :: rest => do
    match p with
    | .deref => readProjs x e (← projTy x ty p) none rest
    | .field i t =>
      if transparentStd x ty then readProjs x e t none rest
      else readProjs x (← fieldGet x e ty var i t) t none rest
    | .downcast v => readProjs x e ty (some v) rest
    | .index l =>
      let et ← projTy x ty p
      let elem ← x.tyOf et
      let idx := B.lift1 (fun a => .prim (.iToInt .u64) [a]) (B.var l)
      readProjs x (B.prim (.arrGet elem) [e, idx]) et none rest
    | .constIndex off _ fromEnd =>
      let et ← projTy x ty p
      let elem ← x.tyOf et
      let idx : B := if fromEnd then B.prim .intSub [B.prim (.arrLen elem) [e], B.lit (.lit (.int off))]
        else B.lit (.lit (.int off))
      readProjs x (B.prim (.arrGet elem) [e, idx]) et none rest
    | .subslice _ _ _ => refuse "place:subslice"
    | .opaqueCast _ => refuse "place:opaque-cast"
    | .unwrapBinder _ => refuse "place:unsafe-binder"

def readPlace (x : BCtx) (p0 : Place) : Tr B := do
  let p := normPlace x p0
  let l ← (x.locals[p.loc]?).elim (refuse "item:local-type" s!"local {p.loc}") pure
  readProjs x (B.var p.loc) l.ty none p.projs

/-- The value of a local after assigning `new` through the projections. -/
def updProjs (x : BCtx) (cur : B) (ty : Nat) (var : Option Nat) (new : B) : List Proj → Tr B
  | [] => pure new
  | p :: rest => do
    match p with
    | .deref => updProjs x cur (← projTy x ty p) none new rest
    | .field i t =>
      if transparentStd x ty then updProjs x cur t none new rest
      else fieldUpd x cur ty var i fun old => updProjs x old t none new rest
    | .downcast v => updProjs x cur ty (some v) new rest
    | .index l =>
      let et ← projTy x ty p
      let elem ← x.tyOf et
      let idx := B.lift1 (fun a => .prim (.iToInt .u64) [a]) (B.var l)
      let old := B.prim (.arrGet elem) [cur, idx]
      let inner ← updProjs x old et none new rest
      pure (B.prim (.arrSet elem) [cur, idx, inner])
    | .constIndex off _ fromEnd =>
      let et ← projTy x ty p
      let elem ← x.tyOf et
      let idx : B := if fromEnd then B.prim .intSub [B.prim (.arrLen elem) [cur], B.lit (.lit (.int off))]
        else B.lit (.lit (.int off))
      let old := B.prim (.arrGet elem) [cur, idx]
      let inner ← updProjs x old et none new rest
      pure (B.prim (.arrSet elem) [cur, idx, inner])
    | .subslice _ _ _ => refuse "place:subslice"
    | .opaqueCast _ => refuse "place:opaque-cast"
    | .unwrapBinder _ => refuse "place:unsafe-binder"

/-- `place = v; k` as a function of the continuation `k`.  Two rules make a `&mut` an alias rather than a pointer:

* a write through a `&mut` local whose borrow is a statically known alias of a place (`homes`) also writes the new
  value to that place, so the place is current wherever it is next read (the borrow checker guarantees nothing reads it
  meanwhile);
* a write to a local that holds `&mut` fields (`fieldHomes`) writes each such field back to the place it borrows. -/
def assignWF (x : BCtx) : Nat → Place → B → Tr (B → B)
  | 0, _, _ => refuse "place:mut-reference-alias" "chain of borrows too long"
  | fuel + 1, p0, v => do
    let p := normPlace x p0
    if x.hLoc == some p.loc || (p.loc ≥ x.pseudoBase && x.pseudoBase > 0) then pure (fun k => B.bind p.loc v k) else
    let l ← (x.locals[p.loc]?).elim (refuse "item:local-type" s!"local {p.loc}") pure
    let whole ← match p.projs with
      | [] => pure v
      | _ => updProjs x (B.var p.loc) l.ty none v p.projs
    let wt ← match p.projs, (x.homes[p.loc]?).bind id with
      | _ :: _, some (.place h) => if isMutRef x.t l.ty then assignWF x fuel h (B.var p.loc) else pure id
      | _ :: _, some (.cell key idLoc) =>
        match x.hLoc with
        | none => refuse "call:heap-unthreaded" "a write into a cell outside a body that threads the heap"
        | some hl =>
          pure fun k => B.bind hl (B.appN (B.ref ("rust.heap.vwrite@" ++ key) []) [B.var idLoc, B.var p.loc, B.var hl]) k
      | _, _ => pure id
    let wbs ← (x.fieldHomes.getD p.loc []).mapM fun (var, i, fty, h) => do
      let fld ← fieldGet x (B.var p.loc) l.ty var i fty
      assignWF x fuel h fld
    -- a local derived from a borrow by a call writes the borrowed argument through that call's `back`
    let bks ← ((x.backsOf.getD p.loc []).mapM fun s => do
      match x.slots[s]? with
      | some sl => assignWF x fuel sl.tgt (B.app (B.var (x.pseudoBase + s)) (B.var p.loc))
      | none => pure id)
    pure (fun k => B.bind p.loc whole (wt ((wbs ++ bks).foldr (fun w acc => w acc) k)))

def assignW (x : BCtx) (p : Place) (v : B) : Tr (B → B) := assignWF x 32 p v

/-! ## Constants and operands -/

def bytesOfAlloc (x : BCtx) (a : Nat) (len : Nat) : Option ByteArray :=
  match x.t.cv.allocs[a]? with
  | some (.memory _ _ bs _ _) => if len ≤ bs.size then some (bs.extract 0 len) else none
  | _ => none

/-- A literal array of `n` kernel expressions. -/
def arrayOf (elem : NTy) (xs : List B) : B :=
  xs.foldl (fun acc e => B.prim (.arrPush elem) [acc, e]) (B.prim (.arrEmpty elem) [])

def scalarLit (x : BCtx) (ty : Nat) (bits : Nat) : Tr Expr := do
  match x.ty? ty with
  | some .bool => pure (.lit (.bool (bits != 0)))
  | some .char =>
    if h : bits.isValidChar then pure (.lit (.char (Char.ofNatAux bits h))) else refuse "const:bad-char"
  | some (.float k) =>
    match k.val with
    | 1 => pure (.lit (.f32 (UInt32.ofNat bits)))
    | 2 => pure (.lit (.f64 (UInt64.ofNat bits)))
    | _ => refuse "const:float-width"
  | some t =>
    match intWidth? t with
    | some w => pure (.lit (w.lit bits))
    | none => refuse "const:scalar-type"
  | none => refuse "type:unbound"

/-- Does the standard-library item `di` take dictionaries (a trait bound of its callee record that the models pass as a
leading argument)?  Such an item is a value only applied to them: the call translation builds that (`stdFnValue`). -/
def stdTakesDicts (t : TCtx) (di : DefInfo) : Bool :=
  match t.w.calleeRec.get? di.path with
  | none => false
  | some l =>
    match (t.w.crates[l.crate]?).bind fun cv => (cv.callees[l.idx]?).map fun r => (cv, r) with
    | some (cv, r) => r.generics.preds.any fun p => match p with
      | .trait 0 tr _ => ((cv.def? tr).map (·.path)).any fun tp => (dictMethod? tp).isSome
      | _ => false
    | none => false

/-- A fn item as a value: its definition applied to its type arguments. -/
def fnItemValue (x : BCtx) (d : Nat) (args : List GArg) : Tr B := do
  let di ← (x.t.cv.def? d).elim (refuse "type:unbound") pure
  match di.cls with
  | 0 | 1 =>
    let ts ← gargsTr x.t 64 args
    pure (B.ref (defName di) ts)
  | 2 =>
    -- a standard-library function as a value: its model, at its type arguments (its type is from the callee record)
    if (heapOp? di.display).isSome || !x.t.w.calleeRec.contains di.path then refuse "const:fn-item-std-value" di.path else
    -- its dictionaries are made where the call's types are known (`stdFnValue`); anywhere else it is refused
    if stdTakesDicts x.t di then refuse "const:fn-item-std-value" (di.path ++ ": takes dictionaries") else
    -- a model with more parameters than the item's signature takes dictionaries first (a trait item, `Into::into`)
    let sigIns? : Option Nat := (x.t.w.calleeRec.get? di.path).bind fun l =>
      ((x.t.w.crates[l.crate]?).bind fun cv => cv.callees[l.idx]?).bind fun r => r.sig.map (·.tys.length - 1)
    let modelIns : Option Nat := (x.t.w.models.get? (defName di)).map fun ms => (uncurryTy ms.ty).1.length
    let extra : Bool := match sigIns?, modelIns with | some a, some b => decide (b > a) | _, _ => false
    if extra then
      refuse "const:fn-item-std-value" (di.path ++ ": takes dictionaries") else
    let ts ← gargsTr x.t 64 args
    -- a model of no arguments is its value (`Vec::new`); as a function it takes one `unit`
    match x.t.w.models.get? (defName di) with
    | some ms =>
      match ms.ty with
      | .arrow _ _ _ => pure (B.ref (defName di) ts)
      | t => pure (B.fnNamed 3000240 Noema.Ty.unit (Noema.Ty.subst ts t) (B.ref (defName di) ts))
    | none => pure (B.ref (defName di) ts)
  | _ => refuse "call:foreign" di.path

def constTr (x : BCtx) : Constant → Tr B
  | .value t v => do
    match v with
    | .scalarInt _ bits => do pure (B.lit (← scalarLit x t bits))
    | .zeroSized =>
      match x.ty? t with
      | some (.tuple []) => pure (B.lit (.lit .unit))
      | some (.adt d a) => do
        let di ← (x.t.cv.def? d).elim (refuse "type:unbound") pure
        let targs ← gargsTr x.t 64 a
        let sargs ← slotArgsTr x.t 64 d a di.path
        pure (B.con (defName di) (targs ++ sargs) 0 [])
      | some (.fnItem d a) => fnItemValue x d a
      | some (.array e _) => do pure (B.prim (.arrEmpty (← x.tyOf e)) [])
      | _ => refuse "const:zero-sized-type"
    | .slice a len =>
      match x.ty? t with
      | some (.ref _ e) =>
        match x.ty? e, bytesOfAlloc x a len with
        | some .str, some bs =>
          match String.fromUTF8? bs with
          | some s => pure (B.lit (.lit (.str s)))
          | none => refuse "const:invalid-utf8"
        | some (.slice e'), some bs =>
          match x.ty? e' with
          | some (.uint k) =>
            if k.val == 1 then pure (arrayOf .u8 (bs.toList.map fun b => B.lit (.lit (.u8 b))))
            else refuse "const:slice-type"
          | _ => refuse "const:slice-type"
        | _, _ => refuse "const:slice-type"
      | _ => refuse "const:slice-type"
    | .scalarPtr a off =>
      -- a byte string literal `b"..."`: a reference to an array of bytes held in the allocation
      match x.ty? t with
      | some (.ref false e) =>
        match x.ty? e with
        | some (.array el _) =>
          match x.ty? el, x.t.cv.allocs[a]? with
          | some (.uint k), some (.memory _ _ bs _ _) =>
            if k.val == 1 then
              pure (arrayOf .u8 ((bs.extract off bs.size).toList.map fun b => B.lit (.lit (.u8 b))))
            else refuse "const:pointer" (showTy x.t 8 t)
          | _, _ => refuse "const:pointer" (showTy x.t 8 t)
        | _ => refuse "const:pointer" (showTy x.t 8 t)
      | _ => refuse "const:pointer" (showTy x.t 8 t)
    | .indirect _ _ => refuse "const:indirect"
  | .unevaluated _ d args promoted => do
    let di ← (x.t.cv.def? d).elim (refuse "type:unbound") pure
    match di.cls with
    | 4 => refuse "call:foreign" di.path
    | _ =>
      let ts ← gargsTr x.t 64 args
      match promoted with
      | none => pure (B.ref (defName di) ts)
      | some i =>
        -- a promoted constant of the body of `d`: the nullary definition of its promoted body
        if !x.t.w.promotedAt.contains (di.path ++ "#" ++ toString i) then refuse "const:promoted" "no promoted body" else
        pure (B.ref (defName di ++ "::{promoted#" ++ toString i ++ "}") ts)
  | .typeLevel t c =>
    match x.t.cv.consts[c]? with
    | some (.value _ (.leaf _ bits)) => do pure (B.lit (← scalarLit x t bits))
    | some (.param _ _) => refuse "const:generic-param"
    | _ => refuse "const:unevaluated-type"

/-- NMRX records which check an operand asks for, but its header records a
setting only for overflow checks. A missing setting cannot be inferred from
that bit. Use the same refusals when the caller asks for the operand type first. -/
private def runtimeCheck (cv : CV) : Fin 3 → Tr Bool
  | 0 => refuse "rvalue:ub-checks-unrecorded" "RuntimeChecks::UbChecks"
  | 1 => refuse "rvalue:contract-checks-unrecorded" "RuntimeChecks::ContractChecks"
  | 2 => pure cv.overflow

def opTr (x : BCtx) : Operand → Tr B
  | .copy p | .move p => readPlace x p
  | .const c => constTr x c
  | .runtimeCheck k => do pure (B.lit (.lit (.bool (← runtimeCheck x.t.cv k))))

def constTyIx : Constant → Nat
  | .value t _ => t
  | .unevaluated t _ _ _ => t
  | .typeLevel t _ => t

def opTy (x : BCtx) : Operand → Tr Nat
  | .copy p | .move p => placeTy x p
  | .const c => pure (constTyIx c)
  | .runtimeCheck k => do
    let _ ← runtimeCheck x.t.cv k
    let some i := x.t.cv.tys.findIdx? (fun | .bool => true | _ => false)
      | refuse "type:unbound" "runtime check operand needs a bool type index"
    pure i

/-! ## Rvalues -/

def numCmp (op : Nat) : Option NumCmp :=
  match op with
  | 18 => some .eq | 19 => some .lt | 20 => some .le | 21 => some .ne | 22 => some .ge | 23 => some .gt
  | _ => none

def binTr (x : BCtx) (op : Nat) (a b : Operand) : Tr B := do
  let ta ← opTy x a
  let tb ← opTy x b
  let ea ← opTr x a
  let eb ← opTr x b
  match x.ty? ta with
  | some .bool =>
    match op with
    | 11 => pure (B.lift1 (fun e => .prim .boolNot [e]) (B.lift2 (fun p q => .prim .boolEq [p, q]) ea eb))
    | 12 => pure (B.prim .boolAnd [ea, eb])
    | 13 => pure (B.prim .boolOr [ea, eb])
    | 18 => pure (B.prim .boolEq [ea, eb])
    | 21 => pure (B.lift1 (fun e => .prim .boolNot [e]) (B.prim .boolEq [ea, eb]))
    | _ =>
      -- ordering of `false < true`
      let toI := fun (e : Expr) => Expr.ite e (.lit (.u8 1)) (.lit (.u8 0))
      match numCmp op with
      | some c => pure (B.lift2 (fun p q => IntRules.cmp c .u8 (toI p) (toI q)) ea eb)
      | none => refuse "rvalue:binary-type" "bool operator"
  | some .char =>
    match numCmp op with
    | some c => pure (B.prim (.charCmp c) [ea, eb])
    | none =>
      if op == 24 then
        pure (B.lift2 (fun p q => IntRules.ordering (.prim (.charCmp .lt) [p, q]) (.prim (.charCmp .eq) [p, q])) ea eb)
      else refuse "rvalue:binary-type" "char operator"
  | some (.float k) =>
    let w : Option FloatWidth := match k.val with | 1 => some .f32 | 2 => some .f64 | _ => none
    match w with
    | none => refuse "type:f16-f128"
    | some w =>
      match op with
      | 0 => pure (B.prim (.fBin .add w) [ea, eb])
      | 3 => pure (B.prim (.fBin .sub w) [ea, eb])
      | 6 => pure (B.prim (.fBin .mul w) [ea, eb])
      | 9 => pure (B.prim (.fBin .div w) [ea, eb])
      | 10 => refuse "rvalue:float-rem"
      | _ =>
        match numCmp op with
        | some c => pure (B.prim (.fCmp c w) [ea, eb])
        | none => refuse "rvalue:binary-type" "float operator"
  | some t =>
    match intWidth? t with
    | none =>
      match t with
      | .rawPtr _ _ | .fnPtr _ _ _ _ | .ref _ _ => refuse "rvalue:ptr-compare"
      | _ => refuse "rvalue:binary-type"
    | some w =>
      let srcW := (x.ty? tb).bind intWidth?
      match op with
      | 0 => pure (B.lift2 (IntRules.wrapping .add w) ea eb)
      | 3 => pure (B.lift2 (IntRules.wrapping .sub w) ea eb)
      | 6 => pure (B.lift2 (IntRules.wrapping .mul w) ea eb)
      | 1 => pure (B.lift2 (IntRules.unchecked .add w) ea eb)
      | 4 => pure (B.lift2 (IntRules.unchecked .sub w) ea eb)
      | 7 => pure (B.lift2 (IntRules.unchecked .mul w) ea eb)
      | 2 => pure (B.lift2 (IntRules.withOverflow .add w) ea eb)
      | 5 => pure (B.lift2 (IntRules.withOverflow .sub w) ea eb)
      | 8 => pure (B.lift2 (IntRules.withOverflow .mul w) ea eb)
      | 9 => pure (B.lift2 (IntRules.bin .div w) ea eb)
      | 10 => pure (B.lift2 (IntRules.bin .rem w) ea eb)
      | 11 => pure (B.lift2 (IntRules.bin .xor w) ea eb)
      | 12 => pure (B.lift2 (IntRules.bin .and w) ea eb)
      | 13 => pure (B.lift2 (IntRules.bin .or w) ea eb)
      | 14 | 16 | 15 | 17 =>
        match srcW with
        | none => refuse "rvalue:binary-type" "shift amount type"
        | some s =>
          let o : IntOp := if op == 14 || op == 15 then .shl else .shr
          if op == 14 || op == 16 then pure (B.lift2 (IntRules.shift o w s) ea eb)
          else pure (B.lift2 (IntRules.shiftUnchecked o w s) ea eb)
      | 24 =>
        pure (B.lift2 (fun p q => IntRules.ordering (IntRules.cmp .lt w p q) (IntRules.cmp .eq w p q)) ea eb)
      | 25 => refuse "rvalue:offset"
      | _ =>
        match numCmp op with
        | some c => pure (B.lift2 (IntRules.cmp c w) ea eb)
        | none => refuse "rvalue:binary-type" s!"operator {op}"
  | none => refuse "type:unbound"

def unTr (x : BCtx) (op : Nat) (a : Operand) : Tr B := do
  let ta ← opTy x a
  let ea ← opTr x a
  match op with
  | 2 =>
    -- pointer metadata of a reference to a slice or `str`: its length
    match x.ty? ta with
    | some (.ref _ e) | some (.rawPtr _ e) =>
      match x.ty? e with
      | some (.slice et) => do
        let elem ← x.tyOf et
        pure (B.lift1 (fun l => .prim (.iOfInt .u64) [l]) (B.prim (.arrLen elem) [ea]))
      | some .str => pure (B.lift1 (fun l => .prim (.iOfInt .u64) [l]) (B.prim .strByteLen [ea]))
      | _ => refuse "rvalue:ptr-metadata"
    | _ => refuse "rvalue:ptr-metadata"
  | _ =>
    match x.ty? ta with
    | some .bool => if op == 0 then pure (B.prim .boolNot [ea]) else refuse "rvalue:unary-type"
    | some (.float k) =>
      let w : Option FloatWidth := match k.val with | 1 => some .f32 | 2 => some .f64 | _ => none
      match w with
      | some w => if op == 1 then pure (B.prim (.fUn .neg w) [ea]) else refuse "rvalue:unary-type"
      | none => refuse "type:f16-f128"
    | some t =>
      match intWidth? t with
      | some w => pure (B.prim (.iUn (if op == 0 then .not else .neg) w) [ea])
      | none => refuse "rvalue:unary-type"
    | none => refuse "type:unbound"

def floatW? : Option RustMir.Ty → Option FloatWidth
  | some (.float k) => match k.val with | 1 => some .f32 | 2 => some .f64 | _ => none
  | _ => none

/-- A pure function `e` of kernel type `pt` as the heap-threading function of type `ht` (the same arguments, then the
heap; the same results, then the heap). -/
def heapWrap (e : B) (pt ht : NTy) : B :=
  let (ins, pout) := uncurryTy pt
  let (hins, hout) := uncurryTy ht
  let names := (List.range ins.length).map (· + 3000251)
  let hN := 3000250
  let call := B.appN e (names.map B.var)
  let body : B := match hout with
    | .adt n targs =>
      if n == tupleName 2 && (targs.head?.map (·.fmt)) == some pout.fmt then B.con n targs 0 [call, B.var hN]
      else B.caseF call [(targs.length - 1, fun ns => B.con n targs 0 (ns.map B.var ++ [B.var hN]))]
    | _ => B.con (tupleName 2) [pout, heapTy] 0 [call, B.var hN]
  let rec lam : List (Nat × NTy) → B
    | [] => body
    | (n, t) :: rest => B.fnNamed n t (rest.foldr (fun (_, a) acc => .arrow a [] acc) hout) (lam rest)
  lam ((names ++ [hN]).zip hins)

def castTr (x : BCtx) (k : CastKind) (o : Operand) (target : Nat) : Tr B := do
  let ts ← opTy x o
  let e ← opTr x o
  let src := x.ty? ts
  let dst := x.ty? target
  match k with
  | .intToInt =>
    match src, dst with
    | some .bool, some d =>
      match intWidth? d with
      | some w => pure (B.lift1 (IntRules.boolToInt w) e)
      | none => refuse "rvalue:cast-type"
    | some .char, some d =>
      match intWidth? d with
      | some w => pure (B.lift1 (IntRules.charToInt w) e)
      | none => refuse "rvalue:cast-type"
    | some s, some .char =>
      if intWidth? s == some .u8 then pure (B.lift1 IntRules.u8ToChar e) else refuse "rvalue:cast-type"
    | some s, some d =>
      match intWidth? s, intWidth? d with
      | some a, some b => pure (B.lift1 (IntRules.intToInt a b) e)
      | _, _ => refuse "rvalue:cast-type"
    | _, _ => refuse "rvalue:cast-type"
  | .floatToInt =>
    match floatW? src, dst.bind intWidth? with
    | some a, some b => pure (B.lift1 (IntRules.floatToInt a b) e)
    | _, _ => refuse "rvalue:cast-type"
  | .floatToFloat =>
    match floatW? src, floatW? dst with
    | some .f32, some .f64 => pure (B.prim .fExt [e])
    | some .f64, some .f32 => pure (B.prim .fTrunc [e])
    | some .f32, some .f32 | some .f64, some .f64 => pure e
    | _, _ => refuse "rvalue:cast-type"
  | .intToFloat =>
    match src.bind intWidth?, floatW? dst with
    | some a, some b => pure (B.lift1 (IntRules.intToFloat a b) e)
    | _, _ => refuse "rvalue:cast-type"
  | .ptrCoercion c _ =>
    -- a function pointer of a type that threads the heap (`World.heapPtrs`) holds a function that threads it: a pure
    -- function stored in one is wrapped to take the heap and give it back unchanged
    let heapFn := match src with
      | some (.fnItem d _) => ((x.t.cv.def? d).map fun di => x.t.w.heapBodies.contains di.path).getD false
      | some (.closure cd _) => closureHeap x.t cd
      | _ => false
    let heapPtr? : Option (NTy × NTy) := match dst with
      | some (.fnPtr _ false _ tys) =>
        match sigTr x.t 64 tys with
        | .ok pt => if x.t.w.heapPtrs.contains pt.fmt then (sigTrOut x.t 64 tys [] true).toOption.map (pt, ·) else none
        | .error _ => none
      | _ => none
    if c.val ≤ 2 && heapFn && heapPtr?.isNone then refuse "rvalue:heap-fn-pointer" else
    -- a function that performs host effects stored in a pointer (WG-6519): pointer types carry none
    let effFn := match src with
      | some (.fnItem d _) => ((x.t.cv.def? d).map fun di => !(x.t.w.effs.getD di.path []).isEmpty).getD false
      | some (.closure cd _) => !(closureEffs x.t cd).isEmpty
      | _ => false
    if c.val ≤ 2 && effFn then refuse "rvalue:effect-fn-pointer" else
    if c.val ≤ 2 && !heapFn then
      if let some (pt, ht) := heapPtr? then return heapWrap e pt ht
    match c.val with
    | 0 | 1 | 2 => pure e
    | 3 => refuse "rvalue:cast-mut-to-const"
    | 4 => refuse "rvalue:cast-array-to-pointer"
    | _ =>
      -- unsize: `&[T; N]` to `&[T]` keeps the array value; a `dyn` target is the constructor of its source type
      match pointee? x.t ts, pointee? x.t target with
      | some sp, some dp =>
        match x.ty? sp, x.ty? dp with
        | some (.array _ _), some (.slice _) => pure e
        | some (.dyn _), some (.dyn _) =>
          -- the same trait object with another lifetime bound: the value itself
          if showTy x.t 8 sp == showTy x.t 8 dp then pure e else refuse "rvalue:cast-unsize-dyn" "trait upcasting"
        | some srcT, some (.dyn _) =>
          if (dynFnSig? x.t dp).isSome then
            -- a closure (or function) as `dyn Fn`: the value itself
            match srcT with
            | .closure cd ca =>
              if closureKind? x.t cd ca == some 1 then refuse "rvalue:cast-unsize-dyn" "dyn FnMut" else
              if !(closureEffs x.t cd).isEmpty then refuse "rvalue:effect-dyn-fn" else pure e
            | _ => pure e
          else
          let key := showTy x.t 8 dp
          if key == "dyn core::fmt::Debug<>" || key == "dyn core::fmt::Display<>" then
            -- a formatting trait object is the thunk of its `fmt` (`NAMING.md`): the source's `fmt` applied to the value
            if x.t.w.models.isEmpty then refuse "rvalue:cast-unsize-dyn" "formatting trait object without the models" else
            let st ← tyTr x.t 64 sp
            let tr := if key == "dyn core::fmt::Debug<>" then "core::fmt::Debug" else "core::fmt::Display"
            let d ← dictFor x.t tr (.arrow st [] fmtThunkTy)
            pure (B.app d e)
          else
          let isMut := match src with | some (.ref true _) => true | _ => false
          if isMut then refuse "rvalue:cast-unsize-dyn" "a mutable reference to a trait object" else
          if !tyClosed x.t 16 sp then refuse "rvalue:cast-unsize-dyn" "the source type is generic" else
          if !freeTy x.t 64 sp then refuse "rvalue:cast-unsize-dyn" "the source type has unsupported interior mutability" else
          match dynCtor? x.t key sp with
          | some i => pure (B.con (dynName key) [] i [e])
          | none => refuse "rvalue:cast-unsize-dyn" ("the source type is not among those of its trait object: " ++ showTy x.t 8 sp ++ " in " ++ key)
        | _, _ => refuse "rvalue:cast-unsize-dyn" "unsize of an unsupported shape"
      | _, _ => refuse "rvalue:cast-unsize-dyn" "unsize of an unsupported shape"
  | .subtype => pure e
  | .transmute =>
    let intoBox : Option Place := match o, dst with
      | .copy m, some (.rawPtr _ _) | .move m, some (.rawPtr _ _) => some m
      | _, _ => none
    match intoBox with
    | some m => if boxInternal x m then pure (B.lit (.lit .unit)) else refuse "rvalue:cast-transmute"
    | none =>
    match src, dst with
    | some s, some d =>
      match intWidth? s, intWidth? d, floatW? src, floatW? dst with
      | some a, some b, _, _ =>
        if a.bits == b.bits then pure (B.lift1 (IntRules.intToInt a b) e) else refuse "rvalue:cast-transmute"
      | _, some b, some w, _ =>
        if w.bitsW.bits == b.bits then pure (B.lift1 (fun a => IntRules.intToInt w.bitsW b (.prim (.fToBits w) [a])) e)
        else refuse "rvalue:cast-transmute"
      | some a, _, _, some w =>
        if a.bits == w.bitsW.bits then pure (B.lift1 (fun v => .prim (.fOfBits w) [IntRules.intToInt a w.bitsW v]) e)
        else refuse "rvalue:cast-transmute"
      | _, _, _, _ => refuse "rvalue:cast-transmute"
    | _, _ => refuse "rvalue:cast-transmute"
  | .ptrToPtr => refuse "rvalue:cast-ptr-to-ptr"
  | .fnPtrToPtr => refuse "rvalue:cast-fn-ptr-to-ptr"
  | .exposeProvenance | .withExposedProvenance => refuse "rvalue:cast-expose-provenance"

/-- The discriminant of every variant, in order: explicit where given, else the previous one plus one. -/
def discrList (sh : AdtShape) : List Int :=
  (sh.variants.toList.foldl (fun (acc : List Int × Int) (v : Nat × Option Int) =>
    let d := v.2.getD acc.2
    (acc.1 ++ [d], d + 1)) ([], 0)).1

def rvTr (x : BCtx) (destTy : Nat) : Rvalue → Tr B
  | .use o => opTr x o
  | .repeat_ o len => do
    let ty ← opTy x o
    let elem ← x.tyOf ty
    let e ← opTr x o
    match x.t.cv.consts[len]? with
    | some (.value _ (.leaf _ n)) =>
      pure (B.prim (.arrMake elem) [B.lit (.lit (.int n)), e])
    | _ => refuse "rvalue:repeat-length"
  | .ref _ p => do
    let ty ← placeTy x p
    if freeTy x.t 64 ty then readPlace x p else refuse "rvalue:borrow-interior-mutable"
  | .threadLocalRef _ => refuse "rvalue:thread-local"
  | .rawPtr _ p => do
    let ty ← placeTy x p
    match x.ty? ty with
    | some (.slice _) | some .str => readPlace x p
    | _ => refuse "rvalue:raw-pointer"
  | .cast k o t => castTr x k o t
  | .binary op a b => binTr x op.val a b
  | .unary op a => unTr x op.val a
  | .discriminant p => do
    let ty ← placeTy x p
    let e ← readPlace x p
    let w ← (x.ty? destTy).bind intWidth? |>.elim (refuse "rvalue:discriminant-shape" "destination type") pure
    match x.ty? ty with
    | some (.adt d _) =>
      let di ← (x.t.cv.def? d).elim (refuse "type:unbound") pure
      match adtShape? x.t di with
      | none => refuse "type:std-adt-shape" (di.path ++ " (discriminant)")
      | some sh =>
        if !sh.isEnum then pure (B.lit (IntRules.lit w 0))
        else
          let ds := discrList sh
          let alts := (sh.variants.toList.zip ds).map fun (v, d) =>
            (v.1, fun (_ : List Nat) => B.lit (.lit (w.lit (w.wrap d))))
          pure (B.caseF e alts)
    | some (.tuple _) | some (.closure _ _) => pure (B.lit (IntRules.lit w 0))
    | _ => refuse "rvalue:discriminant-shape"
  | .aggregate k ops => do
    let es ← ops.mapM (opTr x)
    let anyMut ← ops.anyM fun o => do pure (isMutRef x.t (← opTy x o))
    if anyMut && !carriesTy x.t destTy then refuse "place:mut-reference-alias" "a reference stored in a value" else
    match k with
    | .array et => do
      let elem ← x.tyOf et
      pure (arrayOf elem es)
    | .tuple =>
      match es with
      | [] => pure (B.lit (.lit .unit))
      | _ => do
        -- the element types are the types of the operands
        let tys ← ops.mapM (fun o => do valTyIx x.t 64 (← opTy x o))
        pure (B.con (tupleName es.length) tys 0 es)
    | .adt d variant args active => do
      if active.isSome then refuse "rvalue:union" else
      let di ← (x.t.cv.def? d).elim (refuse "type:unbound") pure
      if di.cls == 4 then refuse "type:foreign" di.path else
      let targs ← gargsTr x.t 64 args
      let sargs ← slotArgsTr x.t 64 d args di.path
      pure (B.con (defName di) (targs ++ sargs) variant es)
    | .closure d args => do
      let di ← (x.t.cv.def? d).elim (refuse "type:unbound") pure
      let n := match x.t.w.body.get? di.path with
        | some l => ((x.t.w.crates[l.crate]?).bind fun cv => (cv.bodies[l.idx]?).map
            fun b => b.generics.parentCount + b.generics.params.length)
        | none => none
      match n with
      | none => refuse "rvalue:closure-env" "closure body not found"
      | some n =>
        let ts ← closureTargsTr x.t 64 (args.take n)
        let envTys ← ops.mapM (fun o => do valTyIx x.t 64 (← opTy x o))
        let env : B := match es with
          | [] => B.lit (.lit .unit)
          | _ => B.con (tupleName es.length) envTys 0 es
        if closureKind? x.t d args == some 1 && !closureThr x.t d then pure env else
        pure (B.app (B.ref (defName di) ts) env)
    | .coroutine _ _ | .coroutineClosure _ _ => refuse "rvalue:coroutine"
    | .rawPtr _ _ => refuse "rvalue:raw-pointer"
  | .copyForDeref p => readPlace x p
  | .wrapUnsafeBinder _ _ => refuse "rvalue:unsafe-binder"

end RustTranslate
