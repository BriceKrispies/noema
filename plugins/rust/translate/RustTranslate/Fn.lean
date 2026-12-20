import RustTranslate.Body
import RustTranslate.Cells
/-!
# Statements, terminators and whole bodies (WG-6441)

See `RustTranslate.Body` for the shape of the output.  This module has the liveness analysis that decides each block's
parameters, the rules for the terminators (the call rules included), and the assembly of a body into definitions.
-/
namespace RustTranslate
open RustMir Noema

/-! ## Liveness -/

def placeReads (p : Place) : List Nat :=
  p.loc :: p.projs.filterMap fun | .index l => some l | _ => none

def opReads : Operand → List Nat
  | .copy p | .move p => placeReads p
  | _ => []

def rvReads : Rvalue → List Nat
  | .use o | .repeat_ o _ | .cast _ o _ | .unary _ o | .wrapUnsafeBinder o _ => opReads o
  | .ref _ p | .rawPtr _ p | .discriminant p | .copyForDeref p => placeReads p
  | .binary _ a b => opReads a ++ opReads b
  | .aggregate _ os => os.flatMap opReads
  | .threadLocalRef _ => []

def msgReads : AssertMsg → List Nat
  | .boundsCheck a b | .overflow _ a b | .misalignedPointer a b => opReads a ++ opReads b
  | .overflowNeg a | .divisionByZero a | .remainderByZero a | .invalidEnumConstruction a => opReads a
  | _ => []

def setBit (n i : Nat) : Nat := n ||| (1 <<< i)
def clearBit (n i : Nat) : Nat := if n.testBit i then n - (1 <<< i) else n
def bitsToList (n count : Nat) : List Nat := (List.range count).filter n.testBit

/-- Live set before a statement given the set after it. -/
def stmtLive (wrr : Nat → List Nat) (xr : List Nat → List Nat) (s : StmtKind) (after : Nat) : Nat :=
  match s with
  | .assign p rv =>
    let a := if p.projs.isEmpty then clearBit after p.loc else after
    let wr := if p.projs.isEmpty then [] else placeReads p
    let rs := wr ++ wrr p.loc ++ rvReads rv
    (rs ++ xr rs).foldl setBit a
  | .setDiscriminant p _ => (placeReads p).foldl setBit after
  | .copyNonoverlapping a b c => (opReads a ++ opReads b ++ opReads c).foldl setBit after
  | _ => after

def termSuccs : TermKind → List Nat
  | .goto b => [b]
  | .switchInt _ ts o => ts.map (·.2) ++ [o]
  | .drop _ t _ _ => [t]
  | .call _ _ _ (some t) _ _ _ => [t]
  | .assert _ _ _ t _ => [t]
  | .falseEdge r _ => [r]
  | .falseUnwind r _ => [r]
  | .inlineAsm _ ts _ => ts
  | _ => []

def termLive (wrr : Nat → List Nat) (xr : List Nat → List Nat) (kl : Nat → List Nat) (outs : List Nat) (guards : List Nat)
    (t : TermKind) (after : Nat) : Nat :=
  match t with
  | .drop p _ _ _ => if p.projs.isEmpty && guards.contains p.loc then setBit after p.loc else after
  | .switchInt o _ _ => (opReads o).foldl setBit after
  | .call f args dest _ _ _ _ =>
    let a := if dest.projs.isEmpty then (kl dest.loc).foldl clearBit (clearBit after dest.loc) else after
    let wr := if dest.projs.isEmpty then [] else placeReads dest
    -- the slots the call itself makes are not read before it
    let rs := wr ++ (wrr dest.loc).filter (fun l => !(kl dest.loc).contains l) ++ opReads f ++ args.flatMap opReads ++ (args.flatMap opReads).flatMap wrr
    (rs ++ xr rs).foldl setBit a
  | .assert c _ m _ _ => (opReads c ++ msgReads m).foldl setBit after
  | .return_ => (0 :: outs).foldl setBit after
  | _ => after

/-- Blocks reachable from block 0 along normal edges (unwind edges and imaginary edges are not followed). -/
def reachable (bs : Array RustMir.Block) : Array Bool := Id.run do
  let mut seen : Array Bool := Array.replicate bs.size false
  let mut work : List Nat := [0]
  -- every block is pushed once per edge into it: the worklist empties within one pop per edge, plus the entry
  let edges := bs.foldl (fun n blk => n + (termSuccs blk.term.kind).length) 1
  for _ in [0:edges] do
    match work with
    | [] => break
    | b :: rest =>
      work := rest
      if b < bs.size && !(seen.getD b true) then
        seen := seen.set! b true
        match bs[b]? with
        | some blk => work := termSuccs blk.term.kind ++ work
        | none => pure ()
  return seen

/-- Locals live on entry to each block (a bit set per block), by iteration to the fixed point. -/
def liveIn (wrr : Nat → List Nat) (xr : List Nat → List Nat) (kl : Nat → List Nat) (outs : List Nat) (guards : List Nat) (bs : Array RustMir.Block) : Option (Array Nat) := Id.run do
  let mut live : Array Nat := Array.replicate bs.size 0
  for _ in [0:bs.size + 2] do
    let mut changed := false
    for b in (List.range bs.size).reverse do
      match bs[b]? with
      | none => pure ()
      | some blk =>
        let out := (termSuccs blk.term.kind).foldl (fun a s => a ||| live.getD s 0) 0
        let l0 := termLive wrr xr kl outs guards blk.term.kind out
        let l := blk.stmts.foldr (fun s acc => stmtLive wrr xr s.kind acc) l0
        if l != live.getD b 0 then
          live := live.set! b l
          changed := true
    if !changed then return some live
  return none

/-! ## Rules for terminators -/

def bbName (x : BCtx) (b : Nat) : String := "rust." ++ x.path ++ "::bb" ++ toString b

/-- The type of a local as the translated code holds it: a closure body's environment is the tuple of the captures. -/
def localTy (x : BCtx) (l : Nat) : Tr NTy := do
  if x.hLoc == some l then pure heapTy else
  if x.pseudoBase > 0 && l ≥ x.pseudoBase then
    match x.slots[l - x.pseudoBase]? with
    | some sl =>
      if sl.kind == 0 then pure .u64 else do
        let sv ← (x.locals[sl.dest]?).elim (refuse "item:local-type") pure
        let tv ← (x.locals[sl.tgt.loc]?).elim (refuse "item:local-type") pure
        pure (.arrow (← valTyIx x.t 64 sv.ty) [] (← valTyIx x.t 64 tv.ty))
    | none => pure .u64
  else
  let lc ← (x.locals[l]?).elim (refuse "item:local-type" s!"local {l}") pure
  if x.isClosure && l == 1 then
    let rec strip : Nat → Nat → Option Nat
      | 0, t => some t
      | n + 1, t => match x.ty? t with | some (.ref _ e) => strip n e | _ => some t
    match (strip 2 lc.ty).bind x.ty? with
    | some (.closure _ a) =>
      upvarsTr x.t 64 a
    | _ => refuse "item:closure-kind"
  else valTyIx x.t 64 lc.ty

/-- The continuation of a body translated as a thread computation. -/
def kVar : Nat := 2000010
/-- A step of a thread: `ThStep f`. -/
def thStep (f : B) : B := B.con thrName [heapTy, .unit] 1 [f]
/-- A step that moves: the rest of the thread `t` and the heap `h`. -/
def stepSome (t h : B) : B :=
  B.con "rust.std.core::option::Option" [NTy.tuple [thrTy, heapTy]] 1 [B.con (tupleName 2) [thrTy, heapTy] 0 [t, h]]
/-- A step that is blocked. -/
def stepNone : B := B.con "rust.std.core::option::Option" [NTy.tuple [thrTy, heapTy]] 0 []

/-- The block `b` applied to its live locals (in a thread computation: still to be given the continuation). -/
def jumpRaw (x : BCtx) (live : Array Nat) (b : Nat) : Tr B := do
  let ls := bitsToList (live.getD b 0) (x.locals.size + (if x.hLoc.isSome then 1 else 0) + x.slots.size)
  let tys ← ls.mapM (localTy x)
  let arg : B :=
    match ls with
    | [] => B.lit (.lit .unit)
    | [l] => B.var l
    | _ => B.con (tupleName ls.length) tys 0 (ls.map B.var)
  pure (B.app (B.ref (bbName x b) (tvarsOf x.nTparams)) arg)

/-- Go to block `b`.  In a thread computation the step ends there: the rest of the thread is the block, with the
heap as it is now. -/
def jump (x : BCtx) (live : Array Nat) (b : Nat) : Tr B := do
  let j ← jumpRaw x live b
  match x.thr, x.hLoc with
  | true, some hl => pure (stepSome (B.app j (B.var kVar)) (B.var hl))
  | _, _ => pure j

def assertText : AssertMsg → String
  | .boundsCheck _ _ => "index out of bounds"
  | .overflow op _ _ =>
    "attempt to " ++ (match op.val with
      | 0 => "add" | 1 => "subtract" | 2 => "multiply" | 3 => "divide" | 4 => "calculate the remainder"
      | 5 => "shift left" | 6 => "shift right" | _ => "compute") ++ " with overflow"
  | .overflowNeg _ => "attempt to negate with overflow"
  | .divisionByZero _ => "attempt to divide by zero"
  | .remainderByZero _ => "attempt to calculate the remainder with a divisor of zero"
  | .resumedAfterReturn => "coroutine resumed after completion"
  | .resumedAfterPanic => "coroutine resumed after panicking"
  | .resumedAfterDrop => "coroutine resumed after being dropped"
  | .misalignedPointer _ _ => "misaligned pointer dereference"
  | .nullPointerDereference => "null pointer dereference"
  | .invalidEnumConstruction _ => "trying to construct an enum from an invalid value"

/-- A type that runs user code when dropped (`Drop` impls) somewhere in its structure. -/
def needsDrop (x : BCtx) : Nat → Nat → Bool
  | 0, _ => false
  | fuel + 1, ty =>
    let args := fun (l : List GArg) => l.any fun a => match a with | .ty t => needsDrop x fuel t | _ => false
    match x.ty? ty with
    | some (.adt d a) =>
      match x.t.cv.def? d with
      | some di =>
        (x.t.w.dropAdts.contains di.path) || args a ||
        ((di.cls == 0 || di.cls == 1) &&
          match x.t.w.adt.get? di.path with
          | some l =>
            match (x.t.w.crates[l.crate]?).bind (fun cv => (cv.adts[l.idx]?).map (fun ad => (cv, ad))) with
            | some (cv, ad) =>
              ad.variants.any fun v => v.fields.any fun f => needsDrop { x with t := { x.t with cv := cv } } fuel f.ty
            | none => false
          | none => false)
      | none => false
    | some (.tuple ts) => ts.any (needsDrop x fuel)
    | some (.array e _) | some (.slice e) => needsDrop x fuel e
    | some (.closure _ a) => args a
    | _ => false

def switchTest (x : BCtx) (ty : Nat) (n : Nat) (v : Nat) : Tr B :=
  match x.ty? ty with
  | some .bool => pure (B.prim .boolEq [B.var n, B.lit (.lit (.bool (v != 0)))])
  | some .char =>
    if h : v.isValidChar then pure (B.prim (.charCmp .eq) [B.var n, B.lit (.lit (.char (Char.ofNatAux v h)))])
    else refuse "const:bad-char"
  | some t =>
    match intWidth? t with
    | some w => pure (B.prim (.iCmp .eq w) [B.var n, B.lit (IntRules.lit w v)])
    | none => refuse "term:switch-type"
  | none => refuse "type:unbound"

/-- The arguments of a call, as a curried application (a call with no arguments applies to `unit`). -/
def applyArgs (f : B) (args : List B) : B :=
  match args with
  | [] => B.app f (B.lit (.lit .unit))
  | _ => B.appN f args



/-! ## Mutable borrows as aliases of places -/

/-- The projections of the place that a getter `fn f(&mut self) -> &mut T` returns, found from its body: the body returns
a borrow of `(*self).a.b` (through reborrow temporaries).  Only getters of the same crate (the field types are indices
into that crate's table) whose parameter and result types are closed: lifetime parameters (`impl<'a> Checker<'a>`) are
allowed, type and const parameters are not. -/
def getterProjs? (x : BCtx) (path : String) : Option (List Proj) := do
  let l ← x.t.w.body.get? path
  let cv ← x.t.w.crates[l.crate]?
  guard (cv.name == x.t.cv.name)
  let b ← cv.bodies[l.idx]?
  guard (b.argCount ≥ 1 && b.generics.params.all fun p => match p.kind with | .lifetime => true | _ => false)
  let c : TCtx := { x.t with cv }
  -- An ordinary identity function has the same copy from local 1 to local 0.
  -- Only mutable references can justify substituting a place of the receiver.
  let result ← b.locals[0]?
  let receiver ← b.locals[1]?
  guard (isMutRef c result.ty && isMutRef c receiver.ty)
  guard ((b.locals.take (b.argCount + 1)).all fun l => tyClosed c 16 l.ty)
  let mut assigns : List (Nat × Rvalue) := []
  let mut other : List Nat := []
  for blk in b.blocks do
    for st in blk.stmts do
      match st.kind with
      | .assign p rv => if p.projs.isEmpty then assigns := (p.loc, rv) :: assigns else other := p.loc :: other
      | _ => pure ()
    match blk.term.kind with
    | .call _ _ dest _ _ _ _ => other := dest.loc :: other
    | _ => pure ()
  let single := fun (loc : Nat) =>
    if other.contains loc then none
    else match assigns.filter (·.1 == loc) with
      | [(_, rv)] => some rv
      | _ => none
  -- fields, and a dereference of a field that is itself a `&mut` (`&mut *self.arena`): the value holds the referent
  let mutField := fun (t : Nat) => match c.cv.tys[t]? with | some (.ref true _) => true | _ => false
  let rec fieldsOk : List Proj → Bool
    | [] => true
    | .field _ t :: .deref :: r => mutField t && fieldsOk r
    | .field _ _ :: r => fieldsOk r
    | _ => false
  let rec go : Nat → Nat → Option (List Proj)
    | 0, _ => none
    | fuel + 1, loc => do
      match ← single loc with
      | .use (.copy m) | .use (.move m) =>
        if m.projs.isEmpty then
          if m.loc == 1 then some [.deref] else go fuel m.loc
        else
          -- a copy of a `&mut` field of `self` (`self.arena`): the place that field borrows
          guard (m.loc == 1)
          let rest ← match m.projs with | .deref :: r => some r | _ => none
          guard ((match rest.getLast? with | some (.field _ t) => mutField t | _ => false) == true)
          guard (fieldsOk (rest ++ [.deref]))
          some (.deref :: rest ++ [.deref])
      | .ref bk q =>
        guard (bk.val ≥ 3)
        let rest ← match q.projs with | .deref :: r => some r | _ => none
        guard (fieldsOk rest)
        if q.loc == 1 then some (.deref :: rest)
        else do
          let base ← go fuel q.loc
          some (base ++ rest)
      | _ => none
  go 8 0

/-- The place that the `&mut` returned by a call aliases, for the callees whose result is a projection of an argument:
`Vec::deref_mut` is the vector, `index_mut` with a scalar index is that element, a non-generic getter returns the field
it borrows.  The returned reference then is the place, and a write through it writes the place. -/
def aliasHome? (x : BCtx) (res : Resolution) (args : List Operand) : Option Place :=
  match res with
  | .item d _ =>
    match x.t.cv.def? d, args with
    | some di, [.move t] | some di, [.copy t] =>
      if !t.projs.isEmpty then none
      else if di.path == "alloc::vec::{impl#10}::deref_mut" || di.path == "generic_array::{impl#10}::deref_mut" then some ⟨t.loc, [.deref]⟩
      else (getterProjs? x di.path).map fun ps => ⟨t.loc, ps⟩
    | some di, [.move t, .move i] | some di, [.move t, .copy i] | some di, [.copy t, .move i] | some di, [.copy t, .copy i] =>
      if !t.projs.isEmpty || !i.projs.isEmpty then none
      else if di.path == "alloc::vec::{impl#15}::index_mut" || di.path == "core::array::{impl#16}::index_mut" then
        match (x.locals[i.loc]?).bind (fun l => x.ty? l.ty) with
        | some (.uint _) => some ⟨t.loc, [.deref, .index i.loc]⟩
        | _ => none
      else none
    | _, _ => none
  | _ => none

/-- The iterator of an `Option<&mut T>` (`get_mut(i).into_iter().for_each(|r| ..)`): `into_iter` returns the pair
`(iterator, back)` of an in-place iterator of at most one element, and `for_each` over it takes its closure in-out and
gives the final iterator back, as `slice::iter_mut` does (`NAMING.md`, "Returned `&mut`").  The call then names the
helper models `rust.std.h.iter_mut.option_into_iter` and `rust.std.h.iter_mut.for_each`.  `zip` of an `IterMut` with an
iterator or a vector is `rust.std.h.iter_mut.zip` / `zip_vec`: an in-place iterator of the pairs with its `back`. -/
def iterMutRetarget? (x : BCtx) (di : DefInfo) (args : List Operand) : Option DefInfo := do
  guard (di.cls == 2)
  let o ← args.head?
  let ty ← (opTy x o).toOption
  let mutArg := fun (d : Nat) (a : List GArg) (p : String) =>
    ((x.t.cv.def? d).any (·.path == p)) && (match a.head? with
      | some (.ty t) => (match x.ty? t with | some (.ref true _) => true | _ => false)
      | _ => false)
  let isIterMut := fun (o : Operand) => match opTy x o >>= valTyIx x.t 64 with
    | .ok (.adt "rust.std.core::slice::iter::IterMut" _) => true
    | _ => false
  let to := fun (n : String) => some { di with path := "h.iter_mut." ++ n, display := "rust.std.h.iter_mut." ++ n }
  match x.ty? ty with
  | some (.adt d a) =>
    if di.display == "<std::option::Option<T> as std::iter::IntoIterator>::into_iter" && mutArg d a "core::option::Option" then
      to "option_into_iter"
    else if di.display == "std::iter::Iterator::for_each" && isIterMut o then to "for_each"
    else if di.display == "std::iter::Iterator::zip" && isIterMut o then
      match (args[1]?).map (fun o1 => opTy x o1 >>= valTyIx x.t 64) with
      | some (.ok (.adt "rust.std.h.Iter" _)) => to "zip"
      | some (.ok (.array _)) => to "zip_vec"
      | _ => none
    else none
  | _ => none

/-- For a non-generic function of this crate whose result is a struct built from `&mut` parameters (`Cursor { total, .. }`
with `total: &mut u32`): per such field its variant, position, type and the parameter (0-based) it holds.  The caller
then knows which borrowed places the returned value holds, as for a struct it builds itself. -/
def calleeFieldParams? (x : BCtx) (path : String) : Option (List (Option Nat × Nat × Nat × Nat)) := do
  let l ← x.t.w.body.get? path
  let cv ← x.t.w.crates[l.crate]?
  guard (cv.name == x.t.cv.name)
  let b ← cv.bodies[l.idx]?
  -- the parameter each local is a move, copy or reborrow of
  let mut par : Array (Option Nat) := Array.replicate b.locals.length none
  for i in [1:b.argCount + 1] do par := par.set! i (some (i - 1))
  for _ in [0:4] do
    for blk in b.blocks do
      for st in blk.stmts do
        match st.kind with
        | .assign d (.use (.move q)) | .assign d (.use (.copy q)) =>
          if d.projs.isEmpty && q.projs.isEmpty && d.loc > b.argCount then par := par.set! d.loc (par.getD q.loc none)
        | .assign d (.ref _ q) =>
          match q.projs with
          | [.deref] => if d.projs.isEmpty && d.loc > b.argCount then par := par.set! d.loc (par.getD q.loc none)
          | _ => pure ()
        | _ => pure ()
  let mut found : List (Option Nat × Nat × Nat × Nat) := []
  let mut n := 0
  for blk in b.blocks do
    for st in blk.stmts do
      match st.kind with
      | .assign p rv =>
        if p.loc == 0 && p.projs.isEmpty then
          match rv with
          | .aggregate k ops =>
            n := n + 1
            let var : Option Nat := match k with | .adt _ v _ _ => some v | _ => none
            found := ops.zipIdx.filterMap fun (o, i) =>
              match o with
              | .move q | .copy q =>
                if q.projs.isEmpty then
                  match (par.getD q.loc none), (b.locals[q.loc]?) with
                  | some pos, some lc =>
                    match x.ty? lc.ty with
                    | some (.ref true _) => if tyClosed x.t 16 lc.ty then some (var, i, lc.ty, pos) else none
                    | _ => none
                  | _, _ => none
                else none
              | _ => none
          | _ => n := n + 100
      | _ => pure ()
  guard (n == 1 && !found.isEmpty)
  some found

/-- For every local of type `&mut _` that the body assigns, the one place it borrows, and for every local that holds
`&mut` fields (built by an aggregate) the places those fields borrow.  A local assigned more than once, or from
anything but a borrow, a move of another such local or an aggregate, holds a reference that escapes the analysis: a
refusal (it needs the heap part of the model). -/
def analyseRefs (x : BCtx) (reach : List Nat) (lazyDest : Nat → Bool := fun _ => false) :
    Array (Option Home) × Array (List (Option Nat × Nat × Nat × Place)) × List Refusal := Id.run do
  let n := x.locals.size
  let ty? := fun (l : Nat) => (x.locals[l]?).map (·.ty)
  let mutLocal := fun (l : Nat) => match ty? l with | some t => isMutRef x.t t | none => false
  let carryLocal := fun (l : Nat) => match ty? l with | some t => !isMutRef x.t t && carriesTy x.t t | none => false
  let isParam := fun (l : Nat) => l ≥ 1 && l ≤ x.body.argCount
  let mut homes : Array (Option Home) := Array.replicate n none
  let mut fh : Array (List (Option Nat × Nat × Nat × Place)) := Array.replicate n []
  let mut count : Array Nat := Array.replicate n 0
  let mut bad : List Refusal := []
  let opHome : Operand → Option (Nat × Place) := fun o =>
    match o with
    | .move m | .copy m =>
      match placeTy x m with
      | .ok t => if isMutRef x.t t then some (t, if m.projs.isEmpty then ⟨m.loc, [.deref]⟩ else m) else none
      | .error _ => none
    | _ => none
  for _ in [0:3] do
    for b in reach do
      match x.blocks[b]? with
      | none => pure ()
      | some blk =>
        for s in blk.stmts do
          match s.kind with
          | .assign p rv =>
            if p.projs.isEmpty then
              -- a raw pointer taken from a `Box` local points into it (the `vec![..]` pattern, `normPlace`)
              let rawLocal := match (ty? p.loc).bind x.ty? with | some (.rawPtr _ _) => true | _ => false
              if rawLocal then
                match rv with
                | .cast _ (.copy m) _ | .cast _ (.move m) _ =>
                  if boxInternal x m then homes := homes.set! p.loc (some (.place ⟨m.loc, []⟩))
                | _ => pure ()
              else
              if mutLocal p.loc then
                match rv with
                | .ref bk q =>
                  if bk.val ≥ 3 then homes := homes.set! p.loc (some (.place q))
                  else bad := ⟨"place:mut-reference-alias", s!"local {p.loc} not a mutable borrow"⟩ :: bad
                | .use o =>
                  match opHome o with
                  | some (_, h) => homes := homes.set! p.loc (some (.place h))
                  | none => bad := ⟨"place:mut-reference-alias", s!"local {p.loc} not moved from a reference"⟩ :: bad
                | _ => bad := ⟨"place:mut-reference-alias", s!"local {p.loc} built from another value"⟩ :: bad
              else if carryLocal p.loc then
                match rv with
                | .aggregate k ops =>
                  let var : Option Nat := match k with | .adt _ v _ _ => some v | _ => none
                  fh := fh.set! p.loc ((ops.zipIdx.filterMap fun (o, i) =>
                    (opHome o).map fun (t, h) => (var, i, t, h)))
                | .use (.move m) | .use (.copy m) =>
                  if m.projs.isEmpty && carryLocal m.loc then fh := fh.set! p.loc (fh.getD m.loc [])
                  else bad := ⟨"place:mut-reference-alias", s!"local {p.loc} holds a reference from elsewhere"⟩ :: bad
                | _ => bad := ⟨"place:mut-reference-alias", s!"local {p.loc} holds a reference from elsewhere"⟩ :: bad
          | _ => pure ()
        match blk.term.kind with
        | .call _ args dest _ _ _ res =>
          if (mutLocal dest.loc || carryLocal dest.loc) && !lazyDest dest.loc then
            -- the one reference a call may return: the content of a cell, from `RefMut::deref_mut`
            let cellHome : Option Home :=
              match aliasHome? x res args with
              | some h => some (.place h)
              | none =>
              match res, args with
              | .item d targs, [.move t] =>
                match x.t.cv.defs[d]? with
                | some di =>
                  if t.projs.isEmpty && ((heapOp? di.display).any (·.op == "guard_deref_mut")) then
                    match (targs.findSome? fun g => match g with | .ty ti => some ti | _ => none) with
                    | some ti => match cellKeyOf x.t ((heapOp? di.display).map (·.kind) |>.getD "RefCell") ti with
                      | .ok k => some (.cell k.key t.loc)
                      | .error _ => none
                    | none => none
                  else none
                | none => none
              | _, _ => none
            -- a struct built from `&mut` parameters holds the places those arguments borrow
            let fromParams : Option (List (Option Nat × Nat × Nat × Place)) :=
              match res with
              | .item d _ =>
                if !carryLocal dest.loc then none else
                (x.t.cv.def? d).bind fun di => (calleeFieldParams? x di.path).bind fun es =>
                  es.mapM fun (var, i, t, pos) => (args[pos]?).bind fun o => (opHome o).map fun (_, h) => (var, i, t, h)
              | _ => none
            match cellHome with
            | some h => if mutLocal dest.loc then homes := homes.set! dest.loc (some h)
            | none =>
            match fromParams with
            | some es => fh := fh.set! dest.loc es
            | none =>
              let callee := match res with
                | .item d _ => ((x.t.cv.def? d).map (·.path)).getD "?"
                | _ => "an indirect call"
              bad := ⟨"call:returned-reference", callee⟩ :: bad
        | _ => pure ()
  -- assignment counts, once
  for b in reach do
    match x.blocks[b]? with
    | none => pure ()
    | some blk =>
      for s in blk.stmts do
        match s.kind with
        | .assign p _ => if p.projs.isEmpty then count := count.modify p.loc (· + 1)
        | _ => pure ()
      match blk.term.kind with
      | .call _ _ dest _ _ _ _ => if dest.projs.isEmpty then count := count.modify dest.loc (· + 1)
      | _ => pure ()
  for l in [0:n] do
    if (mutLocal l || carryLocal l) && count.getD l 0 > 1 then
      bad := ⟨"place:mut-reference-alias", s!"local {l} is assigned more than once"⟩ :: bad
    if (mutLocal l || carryLocal l) && isParam l && count.getD l 0 > 0 then
      bad := ⟨"place:mut-reference-alias", s!"parameter {l} is reassigned"⟩ :: bad
  return (homes, fh, bad.reverse)

/-- The type arguments of a call are all Freeze where they are concrete (the Freeze rule, see `Ty.lean`). -/
def freezeArgs (x : BCtx) (args : List GArg) : Bool :=
  args.all fun a => match a with | .ty t => freeTy x.t 64 t | _ => true

/-- The untupled argument count of a closure-like callee type. -/
def calleeArity (x : BCtx) (fty : Nat) : Option Nat :=
  match x.ty? fty with
  | some (.closure _ a) => (closureSig? x.t a).map (·.1.length)
  | some (.fnPtr _ _ _ tys) => some (tys.length - 1)
  | some (.dyn _) => (dynFnSig? x.t fty).map (·.2.1.length)
  | _ => none

/-- A call: the expression, and for each in-out component of its result (after the declared result) the assignments
that component makes: the place and how the new value is built from the component. -/
structure Plan where
  expr : B
  comps : List (List (Place × (B → B))) := []
  /-- In a thread computation: `expr` takes the continuation (a call of a thread computation, WG-6545). -/
  cps : Bool := false
  /-- In a thread computation: the step is blocked while this holds (a `Mutex` that another thread holds). -/
  block : Option B := none

/-- The code of the closure `d` over `args`: its definition at the type arguments of its parent. -/
def closureCode (x : BCtx) (d : Nat) (args : List GArg) : Tr B := do
  let di ← (x.t.cv.def? d).elim (refuse "type:unbound") pure
  let n : Option Nat := match x.t.w.body.get? di.path with
    | some l => ((x.t.w.crates[l.crate]?).bind fun cv => (cv.bodies[l.idx]?).map
        fun (b : Body) => b.generics.parentCount + b.generics.params.length)
    | none => none
  match n with
  | none => refuse "rvalue:closure-env" "closure body not found"
  | some n =>
    let ts ← closureTargsTr x.t 64 (args.take n)
    pure (B.ref (defName di) ts)

/-- The `FnMut`-bounded parameters of a callee, by argument position: the callee is a body of the workspace or has a
callee record, and the type of the input is a parameter with an `FnMut` bound, or a `&mut` to one. -/
def calleeFnMut (t : TCtx) (di : DefInfo) : List Bool :=
  let ofSig := fun (cv : CV) (sig : Option Sig) (bs : List FnBound) =>
    match sig with
    | none => []
    | some s =>
      (s.tys.dropLast).map fun ix =>
        let p := match cv.tys[ix]? with
          | some (.ref true e) => cv.tys[e]?
          | o => o
        match p with
        | some (.param i _) => bs.any fun b => b.param == i && (b.kind == 1 || b.kind == 2)
        | _ => false
  match t.w.body.get? di.path with
  | some l =>
    match (t.w.crates[l.crate]?).bind fun cv => (cv.bodies[l.idx]?).map fun b => (cv, b) with
    | some (cv, b) => ofSig cv b.sig (t.w.boundsFor cv di.path b.generics.preds)
    | none => []
  | none =>
    match t.w.calleeRec.get? di.path with
    | some l =>
      match (t.w.crates[l.crate]?).bind fun cv => (cv.callees[l.idx]?).map fun r => (cv, r) with
      | some (cv, r) => ofSig cv r.sig (fnBoundsOf cv r.generics.preds)
      | none => []
    | none => []

/-- The callable behind an argument type: through a `&mut`, or itself. -/
def callableTy (x : BCtx) (ty : Nat) : Nat :=
  match x.ty? ty with
  | some (.ref true e) => e
  | _ => ty

/-! ## Closures that outlive the call that takes them (lazy iterators)

A closure that writes its captures, given to a standard-library item whose result is a lazy iterator, lives on in that
iterator until the iterator's last use.  Its environment is allocated in a heap cell when the closure is handed over (the
call into the iterator), the id kept in a pseudo-local; every later call that takes the iterator, or something built
from it, runs the closure through that cell, and afterwards the cell's content is the closure's environment, assigned
back to the closure's place (which writes the captured places).  The borrow of the captured places thus ends where
the iterator's last use does, and until then every one of them is current after each call. -/

/-- The argument that a std item's result borrows from, by the lifetimes of its signature (`Sig.regions`, NMRX v3):
for an item whose model returns the pair `(referent, back)` (`NAMING.md`, "Returned `&mut`"), the first input that
shares a named lifetime with the output. -/
def tiedArg? (x : BCtx) (di : DefInfo) : Option Nat := do
  guard (di.cls == 2)
  let ms ← x.t.w.models.get? (defName di)
  let (_, ret) := uncurryTy ms.ty
  match ret with
  | .adt n (_ :: .arrow _ [] _ :: _) => guard (n.startsWith "rust.tuple.")
  | _ => none
  let l ← x.t.w.calleeRec.get? di.path
  let cv ← x.t.w.crates[l.crate]?
  let r ← cv.callees[l.idx]?
  let sg ← r.sig
  let outRs := (← sg.regions.getLast?).filter (· ≥ 2)
  guard (!outRs.isEmpty)
  ((sg.regions.dropLast).zipIdx.find? fun (rs, _) => rs.any outRs.contains).map (·.2)

/-- The slots (one per such closure, and one per call that returns a `back` function), the slots each local's value
holds, the `back` slots of each local, and the refusals: an iterator that holds such a closure and leaves the body
(returned, written into a place the caller sees) is `call:closure-escapes`. -/
def analyseCells (x : BCtx) (reach : List Nat) : Array CellSlot × Array (List Nat) × Array (List Nat) × List Refusal := Id.run do
  let n := x.locals.size
  let mut slots : Array CellSlot := #[]
  let mut carry : Array (List Nat) := Array.replicate n []
  let mut bad : List Refusal := []
  let holdsIter := fun (l : Nat) =>
    match (x.locals[l]?).map (·.ty) with
    | some ty => match valTyIx x.t 64 ty with | .ok t => (t.fmt.splitOn "IterH").length > 1 | .error _ => false
    | none => false
  for b in reach do
    match (x.blocks[b]?).map (fun blk => blk.term.kind) with
    | some (TermKind.call _ args dest _ _ _ (Resolution.item d _)) =>
      match x.t.cv.def? d with
      | some di =>
        if di.cls == 2 && x.t.w.models.contains (defName di ++ "@heap") && dest.projs.isEmpty && holdsIter dest.loc then
          for o in args do
            match o with
            | .move p | .copy p =>
              if p.projs.isEmpty then
                match opTy x o with
                | .ok ty =>
                  match x.ty? (callableTy x ty) with
                  | some (.closure cd a) =>
                    if closureKind? x.t cd a == some 1 then
                      slots := slots.push { clo := (if isMutRef x.t ty then Place.mk p.loc [.deref] else Place.mk p.loc []), dest := dest.loc }
                  | _ => pure ()
                | .error _ => pure ()
            | _ => pure ()
      | none => pure ()
    | _ => pure ()
  -- calls that return a `&mut` derived from an argument, with the `back` of the encoding
  let mut backsOf : Array (List Nat) := Array.replicate n []
  for b in reach do
    match (x.blocks[b]?).map (fun blk => blk.term.kind) with
    | some (TermKind.call _ args dest _ _ _ (Resolution.item d _)) =>
      match x.t.cv.def? d with
      | some di0 =>
        let di := (iterMutRetarget? x di0 args).getD di0
        if dest.projs.isEmpty && (aliasHome? x (Resolution.item d []) args).isNone then
          match (if ["h.iter_mut.option_into_iter", "h.iter_mut.zip", "h.iter_mut.zip_vec"].contains di.path then some 0
                 else tiedArg? x di) with
          | some k =>
            match args[k]? with
            | some o@(.move p) | some o@(.copy p) =>
              if p.projs.isEmpty then
                match opTy x o with
                | .ok ty =>
                  backsOf := backsOf.modify dest.loc (· ++ [slots.size])
                  let tgtP : Place := if isMutRef x.t ty then Place.mk p.loc [.deref] else Place.mk p.loc []
                  slots := slots.push (CellSlot.mk (Place.mk 0 []) dest.loc 1 tgtP k)
                | .error _ => pure ()
            | _ => pure ()
          | none => pure ()
      | none => pure ()
    | _ => pure ()
  if !slots.any (·.kind == 0) then return (slots, carry, backsOf, bad)
  -- the slots a local's value holds: created into it, or moved, borrowed or built from a local that holds some
  for (s, i) in slots.zipIdx do
    if s.kind == 0 then carry := carry.modify s.dest (fun l => if l.contains i then l else l ++ [i])
  for _ in [0:4] do
    for b in reach do
      match x.blocks[b]? with
      | none => pure ()
      | some blk =>
        for st in blk.stmts do
          match st.kind with
          | .assign p rv =>
            if p.projs.isEmpty then
              let src := (rvReads rv).foldl (fun acc l => acc ++ (carry.getD l [])) []
              if !src.isEmpty then
                carry := carry.modify p.loc (fun l => src.foldl (fun l s => if l.contains s then l else l ++ [s]) l)
            else if ((rvReads rv).any fun l => !(carry.getD l []).isEmpty) then
              bad := ⟨"call:closure-escapes", "a lazy iterator stored in a place"⟩ :: bad
          | _ => pure ()
        match blk.term.kind with
        | .call _ args dest _ _ _ _ =>
          let src := (args.flatMap opReads).foldl (fun acc l => acc ++ (carry.getD l [])) []
          if !src.isEmpty && dest.projs.isEmpty && holdsIter dest.loc then
            carry := carry.modify dest.loc (fun l => src.foldl (fun l s => if l.contains s then l else l ++ [s]) l)
        | _ => pure ()
  if !(carry.getD 0 []).isEmpty then bad := ⟨"call:closure-escapes", "a lazy iterator that holds a closure is returned"⟩ :: bad
  return (slots, carry, backsOf, bad.reverse)

/-- After a call: the cells of the closures that the call's arguments hold, read back and assigned to the closures'
places (which writes the captured places they borrow). -/
def syncCells (x : BCtx) (args : List Operand) : Tr (B → B) := do
  let hl ← match x.hLoc with | some h => pure h | none => pure 0
  let ss := (args.flatMap opReads).foldl (fun acc l => (x.carry.getD l []).foldl (fun a s => if a.contains s then a else a ++ [s]) acc) []
  let mut fs : List (B → B) := []
  for s in ss do
    let some sl := x.slots[s]? | pure ()
    let cl ← (x.locals[sl.clo.loc]?).elim (refuse "item:local-type") pure
    let cty := match x.ty? cl.ty with | some (.ref _ e) => e | _ => cl.ty
    let key ← cellKeyOf x.t "Cell" cty
    let getR := B.ref (cellOpName "get" key.key) []
    let eN := 3000700 + 2 * s
    let w ← assignW x sl.clo (B.var eN)
    fs := fs ++ [fun k => B.caseOf (B.appN getR [B.var (x.pseudoBase + s), B.var hl]) [([eN, eN + 1], B.bind hl (B.var (eN + 1)) (w k))]]
  pure (fs.foldr (fun f acc k => f (acc k)) id)

/-- Nested abstractions `fun s a1 .. an => (s a1 .. an, s)` of the state-passing code of a function value of type `nt`. -/
def adapterCode (nt : NTy) (ins : List NTy) (out : NTy) : B :=
  let ins := if ins.isEmpty then [Noema.Ty.unit] else ins
  let names := (List.range ins.length).map (· + 3000101)
  let sN := 3000100
  let rec lam : List (Nat × NTy) → NTy → B → B
    | [], _, body => body
    | (n, t) :: rest, cod, body =>
      let inner := match rest with | [] => cod | _ => curryTy (rest.map (·.2)) cod
      B.fnNamed n t inner (lam rest cod body)
  let call := B.appN (B.var sN) (names.map B.var)
  let res := NTy.tuple [out, nt]
  lam ((sN, nt) :: names.zip ins) res (B.con (tupleName 2) [out, nt] 0 [call, B.var sN])

/-- An argument as the callee receives it.  A parameter bounded by `FnMut` (`fm`) takes the pair of the code and the
state of the closure (the convention of `NAMING.md`): for a closure that mutates its captures its code and its
environment, for any other callable (a closure that does not, a function, a trait object) an adapter around it whose
state is the callable itself.  Anything else is its value. -/
def argTr (x : BCtx) (o : Operand) (fm : Bool) : Tr B := do
  let ty ← opTy x o
  let cty := callableTy x ty
  let kind1 := match x.ty? cty with
    | some (.closure cd a) => closureKind? x.t cd a == some 1
    | _ => false
  let heapClo := match x.ty? cty with
    | some (.closure cd _) => closureHeap x.t cd
    | _ => false
  if heapClo && !fm then refuse "call:heap-closure-argument" "a closure that uses a cell" else
  if kind1 && !fm then refuse "call:fnmut-argument" "a closure that mutates its captures where an FnOnce is expected" else
  if !fm then opTr x o else
  match x.ty? cty with
  | some (.closure cd a) =>
    if closureHeap x.t cd then refuse "call:heap-closure-argument" "a closure that uses a cell, as an FnMut argument" else
    if kind1 then
      let code ← closureCode x cd a
      let env ← opTr x o
      let ct ← fnmutCodeTy x.t 64 cd a
      let st ← upvarsTr x.t 64 a
      pure (B.con (tupleName 2) [ct, st] 0 [code, env])
    else
      match closureSig? x.t a with
      | none => refuse "call:fnmut-adapter" "closure signature"
      | some (ins, out) =>
        let v ← opTr x o
        let nt ← tyTr x.t 64 cty
        let its ← tysTr x.t 64 ins
        let ot ← tyTr x.t 64 out
        let ct := curryTy (nt :: (if its.isEmpty then [Noema.Ty.unit] else its)) (NTy.tuple [ot, nt])
        pure (B.con (tupleName 2) [ct, nt] 0 [adapterCode nt its ot, v])
  | some (.fnPtr _ _ _ tys) =>
    match tys.reverse with
    | out :: insR =>
      let v ← opTr x o
      let nt ← tyTr x.t 64 cty
      let its ← tysTr x.t 64 insR.reverse
      let ot ← tyTr x.t 64 out
      pure (B.con (tupleName 2) [curryTy (nt :: (if its.isEmpty then [Noema.Ty.unit] else its)) (NTy.tuple [ot, nt]), nt] 0 [adapterCode nt its ot, v])
    | [] => refuse "call:fnmut-adapter" "function pointer signature"
  | some (.dyn _) =>
    match dynFnSig? x.t cty with
    | some (_, ins, out) =>
      let v ← opTr x o
      let nt ← tyTr x.t 64 cty
      let its ← tysTr x.t 64 ins
      let ot ← tyTr x.t 64 out
      pure (B.con (tupleName 2) [curryTy (nt :: (if its.isEmpty then [Noema.Ty.unit] else its)) (NTy.tuple [ot, nt]), nt] 0 [adapterCode nt its ot, v])
    | none => refuse "call:fnmut-adapter" "trait object"
  | some (.fnItem d _) =>
    let di ← (x.t.cv.def? d).elim (refuse "type:unbound") pure
    if x.t.w.heapBodies.contains di.path then refuse "call:heap-closure-argument" "a function that uses a cell, as an FnMut argument" else
    let v ← opTr x o
    let nt ← tyTr x.t 64 cty
    let (its, ot) := uncurryTy nt
    pure (B.con (tupleName 2) [curryTy (nt :: its) (NTy.tuple [ot, nt]), nt] 0 [adapterCode nt its ot, v])
  | _ => refuse "call:fnmut-adapter" "an unknown callable"

/-- The second component of a pair: the final environment out of the final closure. -/
def sndOf (e : B) : B := B.caseF e [(2, fun ns => B.var (ns.getD 1 0))]

/-- The implementation of the trait method `d` for the concrete type `src` (rendered `src.key`): the name of its
definition and whether it threads the heap.  Impls of the workspace are searched, then the trait's default body. -/
def implFor (x : BCtx) (d : Nat) (src : DynSrc) (traitArgs : List GArg) : Tr (B × Bool) := do
  let md ← (x.t.cv.def? d).elim (refuse "type:unbound") pure
  let found : Option DefInfo × List (DefInfo) := Id.run do
    let mut r : Option DefInfo := none
    let mut cands : List DefInfo := []
    for cv in x.t.w.crates do
      let c : TCtx := { x.t with cv }
      for im in cv.impls do
        match im.traitRef with
        | none => pure ()
        | some tr =>
          if ((cv.def? tr.trait).map (·.path)) == some (md.path.splitOn "::" |>.dropLast |> "::".intercalate)
              && showTy c 8 im.selfTy == src.key then
            if !im.generics.params.isEmpty then cands := cands
            else
              for it in im.items do
                match it.traitItem.bind cv.def?, cv.def? it.def_ with
                | some ti, some ii => if ti.path == md.path then r := some ii
                | _, _ => pure ()
    return (r, cands)
  match found.1 with
  | some ii =>
    pure (B.ref (defName ii) [], x.t.w.heapBodies.contains ii.path)
  | none =>
    -- the default body of the trait, with `Self` the concrete type
    match x.t.w.body.get? md.path with
    | none => refuse "call:virtual" s!"no implementation of {md.path} for {src.key}"
    | some _ =>
      let cv ← (x.t.w.crates[src.crate]?).elim (refuse "type:unbound") pure
      let st ← tyTr { x.t with cv } 64 src.ty
      let rest ← gargsTr x.t 64 (traitArgs.drop 1)
      pure (B.ref (defName md) (st :: rest), x.t.w.heapBodies.contains md.path)

/-- One-way matching of a model type `pat` (its type parameters are `tvar`s) against a concrete type. -/
partial def matchTy (pat t : NTy) (σ : List (Nat × NTy)) : Option (List (Nat × NTy)) :=
  match pat, t with
  | .tvar i, _ =>
    match σ.lookup i with
    | some u => if u.fmt == t.fmt then some σ else none
    | none => some ((i, t) :: σ)
  | .arrow a _ b, .arrow a' _ b' => (matchTy a a' σ).bind (matchTy b b')
  | .array a, .array b => matchTy a b σ
  | .adt n as, .adt m bs =>
    if n == m && as.length == bs.length then
      (as.zip bs).foldl (fun acc (p, q) => acc.bind (matchTy p q)) (some σ)
    else none
  | _, _ => if pat.fmt == t.fmt then some σ else none

/-! ## Dictionaries from the Rust types of a bound (WG-6519)

The kernel type of a dictionary's self does not say which impl it is: `Vec<T>`, `VecDeque<T>` and arrays are all `array T`,
and `From` needs the source type too.  The bound's Rust types, taken from the call's generic arguments, pick it. -/

/-- The Rust type (an index into the caller's table) that a callee-record type stands for at this call: a type parameter
of the callee is the call's generic argument; any other type is not known in the caller's table. -/
def boundArg (cv2 : CV) (targs : List GArg) (g : GArg) : Option Nat :=
  match g with
  | .ty ix =>
    match cv2.tys[ix]? with
    | some (.param i _) => match targs[i]? with
      | some (.ty t) => some t
      | _ => none
    | _ => none
  | _ => none

/-- The `i`-th type argument of a Rust type (through references), or the `i`-th component of a tuple. -/
def rustArg (cv : CV) (ix : Nat) (i : Nat) : Option Nat :=
  match cv.tys[ix]? with
  | some (.ref _ t) => match cv.tys[t]? with
    | some (.adt _ a) => (a.filterMap fun g => match g with | .ty t => some t | _ => none)[i]?
    | some (.tuple ts) => ts[i]?
    | _ => none
  | some (.adt _ a) => (a.filterMap fun g => match g with | .ty t => some t | _ => none)[i]?
  | some (.tuple ts) => ts[i]?
  | _ => none

/-- The standard type a Rust type is (through references), by the last segment of its path (`Vec`, `Option`, `String`,
...), or `Tuple2`/`Tuple3`/`unit` for tuples: the `<Head>` of the helper dictionaries (std `NAMING.md`). -/
def stdHead (cv : CV) : Nat → Nat → Option String
  | 0, _ => none
  | fuel + 1, ix =>
    match cv.tys[ix]? with
    | some (.ref _ t) => stdHead cv fuel t
    | some (.adt d _) =>
      match cv.defs[d]? with
      | some di => if di.cls == 2 || di.cls == 3 then (di.path.splitOn "::").getLast? else none
      | none => none
    | some (.tuple []) => some "unit"
    | some (.tuple ts) => if ts.length == 2 then some "Tuple2" else if ts.length == 3 then some "Tuple3" else none
    | _ => none

/-- Does a model type mention the heap-threading iterator (the dictionary of an `@heap` model)? -/
partial def mentionsIterH : NTy → Bool
  | .adt n args => n == "rust.std.h.IterH" || args.any mentionsIterH
  | .arrow a _ b => mentionsIterH a || mentionsIterH b
  | .array t => mentionsIterH t
  | _ => false

/-- Does a model type mention the effect-carrying iterator (an `@eff` model, WG-6519)? -/
partial def mentionsIterE : NTy → Bool
  | .adt n args => n == "rust.std.h.IterE" || args.any mentionsIterE
  | .arrow a _ b => mentionsIterE a || mentionsIterE b
  | .array t => mentionsIterE t
  | _ => false

/-- Does a model type mention the heap-threading iterator with effects (an `@heap@eff` model, WG-6519)? -/
partial def mentionsIterHE : NTy → Bool
  | .adt n args => n == "rust.std.h.IterHE" || args.any mentionsIterHE
  | .arrow a _ b => mentionsIterHE a || mentionsIterHE b
  | .array t => mentionsIterHE t
  | _ => false

/-- The arrows of a type without their effects: the shape a dictionary slot of an `@eff` model has in the pure models. -/
partial def stripArrowEffs : NTy → NTy
  | .arrow a _ b => .arrow (stripArrowEffs a) [] (stripArrowEffs b)
  | .adt n args => .adt n (args.map stripArrowEffs)
  | .array t => .array (stripArrowEffs t)
  | t => t

/-- `e` as a value of the function type `t` (WG-6519, `NAMING.md` "Effects"): each arrow of `t` eta-expanded, so a
function that performs fewer effects is passed where `t`'s effects are declared.  Names from `n` upward. -/
partial def widenTo (e : B) (t : NTy) (n : Nat) : B :=
  match t with
  | .arrow a effs r => B.fnNamed n a r (widenTo (B.app e (B.var n)) r (n + 1)) effs
  | _ => e

/-- Rebuild curried arrows. -/
def arrowsTy (doms : List NTy) (ret : NTy) : NTy := doms.foldr (fun a acc => .arrow a [] acc) ret

/-- The dictionary of the bound `tr` at the model domain `dom`, with the Rust types `rargs` of the bound's arguments (self
first) where the call gives them.

* `From` between the same Rust type is the blanket `impl<T> From<T> for T`: the identity.
* At a standard type (`Vec`, `Option`, `String`, `BTreeMap`, tuples, ...), for `FromIterator` and `Default`, it is the helper
  `rust.std.h.dict.<Trait>.<method>@<Head>` (`models/93_collect.nm`), at the type arguments found by unifying the helper's
  type with `dom`; the helper's leading dictionaries (the inner collection's `FromIterator` of `@Option` and `@Result`, the
  key's `Ord` of `@BTreeMap` and `@BTreeSet`, the elements' `Default` of `@Box` and the tuples) are made the same way at the
  Rust type arguments.  `FromIterator` into a `String` is `@String` from `char` and `@String<str>` from strings.
* At a type of the workspace, `From` is the impl whose trait argument is the source type.
* Otherwise the kernel-type rules of `dictFor` apply. -/
def dictAt (x : TCtx) (tr : String) (dom : NTy) (method : Option String) (rargs : List (Option Nat)) : Nat → Tr B
  | 0 => dictFor x tr dom method
  | fuel + 1 => do
    let cv := x.cv
    let self? : Option Nat := rargs.head?.join
    let (trait, m0) ← (dictMethod? tr).elim (refuse "call:model-dictionary" tr) pure
    let m := method.getD m0
    let short := ((trait.splitOn "::").getLast?).getD trait
    -- `From<T> for T`
    if trait == "core::convert::From" then
      match self?, (rargs[1]?).join, dom with
      | some a, some b, .arrow src [] _ =>
        if showTy x 12 a == showTy x 12 b then return B.fnNamed 3000210 src src (B.var 3000210)
        -- between a `GenericArray` and the array of its length: both are the array (`impls.rs`'s transmutes)
        if (stdHead cv 6 a == some "GenericArray" || stdHead cv 6 b == some "GenericArray") then
          match dom with
          | .arrow s2 [] d2 => if s2.fmt == d2.fmt then return B.fnNamed 3000210 src src (B.var 3000210)
          | _ => pure ()
      | _, _, _ => pure ()
    -- `Deref` of the std smart pointers and owned buffers whose kernel value is their target's: the identity
    if trait == "core::ops::deref::Deref" then
      match self?.bind (stdHead cv 6), dom with
      | some h, .arrow a [] b =>
        if ["String", "Vec", "Box", "Rc", "Arc", "Cow", "GenericArray"].contains h && a.fmt == b.fmt then
          return B.fnNamed 3000211 a a (B.var 3000211)
      | _, _ => pure ()
    -- a standard type: the helper at its head
    -- `From` at a standard type goes through the impl's own model (its bounds lead), not a helper: refused below
    let head? : Option String := if trait == "core::convert::From" then none else self?.bind fun s => stdHead cv 6 s
    let helperName? : Option String := head?.map fun h =>
      let h := if trait == "core::iter::traits::collect::FromIterator" && h == "String" then
          (match dom with
           | .arrow (.adt "rust.std.h.Iter" [it]) [] _ | .arrow (.adt "rust.std.h.IterH" [_, it]) [] _
           | .arrow (.adt "rust.std.h.IterE" [it]) [] _ | .arrow (.adt "rust.std.h.IterHE" [_, it]) [] _ =>
             if it.fmt == Noema.Ty.char.fmt then "String" else "String<str>"
           | _ => h)
        else h
      -- a dictionary slot of an `@heap` model threads the heap: the lifted helper (`harness/lift.py`)
      "rust.std.h.dict." ++ short ++ "." ++ m ++ "@" ++ h ++
        (if mentionsIterHE dom then "@heap@eff" else if mentionsIterH dom then "@heap" else if mentionsIterE dom then "@eff" else "")
    match helperName?.bind fun n => (x.w.models.get? n).map (n, ·) with
    | some (name, ms) =>
      let (hdoms, hret) := uncurryTy ms.ty
      let (ddoms, _) := uncurryTy dom
      if hdoms.length < ddoms.length then refuse "call:model-dictionary" (name ++ ": arity") else
      let k := hdoms.length - ddoms.length
      let σ ← (matchTy (arrowsTy (hdoms.drop k) hret) dom []).elim
        (refuse "call:model-dictionary" (name ++ " at " ++ dom.fmt)) pure
      let mts := (List.range ms.tparams.length).map fun i => (σ.lookup i).getD Noema.Ty.unit
      let leads := (hdoms.take k).map (Noema.Ty.subst mts)
      let mut ds : List B := []
      let mut i := 0
      for ld in leads do
        let sub : Option (String × Option Nat) := match ld with
          | .arrow (.adt "rust.std.h.Iter" _) [] _ | .arrow (.adt "rust.std.h.IterH" _) [] _
          | .arrow (.adt "rust.std.h.IterE" _) [] _ | .arrow (.adt "rust.std.h.IterHE" _) [] _ =>
            some ("core::iter::traits::collect::FromIterator", self?.bind (rustArg cv · 0))
          | .arrow a [] (.arrow _ [] (.adt n [])) =>
            if n == cmpOrderingName then some ("core::cmp::Ord", self?.bind (rustArg cv · 0)) else
            let _ := a
            none
          | _ =>
            if trait == "core::default::Default" then some ("core::default::Default", self?.bind (rustArg cv · i)) else none
        match sub with
        | some (t2, r2) => ds := ds ++ [← dictAt x t2 ld none [r2] fuel]
        | none => refuse "call:model-dictionary" (name ++ ": leading dictionary " ++ ld.fmt)
        i := i + 1
      pure (B.appN (B.ref name mts) ds)
    | none =>
      -- a workspace type: `From` is the impl whose trait argument is the source
      if trait == "core::convert::From" then
        match self?, (rargs[1]?).join with
        | some a, some b =>
          let sk := showTy x 12 a
          let bk := showTy x 12 b
          -- between primitive types the impl is std's (`std::convert::num`), by its readable path
          let disp := "std::convert::num::<impl std::convert::From<" ++ bk ++ "> for " ++ sk ++ ">::from"
          let prim? : Option String := x.w.stdDisplay.fold (fun acc k v => if acc.isNone && v == disp && x.w.models.contains k then some k else acc) none
          if let some k := prim? then return B.ref k [] else
          -- an impl of the standard library: its model, by the impl's readable path (`NAMING.md`)
          let dsk := normDisplay (dispTy x 12 a)
          let dbk := normDisplay (dispTy x 12 b)
          let byDisp := [s!"std::convert::num::<impl std::convert::From<{dbk}> for {dsk}>::from",
            s!"<{dsk} as std::convert::From<{dbk}>>::from"].findSome? x.w.stdByDisplay.get?
          if let some k := byDisp then return B.ref k [] else
          let mut found : Option DefInfo := none
          for c2 in x.w.crates do
            let t2 : TCtx := { x with cv := c2 }
            for im in c2.impls do
              match im.traitRef with
              | some trf =>
                if ((c2.def? trf.trait).map (·.path)) == some trait && im.generics.params.isEmpty &&
                    showTy t2 12 im.selfTy == sk &&
                    (match trf.args.reverse.head? with | some (.ty ti) => showTy t2 12 ti == bk | _ => false) then
                  for it in im.items do
                    match c2.def? it.def_ with
                    | some ii => if ii.path.endsWith "::from" then found := some ii
                    | none => pure ()
              | none => pure ()
          match found with
          | some ii =>
            if x.w.heapBodies.contains ii.path then refuse "call:model-dictionary" (trait ++ " threads the heap")
            else pure (B.ref (defName ii) [])
          | none => refuse "call:model-dictionary" (trait ++ " from " ++ bk ++ " to " ++ sk)
        -- without the Rust types of the bound the kernel types cannot say which `From` it is
        | _, _ => refuse "call:model-dictionary" (trait ++ " at " ++ dom.fmt)
      else dictFor x tr dom method

/-- A range of integers where the model takes an iterator: the range's own `Iterator` impl, as the models give it
(`h.range_iter`, `h.range_inclusive_iter`) with the integer `Step` (`<` and `+ 1`, which cannot overflow below the end).
Lifted to the heap-threading kind where the model's parameter is an `IterH`. -/
def rangeAsIter? (param arg : NTy) (e : B) : Option (B × NTy) :=
  let step := fun (w : IntWidth) (a : NTy) =>
    let lt := B.fnNamed 3000221 a (.arrow a [] .bool) (B.fnNamed 3000222 a .bool (B.prim (.iCmp .lt w) [B.var 3000221, B.var 3000222]))
    let succ := B.fnNamed 3000223 a a (B.prim (.iBin .add w) [B.var 3000223, B.lit (IntRules.lit w 1)])
    (lt, succ)
  let conv : Option (B × NTy) := match arg with
    | .adt "rust.std.core::ops::range::Range" [a] => (intWidthOfTy? a).map fun w =>
      let (lt, succ) := step w a
      (B.appN (B.ref "rust.std.h.range_iter" [a]) [lt, succ, e], .adt "rust.std.h.Iter" [a])
    | .adt "rust.std.core::ops::range::RangeInclusive" [a] => (intWidthOfTy? a).map fun w =>
      let (lt, succ) := step w a
      (B.appN (B.ref "rust.std.h.range_inclusive_iter" [a]) [lt, succ, e], .adt "rust.std.h.Iter" [a])
    | _ => none
  match param, conv with
  | .adt "rust.std.h.Iter" _, some c => some c
  | .adt "rust.std.h.IterH" _, some (b, .adt _ [a]) =>
    some (B.app (B.ref "rust.std.h.iter_lift" [heapTy, a]) b, .adt "rust.std.h.IterH" [heapTy, a])
  | .adt "rust.std.h.IterHE" _, some (b, .adt _ [a]) =>
    some (B.app (B.ref "rust.std.h.iter_lift@eff" [heapTy, a]) b, .adt "rust.std.h.IterHE" [heapTy, a])
  | _, _ => none

/-- A call of a standard-library item that has a model: the model's type arguments (found by matching the model's
type against the types of the arguments and the result), the dictionaries for the item's trait bounds, then the
arguments.  `none` when the library has no model for the item. -/
def modelCall (x : BCtx) (di : DefInfo) (argTys : List NTy) (destTy : Option NTy) (es : List B)
    (suffix : String := "") (targs : List GArg := []) : Tr (Option B) := do
  match x.t.w.models.get? (defName di ++ suffix) with
  | none => pure none
  | some ms =>
    let (doms, ret) := uncurryTy ms.ty
    let nargs := es.length
    let d := if nargs == 0 then (if doms.length == 1 && doms.head!.fmt == Noema.Ty.unit.fmt then 0 else doms.length)
             else doms.length - nargs
    if doms.length < nargs then refuse "call:model-arity" di.path else
    let vdoms := doms.drop d
    -- a range where the model takes an iterator is the range's iterator
    let conv := (List.range nargs).map fun k => match vdoms[k]?, argTys[k]?, es[k]? with
      -- a pure iterator where an `@eff` model takes an effect-carrying one (WG-6519)
      | some (.adt "rust.std.h.IterE" _), some (.adt "rust.std.h.Iter" [a]), some e =>
        (B.app (B.ref "rust.std.h.iter_lift_E" [a]) e, Noema.Ty.adt "rust.std.h.IterE" [a])
      | some p@(.adt "rust.std.h.IterE" _), some q, some e =>
        match rangeAsIter? (Noema.Ty.adt "rust.std.h.Iter" []) q e with
        | some (b, .adt _ [a]) => (B.app (B.ref "rust.std.h.iter_lift_E" [a]) b, Noema.Ty.adt "rust.std.h.IterE" [a])
        | _ => let _ := p; (e, q)
      | some p, some q, some e => (rangeAsIter? p q e).getD (e, q)
      | _, some q, some e => (e, q)
      | _, _, _ => (B.lit (.lit .unit), Noema.Ty.unit)
    let es := if es.length == nargs && argTys.length == nargs then conv.map (·.1) else es
    let argTys := if es.length == nargs && argTys.length == nargs then conv.map (·.2) else argTys
    let σ0 := ((vdoms.zip argTys).foldl (fun acc (p, q) => acc.bind (matchTy p q)) (some []))
    let σ1 ← match σ0 with
      | some σ => pure σ
      | none => refuse "call:model-mismatch" (di.path ++ ": model " ++ (vdoms.map (·.fmt)).toString ++ " arguments " ++ (argTys.map (·.fmt)).toString)
    let σ := match destTy with
      | some dt => if es.length > 0 || true then (matchTy ret dt σ1).getD σ1 else σ1
      | none => σ1
    let mts := (List.range ms.tparams.length).map fun i => (σ.lookup i).getD Noema.Ty.unit
    let ddomsE := (doms.take d).map (Noema.Ty.subst mts)
    -- an `@eff` model's dictionary slots perform the program's effects: the dictionaries are made at the pure shape and
    -- widened below
    let ddoms := if suffix.endsWith "@eff" then ddomsE.map stripArrowEffs else ddomsE
    -- the dictionaries, in the order of the item's trait bounds
    let cc : TCtx := x.t
    let preds : List (String × List (Option Nat)) ← do
      match x.t.w.calleeRec.get? di.path with
      | none => pure []
      | some l =>
        match (x.t.w.crates[l.crate]?).bind fun cv => (cv.callees[l.idx]?).map fun r => (cv, r) with
        | some (cv, r) =>
          pure (r.generics.preds.filterMap fun p => match p with
            | .trait 0 tr gs => (cv.def? tr).map (·.path) |>.bind fun tp =>
              (dictMethod? tp).map fun _ => (tp, gs.map (boundArg cv targs))
            | _ => none)
        | none => pure []
    let _ := cc
    let mut dicts : List B := []
    let mut j := 0
    for (tp0, rargs) in preds do
      match ddoms[j]? with
      | some dom =>
        -- a collection built by `Default` then `Extend` (`unzip`) takes the slot of its `FromIterator`, which the std
        -- collections define as the same thing
        let tp := if tp0 == "core::default::Default" && dictShape "core::iter::traits::collect::FromIterator" dom
          then "core::iter::traits::collect::FromIterator" else tp0
        -- `From`'s shape (`S -> T`) is any arrow: it takes a dictionary slot only when the bound's Rust types give it
        let fits := if tp == "core::convert::From" then
            (match rargs with
             | [some a, some b] =>
               match valTyIx x.t 64 a, valTyIx x.t 64 b, dom with
               | .ok ta, .ok tb, .arrow d [] c => d.fmt == tb.fmt && c.fmt == ta.fmt
               | _, _, _ => false
             | _ => false)
          else dictShape tp dom
        if fits then
          -- `slice::get` takes the `get` of the index trait, the indexing operators the `index`
          let meth := if tp == "core::slice::index::SliceIndex" && di.path.endsWith "::get_mut" then some "get_mut"
            else if tp == "core::slice::index::SliceIndex" && di.path.endsWith "::get" then some "get" else none
          dicts := dicts ++ [← dictAt x.t tp dom meth rargs 4]
          j := j + 1
      | none => pure ()
    -- the integer `Step` of a range's own methods (`Range::<A>::next`, WG-6545): the impl's bound `A: Step` is not in
    -- the method's callee record, and the models take it as `<` and `+ 1`, as `rangeAsIter?` passes it
    if j < d && di.path.startsWith "core::iter::range::" then
      match ddoms.drop j with
      | [.arrow a [] (.arrow a2 [] .bool), .arrow a3 [] a4] =>
        match intWidthOfTy? a with
        | some w =>
          if a.fmt == a2.fmt && a.fmt == a3.fmt && a.fmt == a4.fmt then
            let lt := B.fnNamed 3000221 a (.arrow a [] .bool) (B.fnNamed 3000222 a .bool (B.prim (.iCmp .lt w) [B.var 3000221, B.var 3000222]))
            let succ := B.fnNamed 3000223 a a (B.prim (.iBin .add w) [B.var 3000223, B.lit (IntRules.lit w 1)])
            dicts := dicts ++ [lt, succ]
            j := j + 2
        | none => pure ()
      | _ => pure ()
    let why := s!"{di.path}: {d - j} of {d} dictionaries (bounds {(preds.map (·.1)).toString}, slots {(ddoms.map (·.fmt)).toString})"
    if j < d then refuse "call:model-dictionary" why
    else
      let es' := if es.isEmpty && !(doms.drop d).isEmpty then [B.lit (.lit .unit)] else es
      -- every function an `@eff` model takes performs the program's effects: each is widened to its slot (WG-6519)
      let all := dicts ++ es'
      let all := if !suffix.endsWith "@eff" then all else
        (all.zip (doms.map (Noema.Ty.subst mts))).zipIdx.map fun ((a, t), k) =>
          match t with
          | .arrow _ _ _ => widenTo a t (3000400 + 16 * k)
          | _ => a
      pure (some (B.appN (B.ref (defName di ++ suffix) mts) all))

/-- A standard-library fn item that takes dictionaries, as a value (`.map(u64::from)`): the function of its arguments
that calls its model, the dictionaries made at the item's type arguments as for a call. -/
def stdFnValue (x : BCtx) (di : DefInfo) (fty : Nat) (targs : List GArg) : Tr B := do
  let nt ← tyTr x.t 64 fty
  let (ins, out) := uncurryTy nt
  if ins.isEmpty then refuse "const:fn-item-std-value" (di.path ++ ": no arguments") else
  let names := (List.range ins.length).map (· + 3000231)
  let some body ← modelCall x di ins (some out) (names.map B.var) "" targs
    | refuse "const:fn-item-std-value" di.path
  let rec lam : List (Nat × NTy) → B
    | [] => body
    | (n, t) :: rest => B.fnNamed n t (match rest with | [] => out | _ => curryTy (rest.map (·.2)) out) (lam rest)
  pure (lam (names.zip ins))

/-- A cell operation of one argument used as a function value (`.map(OnceLock::into_inner)`, WG-6545): the
heap-threading function `fun c hp => op c hp`, and its type `A -> Heap -> (R, Heap)`.  `none` for any other operand. -/
def heapOpFnValue? (x : BCtx) (o : Operand) : Tr (Option (B × NTy)) := do
  let .const (.value t .zeroSized) := o | pure none
  let some (.fnItem d targs) := x.ty? t | pure none
  let some di := x.t.cv.def? d | pure none
  if !(di.cls == 2 || di.cls == 3) then pure none else
  let some ho := heapOp? di.display | pure none
  let nt ← tyTr x.t 64 t
  let ([a], r) := uncurryTy nt | refuse "const:fn-item-std-value" (di.path ++ ": a cell operation of more than one argument")
  let k ← match ho.ty with
    | some tn => atomicKeyOf tn
    | none =>
      let tyArg ← (targs.findSome? fun g => match g with | .ty t => some t | _ => none).elim
        (refuse "call:cell-operation" di.path) pure
      cellKeyOf x.t ho.kind tyArg
  let ht := curryTy [a, heapTy] (NTy.tuple [r, heapTy])
  pure (some (B.fnNamed 3000260 a (.arrow heapTy [] (NTy.tuple [r, heapTy]))
    (B.fnNamed 3000261 heapTy (NTy.tuple [r, heapTy])
      (B.appN (B.ref (cellOpName ho.op k.key) []) [B.var 3000260, B.var 3000261])), ht))

/-- `argTr`, with a standard-library fn item that takes dictionaries applied to them (`stdFnValue`). -/
def argOrStdFn (x : BCtx) (o : Operand) (fm : Bool) : Tr B := do
  if !fm then
    if let .const (.value t .zeroSized) := o then
      if let some (.fnItem d a) := x.ty? t then
        if let some di := x.t.cv.def? d then
          if di.cls == 2 && stdTakesDicts x.t di && (heapOp? di.display).isNone then
            return ← stdFnValue x di t a
  argTr x o fm

/-- The host effects a callable value of type `ty` (a closure, a fn item, a reference to one) performs when called. -/
def callableEffs (x : BCtx) (ty : Nat) : List String :=
  match x.ty? (callableTy x ty) with
  | some (.closure cd _) => closureEffs x.t cd
  | some (.fnItem d _) => match x.t.cv.def? d with
    | some di => if di.cls == 0 || di.cls == 1 then x.t.w.effs.getD di.path [] else
        match x.t.w.models.get? (defName di) with
        | some ms => spineEffs ms.ty
        | none => []
    | none => []
  | _ => []

/-- A call through a trait object: a case over its constructors, each calling the implementation for its type. -/
def virtualTr (x : BCtx) (d : Nat) (targs : List GArg) (args : List Operand) (destTy : Option NTy := none) : Tr (B × Bool) := do
  let self ← (args.head?).elim (refuse "call:virtual" "no receiver") pure
  let sty ← opTy x self
  let dynIx ← (pointee? x.t sty).elim (refuse "call:virtual" "receiver is not a pointer") pure
  let key ← (dynKey? x.t dynIx).elim (refuse "call:virtual" "receiver is not a trait object") pure
  match x.ty? sty with
  | some (.ref true _) => refuse "call:virtual" "a mutable receiver"
  | _ =>
  let srcs := x.t.w.dyns.getD key #[]
  if srcs.isEmpty then refuse "call:virtual" s!"no concrete type for {key}" else
  let md ← (x.t.cv.def? d).elim (refuse "type:unbound") pure
  if md.path.startsWith "core::ops::function::" then refuse "call:virtual" "a call of a closure object" else
  let sv ← opTr x self
  let rest ← (args.drop 1).mapM (fun o => argOrStdFn x o false)
  let impls ← srcs.toList.mapM fun s => implFor x d s targs
  let anyH := impls.any (·.2)
  if anyH && x.hLoc.isNone then refuse "call:heap-unthreaded" key else
  -- implementations that differ in using the heap (WG-6545): a pure one gives the heap back unchanged
  let mixed := anyH && !impls.all (·.2)
  let rt? : Option NTy := destTy
  if mixed && rt?.isNone then refuse "call:virtual" "implementations that differ in using the heap" else
  let hs : List B := if anyH then (match x.hLoc with | some h => [B.var h] | none => []) else []
  pure (B.caseF sv (impls.map fun (callee, h) => (1, fun ns =>
    if h || !anyH then B.appN callee (ns.map B.var ++ rest ++ hs)
    else B.con (tupleName 2) [rt?.getD Noema.Ty.unit, heapTy] 0 [B.appN callee (ns.map B.var ++ rest), hs.headD (B.lit (.lit .unit))])), anyH)

/-- The function a std item runs for a closure that writes its captures: its environment is in the heap cell `idN`; it
reads the environment out, runs the closure's code, writes the final environment back and returns the result with the
heap (`A1 -> .. -> An -> Heap -> (R, Heap)`). -/
def stateLam (cellGet cellSet : B) (idN : Nat) (code : B) (cloH : Bool) (its : List NTy) (ot : NTy)
    (effs : List String := []) : B :=
  let its' := if its.isEmpty then [Noema.Ty.unit] else its
  let names := (List.range its'.length).map (· + 3000201)
  let hN := 3000200
  let cargs : List B := [B.var 3000210] ++ (if its.isEmpty then [B.lit (.lit .unit)] else names.map B.var)
  let afterCall : B → B := fun hB =>
    B.caseOf (B.appN cellSet [B.var idN, B.var 3000213, hB]) [([3000214, 3000215],
      B.con (tupleName 2) [ot, heapTy] 0 [B.var 3000212, B.var 3000215])]
  let body : B :=
    B.caseOf (B.appN cellGet [B.var idN, B.var hN]) [([3000210, 3000211],
      if cloH then
        B.caseOf (B.appN code (cargs ++ [B.var 3000211])) [([3000212, 3000213, 3000216], afterCall (B.var 3000216))]
      else
        B.caseOf (B.appN code cargs) [([3000212, 3000213], afterCall (B.var 3000211))])]
  let rec lam : List (Nat × NTy) → B
    | [] => body
    | (n, t) :: rest =>
      match rest with
      | [] => B.fnNamed n t (NTy.tuple [ot, heapTy]) (lam rest) effs
      | _ => B.fnNamed n t (curryTy (rest.map (·.2)) (NTy.tuple [ot, heapTy]) effs) (lam rest)
  lam ((names.zip its') ++ [(hN, heapTy)])

/-- A pure function as the heap-threading function a `@heap` model expects: `fun a.. hp => (f a.., hp)`. -/
def wrapPure (e : B) (ty : NTy) (effs : List String := []) : B :=
  let (ins, out) := uncurryTy ty
  let ins' := if ins.isEmpty then [Noema.Ty.unit] else ins
  let names := (List.range ins'.length).map (· + 3000231)
  let hN := 3000230
  let call := if ins.isEmpty then B.appN e [B.lit (.lit .unit)] else B.appN e (names.map B.var)
  let body := B.con (tupleName 2) [out, heapTy] 0 [call, B.var hN]
  let rec lam : List (Nat × NTy) → B
    | [] => body
    | (n, t) :: rest =>
      match rest with
      | [] => B.fnNamed n t (NTy.tuple [out, heapTy]) (lam rest) effs
      | _ => B.fnNamed n t (curryTy (rest.map (·.2)) (NTy.tuple [out, heapTy]) effs) (lam rest)
  lam ((names.zip ins') ++ [(hN, heapTy)])

/-- Allocate one cell per environment, threading the heap: `k` gets the ids and the heap after the last. -/
def allocChain : List (B × B) → Nat → B → (B → B) → B
  | [], _, h, k => k h
  | (newR, env) :: rest, s, h, k =>
    let idN := 3000400 + 2 * s
    B.caseOf (B.appN newR [env, h]) [([idN, idN + 1], allocChain rest (s + 1) (B.var (idN + 1)) k)]

/-- Read every cell back: `k` gets the final environments and the heap after the last read. -/
def readChain : List (B × Nat) → Nat → B → (List B → B → B) → B
  | [], _, h, k => k [] h
  | (getR, idN) :: rest, s, h, k =>
    let eN := 3000500 + 2 * s
    B.caseOf (B.appN getR [B.var idN, h]) [([eN, eN + 1], readChain rest (s + 1) (B.var (eN + 1)) (fun es h' => k (B.var eN :: es) h'))]


/-- A by-value operand whose value holds a borrow through a `back` (an `IterMut`, a `DebugStruct`): a std method that
consumes it returns its final state after the result, and writing that state to the local applies the `back`. -/
def consumedBack (x : BCtx) (o : Operand) : Bool :=
  match o with
  | .move p => p.projs.isEmpty && !(x.backsOf.getD p.loc []).isEmpty
  | _ => false

/-! ## Threads (WG-6545; docs/design/rust-translation.md "Threads", NAMING.md "Threads") -/

/-- The callable type under its references: a closure or a `dyn`. -/
def derefAll (x : BCtx) : Nat → Nat → Nat
  | 0, t => t
  | f + 1, t => match x.ty? t with
    | some (.ref _ e) => derefAll x f e
    | _ => t

/-- Is a value of type `ty` a thread computation: a closure of a thread body, or a `dyn Fn + Sync`? -/
def thrCallable (x : BCtx) (ty : Nat) : Bool :=
  match x.ty? (derefAll x 4 ty) with
  | some (.closure cd _) => closureThr x.t cd
  | some (.dyn _) => !x.t.w.models.isEmpty && syncDynFn x.t.cv.defs x.t.cv.tys 4 ty
  | _ => false

/-- The answer type of a thread computation of type `ty` (the type its continuation takes). -/
def thrAnswer (x : BCtx) (ty : Nat) : Tr NTy := do
  let t ← tyTr x.t 64 (derefAll x 4 ty)
  match (uncurryTy t).1.getLast? with
  | some (.arrow r _ _) => pure r
  | _ => refuse "call:thread-value" "not a thread computation"

/-- Outside every thread: a thread computation run to its end on the calling thread, with no other thread to
interleave (`thr.run_main` with the empty schedule), threading the heap.  `app` is the computation applied to its
arguments (awaiting its continuation); it must answer `unit`. -/
def runMain (app : B) (h : B) : B :=
  B.appN (B.ref "rust.std.h.thr.run_main" [heapTy, .unit]) [B.prim (.arrEmpty .u64) [], app, h]

/-- A thread computation passed to a standard-library item outside every thread (`(0..n).for_each(task)` of a
sequential executor): the heap-threading function `fun a.. h => run_main (f a..) h`, for the item's `@heap` model.
`none` for any other operand. -/
def thrBridge? (x : BCtx) (o : Operand) : Tr (Option (B × NTy)) := do
  let ty ← opTy x o
  if x.thr || !thrCallable x ty then pure none else
  let fv ← opTr x o
  let t ← tyTr x.t 64 (derefAll x 4 ty)
  let (ps, _) := uncurryTy t
  let ins := ps.dropLast
  if (← thrAnswer x ty).fmt != Noema.Ty.unit.fmt then refuse "call:thread-value" "a shared function that answers a value" else
  let names := (List.range ins.length).map (3000300 + ·)
  let resTy := NTy.tuple [.unit, heapTy]
  let inner := B.fnNamed 3000299 heapTy resTy (runMain (B.appN fv (names.map B.var)) (B.var 3000299))
  let rec lam : List (Nat × NTy) → B
    | [] => inner
    | (n, a) :: rest => B.fnNamed n a (curryTy (rest.map (·.2) ++ [heapTy]) resTy) (lam rest)
  pure (some (lam (names.zip ins), curryTy (ins ++ [heapTy]) resTy))

/-- The calls the thread models translate (`models/96_threads.nm`): a thread item, a named thread body called from
a thread, `OnceLock::get_or_init` and `Mutex::lock` in a thread, and a standard-library item given a thread
computation.  `none`: an ordinary call. -/
def thrCallTr? (x : BCtx) (di : DefInfo) (targs : List GArg) (args : List Operand) (destTy : Option NTy) :
    Tr (Option Plan) := do
  let unitB := B.lit (.lit .unit)
  let hcomp : List (List (Place × (B → B))) := match x.hLoc with | some h => [[(⟨h, []⟩, id)]] | none => []
  -- a named thread body called from a thread: its thread form
  if x.thr && (di.cls == 0 || di.cls == 1) && di.kind != 30 && x.t.w.thrBodies.contains di.path then
    let ts ← gargsTr x.t 64 targs
    if ← args.anyM (fun o => do pure (isOutTy x.t (← opTy x o))) then refuse "call:thread-inout" di.path else
    let es ← args.mapM fun o => argOrStdFn x o false
    return some { expr := applyArgs (B.ref (defName di ++ "@thr") ts) es, cps := true }
  if !(di.cls == 2 || di.cls == 3) then return none
  match threadItem? di.display with
  | some "scope" =>
    let [f] := args | refuse "call:thread-scope" "arguments"
    let fty ← opTy x f
    if !thrCallable x fty then refuse "call:thread-scope" "the scope's closure is not a thread body" else
    if (destTy.map (·.fmt)) != some Noema.Ty.unit.fmt then refuse "call:thread-scope" "a scope that answers a value" else
    let fv ← opTr x f
    if x.thr then
      return some { expr := B.app (B.ref (defName di ++ "@thr") [heapTy, .unit, .unit]) fv, cps := true }
    let some hl := x.hLoc | refuse "call:heap-unthreaded" di.path
    -- the schedule is the run's stated input (`89b_inputs.nm`)
    let sched := B.app (B.ref "rust.std.h.inputs_schedule" []) (B.app (B.ref "rust.heap.inputs" []) (B.var hl))
    return some { expr := B.appN (B.ref (defName di ++ "@main") [heapTy, .unit]) [sched, fv, B.var hl], comps := hcomp }
  | some "spawn" =>
    if !x.thr then refuse "call:thread-outside-scope" di.path else
    let [sc, f] := args | refuse "call:thread-spawn" "arguments"
    let fty ← opTy x f
    if !thrCallable x fty then refuse "call:thread-spawn" "the spawned closure is not a thread body" else
    if (← thrAnswer x fty).fmt != Noema.Ty.unit.fmt then refuse "call:thread-spawn" "a thread that answers a value" else
    let sid ← opTr x sc
    let fv ← opTr x f
    return some { expr := B.appN (B.ref (defName di ++ "@thr") [heapTy, .unit]) [sid, B.app fv unitB], cps := true }
  | some "join" =>
    if !x.thr then refuse "call:thread-outside-scope" di.path else
    let [h] := args | refuse "call:thread-join" "arguments"
    let hv ← opTr x h
    match destTy with
    | some (rt@(.adt rn [t, e])) =>
      if t.fmt != Noema.Ty.unit.fmt then refuse "call:thread-join" "a thread that answers a value" else
      let joinE : B := B.fnNamed 3000270 (thrKTy rt) thrTy (B.appN (B.ref "rust.std.h.thr.join" [heapTy, .unit])
          [hv, B.fnNamed 3000271 .unit thrTy (B.app (B.var 3000270) (B.con rn [t, e] 0 [unitB]))])
      return some { expr := joinE, cps := true }
    | _ => refuse "call:thread-join" "result type"
  | _ =>
  if !x.thr then return none
  match heapOp? di.display with
  | some ho =>
    if ho.kind == "Once" && ho.op == "get_or_init" && di.display.startsWith "std::sync::OnceLock" then
      -- the slot is busy while the initialiser runs: another thread that reaches it waits (`thr.get_or_init`)
      let [c, f] := args | refuse "call:thread-once" "arguments"
      let some hl := x.hLoc | refuse "call:heap-unthreaded" di.path
      let _ := hl
      let tyArg ← (targs.findSome? fun g => match g with | .ty t => some t | _ => none).elim (refuse "call:cell-operation" di.path) pure
      let k ← cellKeyOf x.t "Once" tyArg
      let idv ← opTr x c
      let st := k.content
      let lens := B.con "rust.std.h.Lens" [heapTy, st] 0
        [B.fnNamed 3000280 heapTy st (B.appN (B.ref ("rust.heap.read@" ++ k.key) []) [idv, B.var 3000280]),
         B.fnNamed 3000281 heapTy (.arrow st [] heapTy) (B.fnNamed 3000282 st heapTy
           (B.appN (B.ref ("rust.heap.write@" ++ k.key) []) [idv, B.var 3000282, B.var 3000281]))]
      let fty ← opTy x f
      let fv ← opTr x f
      let kT := thrKTy k.value
      let initC ← match x.ty? (derefAll x 4 fty) with
        | some (.closure cd ca) =>
          if !(closureEffs x.t cd).isEmpty then refuse "call:effect-thread" "an initialiser that performs effects" else
          if closureThr x.t cd then pure (B.app fv unitB) else
          if closureKind? x.t cd ca == some 1 then refuse "call:thread-once" "an FnMut initialiser" else
          if closureHeap x.t cd then
            -- an initialiser that uses thread-confined cells: one step
            pure (B.fnNamed 3000283 kT thrTy (thStep (B.fnNamed 3000284 heapTy stepTy
              (B.caseF (B.appN fv [unitB, B.var 3000284]) [(2, fun ns =>
                stepSome (B.app (B.var 3000283) (B.var (ns.getD 0 0))) (B.var (ns.getD 1 0)))]))))
          else pure (B.fnNamed 3000283 kT thrTy (B.app (B.var 3000283) (B.app fv unitB)))
        | _ => refuse "call:thread-once" "the initialiser is not a closure"
      return some { expr := B.appN (B.ref (defName di ++ "@thr") [heapTy, .unit, k.value]) [lens, initC], cps := true }
    else if ho.kind == "Mutex" && ho.op == "lock" then
      -- the lock is one step that waits while another thread holds the mutex
      let [m] := args | refuse "call:thread-lock" "arguments"
      let some hl := x.hLoc | refuse "call:heap-unthreaded" di.path
      let tyArg ← (targs.findSome? fun g => match g with | .ty t => some t | _ => none).elim (refuse "call:cell-operation" di.path) pure
      let k ← cellKeyOf x.t "Mutex" tyArg
      let idv ← opTr x m
      let held := B.caseF (B.appN (B.ref ("rust.heap.read@" ++ k.key) []) [idv, B.var hl]) [(2, fun ns =>
        B.prim (.iCmp .ne .i64) [B.var (ns.getD 1 0), B.lit (.lit (IntWidth.i64.lit (IntWidth.i64.wrap 0)))])]
      return some { expr := B.appN (B.ref (cellOpName "lock" k.key) []) [idv, B.var hl], comps := hcomp, block := some held }
    else return none
  | none =>
  -- a standard-library item given a thread computation: its `@thr` model (`Iterator::for_each@thr`)
  if di.cls == 2 && (← args.anyM fun o => do pure (thrCallable x (← opTy x o))) then
    if !x.t.w.models.contains (defName di ++ "@thr") then refuse "call:thread-closure-model" di.path else
    let es ← args.mapM (opTr x)
    let atys ← args.mapM fun o => do valTyIx x.t 64 (← opTy x o)
    let some dt := destTy | refuse "call:thread-closure-model" (di.path ++ ": result type")
    -- the model takes the continuation last: it is applied to one, bound here
    match ← modelCall x di (atys ++ [thrKTy dt]) (some thrTy) (es ++ [B.var 3000290]) "@thr" targs with
    | some e => return some { expr := B.fnNamed 3000290 (thrKTy dt) thrTy e, cps := true }
    | none => refuse "call:model-mismatch" (di.path ++ "@thr")
  return none

/-- A call of a std item with a closure that writes its captures, or with an iterator that holds one, as a call of its
`@heap` model (`NAMING.md`). -/
def heapCall (x : BCtx) (di : DefInfo) (targs : List GArg) (args : List Operand) (kinds : List Bool) (heapClos : List Bool) (vtys : List NTy)
    (destTy : Option NTy) (mutArgs : List (List (Place × (B → B)))) (destLoc : Option Nat)
    (deadAfter : Nat → Bool := fun _ => false) (eff : Bool := false) : Tr Plan := do
  -- a closure that also performs effects: the `@heap@eff` model, whose functions perform the program's list (WG-6519)
  let sfx := if eff then "@heap@eff" else "@heap"
  let effs := if eff then x.t.w.effAll else []
  let hl ← match x.hLoc with | some h => pure h | none => refuse "call:heap-unthreaded" di.path
  let some dt := destTy | refuse "call:fnmut-argument" (di.path ++ ": result type")
  let ms ← (x.t.w.models.get? (defName di ++ sfx)).elim (refuse "call:model-mismatch" (di.path ++ sfx)) pure
  let _ := targs
  let (doms, _) := uncurryTy ms.ty
  let d := if doms.length > args.length + 1 then doms.length - (args.length + 1) else 0
  -- an in-out argument is a `&mut`: a value that holds one and is passed by value is consumed, not returned
  let isOut0 ← args.mapM fun o => do pure (isOutTy x.t (← opTy x o) || consumedBack x o)
  let isRefMut ← args.mapM fun o => do pure (match x.ty? (← opTy x o) with | some (.ref true _) => true | _ => false)
  let isOut := (isOut0.zip isRefMut).map fun (a, r) => a && r
  -- the in-out entries of the caller's plan, without the by-value arguments that hold a `&mut`
  -- a pure iterator passed in-out comes back lifted (an `IterH`); when nothing reads the iterator after the call (its
  -- local and the place it borrows are dead), its final state is dropped, otherwise the call is refused
  let deadIter : List Bool := (args.zip vtys).zipIdx.map fun ((o, t), k) =>
    isOut0.getD k false && (match t with | .adt "rust.std.h.Iter" _ => true | _ => false) &&
      (match o with
       | .move p | .copy p =>
         p.projs.isEmpty && deadAfter p.loc &&
           (match (x.homes[p.loc]?).bind id with | some (.place h) => deadAfter h.loc | some _ => false | none => true)
       | _ => false)
  let mutArgs := ((((List.range args.length).filter fun k => isOut0.getD k false || kinds.getD k false).zip mutArgs).filter
    fun (k, _) => isOut.getD k false || kinds.getD k false).map fun (k, m) => if deadIter.getD k false then [] else m
  -- one cell per closure that writes its captures
  let mut news : List (B × B) := []
  let mut gets : List (B × Nat) := []
  let mut envTys : List NTy := []
  let mut es : List B := []
  let mut atys : List NTy := []
  let mut s := 0
  let mut cellOfArg : List (Nat × Nat) := []
  for (o, k) in args.zipIdx do
    if kinds.getD k false then
      let cty := callableTy x (← opTy x o)
      match x.ty? cty with
      | some (.closure cd a) =>
        let cloH := closureHeap x.t cd
        let some (ins, out) := closureSig? x.t a | refuse "call:fnmut-adapter" "closure signature"
        let its ← tysTr x.t 64 ins
        let ot ← tyTr x.t 64 out
        let envTy ← upvarsTr x.t 64 a
        let key ← cellKeyOf x.t "Cell" cty
        let code ← closureCode x cd a
        let envV ← opTr x o
        let its' := if its.isEmpty then [Noema.Ty.unit] else its
        let ref := fun (op : String) => B.ref (cellOpName op key.key) []
        let idN := 3000400 + 2 * s
        news := news ++ [(ref "new", envV)]
        gets := gets ++ [(ref "get", idN)]
        envTys := envTys ++ [envTy]
        cellOfArg := cellOfArg ++ [(k, s)]
        es := es ++ [stateLam (ref "get") (ref "set") idN code cloH its ot effs]
        atys := atys ++ [curryTy (its' ++ [heapTy]) (NTy.tuple [ot, heapTy]) effs]
        s := s + 1
      | _ => refuse "call:fnmut-argument" (di.path ++ ": not a closure")
    else
      let isHC := heapClos.getD k false
      let hop ← if isHC then (do
          match ← heapOpFnValue? x o with
          | some r => pure (some r)
          | none => thrBridge? x o) else pure none
      let mut e ← (match hop with
        | some (he, _) => pure he
        | none => if isHC then opTr x o else argOrStdFn x o false)
      let mut ty := (hop.map (·.2)).getD (vtys.getD k Noema.Ty.unit)
      -- a pure iterator is lifted to the heap-threading kind, a pure function is wrapped
      match ty with
      | .adt "rust.std.h.Iter" [t] =>
        -- the lifted iterator comes back as an `IterH`, which the pure iterator's local cannot hold
        if isOut0.getD k false && !deadIter.getD k false then
          refuse "call:heap-iterator-in-out" (di.path ++ ": a pure iterator passed in-out and read afterwards") else
        e := B.app (B.ref (if eff then "rust.std.h.iter_lift@eff" else "rust.std.h.iter_lift") [heapTy, t]) e
        ty := .adt (if eff then "rust.std.h.IterHE" else "rust.std.h.IterH") [heapTy, t]
      | .arrow _ [] _ =>
        if isHC then pure () else
        -- the model's slot is a heap-threading function (of any arity): its result is a pair ending in the heap
        let heapSlot : Bool := match doms[d + k]? with
          | some dt@(.arrow _ [] _) => match (uncurryTy dt).2 with
            | .adt _ [_, _] => decide ((uncurryTy dt).1.length ≥ 2)
            | _ => false
          | _ => false
        if heapSlot then
          e := wrapPure e ty effs
          let (ins, out) := uncurryTy ty
          ty := curryTy ((if ins.isEmpty then [Noema.Ty.unit] else ins) ++ [heapTy]) (NTy.tuple [out, heapTy]) effs
      | _ => pure ()
      es := es ++ [e]
      atys := atys ++ [ty]
  let outVals0 := (List.range args.length).filterMap fun k => if isOut.getD k false && !(kinds.getD k false) then some (vtys.getD k Noema.Ty.unit) else none
  -- a closure that lives on in the result (a lazy iterator) keeps its cell: the ids go to the body's pseudo-locals and
  -- the environment is read back after each later call that takes the iterator (`syncCells`), not here
  let lazy := s > 0 && (dt.fmt.splitOn "IterH").length > 1
  let lazySlots : List Nat := match destLoc with
    | some dl => (List.range x.slots.size).filter fun i => (x.slots[i]?).any (·.dest == dl)
    | none => []
  if lazy && lazySlots.length != s then refuse "call:closure-escapes" di.path
  if s > 0 && !lazy && (outVals0.any fun t => (t.fmt.splitOn "IterH").length > 1) then refuse "call:closure-escapes" di.path
  let hFinal : B := if s == 0 then B.var hl else B.var (3000400 + 2 * (s - 1) + 1)
  -- the in-out arguments that are not closures come back from the model
  let outIdx := (List.range args.length).filter fun k => isOut.getD k false && !(kinds.getD k false)
  let outVals := outIdx.map fun k => vtys.getD k Noema.Ty.unit
  let retTy := NTy.tuple (dt :: outVals ++ [heapTy])
  let some mexp ← modelCall x di (atys ++ [heapTy]) (some retTy) (es ++ [hFinal]) sfx targs
    | refuse "call:model-mismatch" (di.path ++ sfx)
  let m := outIdx.length + 2
  let rNames := (List.range m).map (3000600 + ·)
  let hpN := 3000600 + m - 1
  let compOf : List (Nat × Nat) → List NTy → Nat → Nat → List B → List B → List NTy → List B × List NTy := fun _ _ _ _ _ _ _ => ([], [])
  let _ := compOf
  -- the components after the result, in argument order
  let mut compTys : List NTy := []
  let mut outJ := 0
  let mut cellJ := 0
  let mut order : List (Bool × Nat) := []   -- (closure?, index)
  for k in [0:args.length] do
    if kinds.getD k false then
      order := order ++ [(true, cellJ)]
      compTys := compTys ++ [envTys.getD cellJ Noema.Ty.unit]
      cellJ := cellJ + 1
    else if isOut.getD k false then
      order := order ++ [(false, outJ)]
      -- a dead in-out iterator comes back lifted (its final state is dropped)
      let vt := vtys.getD k Noema.Ty.unit
      compTys := compTys ++ [if deadIter.getD k false then
        (match vt with | .adt "rust.std.h.Iter" [t] => .adt "rust.std.h.IterH" [heapTy, t] | t => t) else vt]
      outJ := outJ + 1
  if order.length != mutArgs.length then refuse "call:mut-reference-argument" (di.path ++ ": in-out arguments")
  if lazy then
    let keep := (order.zip mutArgs).filter (fun (o, _) => !o.1) |>.map (·.2)
    let outsTys := (order.zip compTys).filter (fun (o, _) => !o.1) |>.map (·.2)
    let outsVars := (order.filter fun o => !o.1).map fun (_, j) => B.var (3000601 + j)
    let cids := (List.range s).map fun j => B.var (3000400 + 2 * j)
    let body : B := allocChain news 0 (B.var hl) fun _ =>
      B.caseOf mexp [(rNames,
        B.con (tupleName (outsVars.length + 2 + s)) (dt :: outsTys ++ [heapTy] ++ (List.replicate s Noema.Ty.u64)) 0
          (B.var 3000600 :: outsVars ++ [B.var hpN] ++ cids))]
    pure { expr := body, comps := keep ++ [[(⟨hl, []⟩, id)]] ++ lazySlots.map fun i => [(⟨x.pseudoBase + i, []⟩, id)] }
  else
  let body : B := allocChain news 0 (B.var hl) fun _ =>
    B.caseOf mexp [(rNames,
      readChain gets 0 (B.var hpN) fun envs h3 =>
        B.con (tupleName (order.length + 2)) (dt :: compTys ++ [heapTy]) 0
          (B.var 3000600 :: (order.map fun (isC, j) => if isC then envs.getD j (B.var 0) else B.var (3000601 + j)) ++ [h3]))]
  pure { expr := body, comps := mutArgs ++ [[(⟨hl, []⟩, id)]] }

def callTr (x : BCtx) (func : Operand) (args : List Operand) (res : Resolution) (destTy : Option NTy := none)
    (destLoc : Option Nat := none) (deadAfter : Nat → Bool := fun _ => false) : Tr Plan := do
  -- the in-out arguments: `&mut` operands, each a local
  let fmPos : List Bool := match res with
    | .item d _ =>
      -- the generated cell operations take their closure as a plain arrow
      if ((x.t.cv.def? d).bind fun di => if di.cls == 2 || di.cls == 3 then heapOp? di.display else none).isSome then []
      else if ((x.t.cv.def? d).map fun di => x.t.w.models.contains (defName di)).getD false then []
      else ((x.t.cv.def? d).map (calleeFnMut x.t)).getD []
    | _ => []
  let mutArgs ← ((args.zipIdx).filterMapM fun (o, k) => do
    let ty ← opTy x o
    let fmk := fmPos.getD k false
    let kind1 := match x.ty? (callableTy x ty) with
      | some (.closure cd a) => closureKind? x.t cd a == some 1
      | _ => false
    if fmk || ((isOutTy x.t ty || consumedBack x o) && !kind1) || (kind1 && !fmk) then
      let tr : B → B := if fmk then sndOf else id
      match o with
      | .move p | .copy p =>
        if p.projs.isEmpty then pure (some [(if isMutRef x.t ty then Place.mk p.loc [.deref] else Place.mk p.loc [], tr)])
        else refuse "call:mut-reference-argument" "not a local"
      | _ => if fmk then pure (some []) else refuse "call:mut-reference-argument" "not a local"
    else pure none)
  let hcomp : List (List (Place × (B → B))) := match x.hLoc with | some h => [[(⟨h, []⟩, id)]] | none => []
  let hArg : List B := match x.hLoc with | some h => [B.var h] | none => []
  let plain (e : B) : Plan :=
    { expr := e, comps := mutArgs }
  -- a call of something that threads the heap: the heap goes in last and comes out last
  let threaded (e : B) : Plan :=
    { expr := e, comps := (mutArgs) ++ hcomp }
  let closureCall (f : Nat) (self tupled : Operand) : Tr Plan := do
    match x.ty? f with
    | some (.param i _) =>
      -- a call of a parameter bounded by `Fn*`: an arrow, or for `FnMut` the pair of code and state
      match x.t.fnBounds.find? (·.param == i) with
      | none => refuse "call:generic-unresolved" "parameter with no closure bound"
      | some b =>
        let fv ← opTr x self
        let tv ← opTr x tupled
        let n := b.ins.length
        if b.kind == 0 then
          let e : B := if n == 0 then B.appN fv [B.lit (.lit .unit)]
            else B.caseF tv [(n, fun ns => B.appN fv (ns.map B.var))]
          pure (plain e)
        else
          let out ← tyTr x.t 64 b.out
          let pairTy ← tyTr x.t 64 f
          let (codeTy, stTy) := match pairTy with
            | .adt _ [c, s] => (c, s)
            | _ => (Noema.Ty.unit, Noema.Ty.unit)
          let e : B := B.caseF fv [(2, fun cs =>
            let code := B.var (cs.getD 0 0)
            let st := B.var (cs.getD 1 0)
            let call := if n == 0 then B.appN code [st, B.lit (.lit .unit)]
              else B.caseF tv [(n, fun ns => B.appN code (st :: ns.map B.var))]
            B.caseF call [(2, fun rs =>
              B.con (tupleName 2) [out, pairTy] 0
                [B.var (rs.getD 0 0), B.con (tupleName 2) [codeTy, stTy] 0 [code, B.var (rs.getD 1 0)]])])]
          pure (plain e)
    | _ =>
    if thrCallable x f then do
      -- a call of a thread computation: in a thread, the rest of the block is its continuation; outside every
      -- thread, it runs to its end (`runMain`)
      let fv ← opTr x self
      let tv ← opTr x tupled
      let n := (calleeArity x (derefAll x 4 f)).getD 0
      let app : B := if n == 0 then B.appN fv [B.lit (.lit .unit)]
        else B.caseF tv [(n, fun ns => B.appN fv (ns.map B.var))]
      if x.thr then pure { expr := app, cps := true } else
      if (← thrAnswer x f).fmt != Noema.Ty.unit.fmt then refuse "call:thread-value" "a shared function that answers a value" else
      let some hl := x.hLoc | refuse "call:heap-unthreaded" "a call of a shared function"
      pure { expr := runMain app (B.var hl), comps := hcomp }
    else
    match calleeArity x f with
    | some n =>
      let fv ← opTr x self
      let tv ← opTr x tupled
      let cloH := match x.ty? f with | some (.closure cd _) => closureHeap x.t cd | _ => false
      if cloH && x.hLoc.isNone then refuse "call:heap-unthreaded" "closure" else
      let hs : List B := if cloH then hArg else []
      let hc : List (List (Place × (B → B))) := if cloH then hcomp else []
      let isMutClo := match x.ty? f with | some (.closure cd ca) => closureKind? x.t cd ca == some 1 | _ => false
      -- an `FnMut` closure value is its environment: the code is applied to it
      let fn ← match x.ty? f with
        | some (.closure cd ca) => if isMutClo then closureCode x cd ca else pure fv
        | _ => pure fv
      let lead : List B := if isMutClo then [fv] else []
      let e : B := if n == 0 then B.appN fn (lead ++ [B.lit (.lit .unit)] ++ hs)
        else B.caseF tv [(n, fun ns => B.appN fn (lead ++ ns.map B.var ++ hs))]
      match x.ty? f with
      | some (.closure ccd cargs) =>
        if closureKind? x.t ccd cargs == some 1 then
          let selfLoc ← match self with
            | .move p | .copy p => if p.projs.isEmpty then pure p.loc else refuse "call:closure-shape" "callee place"
            | _ => refuse "call:closure-shape" "callee operand"
          pure { expr := e, comps := [[(⟨selfLoc, [.deref]⟩, id)]] ++ hc }
        else pure { expr := e, comps := (mutArgs) ++ hc }
      | _ => pure (plain e)
    | none => refuse "call:closure-shape" "callee type"
  match res with
  | .item d targs =>
    let di0 ← (x.t.cv.def? d).elim (refuse "type:unbound") pure
    let di1 := (iterMutRetarget? x di0 args).getD di0
    -- an effect item with a model is called as a model is: its spine carries the host effects it performs (WG-6519)
    let di := if di1.cls == 3 && x.t.w.models.contains (defName di1) then { di1 with cls := 2 } else di1
    match aliasHome? x res args with
    | some h => do
      -- the returned `&mut` is a place of the argument: its value is that place's
      pure { expr := ← readPlace x h, comps := [] }
    | none =>
    match ← thrCallTr? x di targs args destTy with
    | some p => pure p
    | none =>
    -- a call resolved to the body of a closure: `Fn*::call*(&f, (a, b))`
    if di.kind == 30 && args.length == 2 then
      let sty ← opTy x (args.headD (.runtimeCheck 0))
      let cty := (pointee? x.t sty).getD sty
      closureCall cty (args.headD (.runtimeCheck 0)) (args.getD 1 (.runtimeCheck 0))
    else
    -- a mutex is classed with the effects by the exporter; its operations are heap operations
    match (if di.cls == 3 && (heapOp? di.display).isSome then 2 else di.cls) with
    | 3 => refuse "call:effect-item" di.path
    | 4 => refuse "call:foreign" di.path
    | _ =>
      if di.kind == 16 then refuse "call:unknown-callee" ("constructor " ++ di.path) else
      if !freezeArgs x targs then refuse "call:instantiation-interior-mutable" di.path else
      -- an item called with a closure that writes its captures, or with an iterator that holds one, has a heap-threading
      -- model `<item>@heap` (`NAMING.md`).  The environment of each such closure lives in a cell of the heap while the item
      -- runs; its final value comes out of the cell and is assigned to the captured places.
      let vtys : List NTy := args.map fun o =>
        match (opTy x o >>= fun i => valTyIx x.t 64 i) with | .ok t => t | .error _ => Noema.Ty.unit
      let kinds ← args.mapM fun o => do
        let ty ← opTy x o
        pure (match x.ty? (callableTy x ty) with
          | some (.closure cd a) => closureKind? x.t cd a == some 1
          | _ => false)
      let itersH := vtys.map fun t => t.fmt.startsWith "rust.std.h.IterH[" || t.fmt.startsWith "rust.std.h.IterHE["
      -- a closure that uses a cell is already a heap-threading function
      let heapClos ← args.mapM fun o => do
        let ty ← opTy x o
        pure (match x.ty? (callableTy x ty) with
          | some (.closure cd a) => closureKind? x.t cd a != some 1 && (closureHeap x.t cd || closureThr x.t cd)
          -- a function shared between threads, run on the calling thread (`thrBridge?`)
          | some (.ref false _) => thrCallable x ty
          -- a pointer of a type that threads the heap is a heap-threading function too
          | some (.fnPtr _ false _ tys) => (sigTr x.t 64 tys).toOption.any fun nt => x.t.w.heapPtrs.contains nt.fmt
          -- a cell operation as a function value (WG-6545)
          | some (.fnItem fd _) => ((x.t.cv.def? fd).map fun fdi => (fdi.cls == 2 || fdi.cls == 3) && (heapOp? fdi.display).isSome).getD false
          | _ => false)
      -- a function value that performs host effects, passed to a model, or an iterator that holds one (WG-6519): the
      -- model's `@eff` variant, whose functions perform the program's effects (`NAMING.md` "Effects")
      let argEffs ← args.mapM fun o => do pure (callableEffs x (← opTy x o))
      let useEff := di.cls == 2 && di.kind != 30 &&
        (argEffs.any (!·.isEmpty) || vtys.any (fun t => mentionsIterE t || mentionsIterHE t) ||
          (destTy.map fun t => mentionsIterE t || mentionsIterHE t).getD false)
      if useEff && !x.t.w.models.contains (defName di ++ "@eff") then refuse "call:effect-closure-model" di.path else
      if useEff && (kinds.any id || itersH.any id || heapClos.any id) then
        if x.t.w.models.contains (defName di ++ "@heap@eff") then
          heapCall x di targs args kinds heapClos vtys destTy mutArgs destLoc deadAfter true
        else refuse "call:effect-heap-closure" di.path else
      let sfx := if useEff then "@eff" else ""
      if di.cls == 2 && (kinds.any id || itersH.any id || heapClos.any id) && x.t.w.models.contains (defName di ++ "@heap") then
        heapCall x di targs args kinds heapClos vtys destTy mutArgs destLoc deadAfter
      else
      let es ← match (args.zipIdx).mapM (fun (o, k) => argOrStdFn x o (fmPos.getD k false)) with
        | .error e => if e.name == "call:fnmut-argument" || e.name == "call:heap-closure-argument" then refuse e.name di.path else .error e
        | .ok es => pure es
      -- a call that returns a `&mut` derived from an argument, or a value that holds one: its model returns the pair
      -- `(referent, back)` (`NAMING.md`); `back` is kept for the writes through the result (`assignWF`)
      let backIdx : Option Nat := match destLoc with
        | some dl => (List.range x.slots.size).find? fun i => (x.slots[i]?).any fun s => s.kind == 1 && s.dest == dl
        | none => none
      if let some bi := backIdx then
        let some sl := x.slots[bi]? | refuse "call:returned-reference" di.path
        let some dt := destTy | refuse "call:returned-reference" (di.path ++ ": result type")
        let atys ← args.mapM fun o => do valTyIx x.t 64 (← opTy x o)
        let flags ← args.mapM fun o => do
          let ty ← opTy x o
          let k1 := match x.ty? (callableTy x ty) with
            | some (.closure cd a) => closureKind? x.t cd a == some 1
            | _ => false
          pure ((isOutTy x.t ty || consumedBack x o) && !k1 || k1, match x.ty? ty with | some (.ref true _) => true | _ => false)
        let ents := (List.range args.length).filter fun k => (flags[k]?).any (·.1)
        let keep := ents.filter fun k => k != sl.argPos && (flags[k]?).any (·.2)
        let keptComps := ((ents.zip mutArgs).filter fun (k, _) => keep.contains k).map (·.2)
        let keptTys := keep.map fun k => atys.getD k Noema.Ty.unit
        let bkTy ← localTy x (x.pseudoBase + bi)
        let some e ← modelCall x di atys (some (NTy.tuple (dt :: bkTy :: keptTys))) es sfx targs
          | refuse "call:model-mismatch" (di.path ++ ": (referent, back)")
        pure { expr := e, comps := [[(⟨x.pseudoBase + bi, []⟩, id)]] ++ keptComps }
      else
      -- the expansion of `vec![..]`: the box of an array is the array, and the box becomes the vector
      if di.display == "std::boxed::Box::<T>::new_uninit" then
        match targs with
        | .ty a :: _ =>
          match x.ty? a with
          | some (.array e _) => pure (plain (B.prim (.arrEmpty (← x.tyOf e)) []))
          | _ => refuse "call:vec-literal" "box of a non-array"
        | _ => refuse "call:vec-literal" "type argument"
      else if di.display == "std::boxed::box_assume_init_into_vec_unsafe" then
        match es with
        | [b] => pure (plain b)
        | _ => refuse "call:vec-literal" "arguments"
      else
      match (if di.cls == 2 || di.cls == 3 then heapOp? di.display else none) with
      | some ho =>
        -- an operation on a cell: the definition generated for the content type (Heap.lean)
        if x.hLoc.isNone then refuse "call:heap-unthreaded" di.path else
        let k ← match ho.ty with
          | some tn => atomicKeyOf tn
          | none =>
            let tyArg ← (targs.findSome? fun g => match g with | .ty t => some t | _ => none).elim
              (refuse "call:cell-operation" di.path) pure
            cellKeyOf x.t ho.kind tyArg
        pure (threaded (applyArgs (B.ref (cellOpName ho.op k.key) []) ((if es.isEmpty then [B.lit (.lit .unit)] else es) ++ hArg)))
      | none =>
      -- `drop(guard)` releases the borrow of its cell, as the drop of a guard does (a model of `mem::drop` is the identity)
      let guardRel ← if di.display == "std::mem::drop" && args.length == 1 then do
          let aty ← opTy x (args.headD (.runtimeCheck 0))
          match x.ty? aty with
          | some (.adt gd ga) =>
            match ((x.t.cv.def? gd).bind fun gi => guardDrop? gi.path), ga.reverse.findSome? (fun g => match g with | .ty t => some t | _ => none) with
            | some (kind, op), some tyArg => pure (some (kind, op, tyArg))
            | _, _ => pure none
          | _ => pure none
        else pure none
      if let some (kind, op, tyArg) := guardRel then
        match x.hLoc with
        | none => refuse "call:heap-unthreaded" "drop of a guard"
        | some hl =>
          let k ← cellKeyOf x.t kind tyArg
          let g ← opTr x (args.headD (.runtimeCheck 0))
          pure (threaded (B.con (tupleName 2) [Noema.Ty.unit, heapTy] 0
            [B.lit (.lit .unit), B.appN (B.ref (cellOpName op k.key) []) [g, B.var hl]]))
      else
      let ts ← gargsTr x.t 64 targs
      let isH := x.t.w.heapBodies.contains di.path
      if isH && x.hLoc.isNone then refuse "call:heap-unthreaded" di.path else
      let atys ← args.mapM fun o => do valTyIx x.t 64 (← opTy x o)
      -- a `generic_array` item whose model takes the length that Rust carries in the type `N`
      let (es, atys) ← match lengthArgIx? di.path with
        | some k =>
          match targs[k]? with
          | some (.ty n) => match typenumVal? x.t 64 n with
            | some v => pure (B.lit (IntRules.lit .u64 v) :: es, Noema.Ty.u64 :: atys)
            | none => refuse "call:typenum-length" (di.path ++ " at " ++ showTy x.t 6 n)
          | _ => refuse "call:typenum-length" di.path
        | none => pure (es, atys)
      -- an item that reads the stated inputs: its model takes the heap's `Inputs` last, and the heap is not changed
      if inputItem? di.display then
        let some hl := x.hLoc | refuse "call:heap-unthreaded" di.path
        let inp := B.app (B.ref "rust.heap.inputs" []) (B.var hl)
        match ← modelCall x di (atys ++ [inputsTy]) destTy (es ++ [inp]) "" targs with
        | some e => return plain e
        | none => refuse "call:model-mismatch" (di.path ++ ": the stated input's model")
      -- the blanket `impl<I: Iterator> IntoIterator for I` gives the iterator itself (`for _ in 0..n` keeps the range)
      if di.path == "core::iter::traits::collect::{impl#0}::into_iter" && es.length == 1 &&
          (atys.map (·.fmt)) == (destTy.toList.map (·.fmt)) then
        return plain (es.headD (B.lit (.lit .unit)))
      let viaModel ← if di.cls == 2 && !isH then modelCall x di atys destTy es sfx targs else pure none
      match viaModel with
      | some e => pure (plain e)
      | none =>
      let callee : B :=
        match (if di.cls == 2 then instanceName x.t (defName di) targs else none) with
        | some inst => if x.t.instances.contains inst then B.ref inst [] else B.ref (defName di) ts
        | none => B.ref (defName di) ts
      if isH then pure (threaded (applyArgs callee ((if es.isEmpty then [B.lit (.lit .unit)] else es) ++ hArg))) else
      pure (plain (applyArgs callee es))
  | .closure =>
    -- `Fn::call(&f, (a, b))`, `FnMut::call_mut(&mut f, (a, b))`, `FnOnce::call_once(f, (a, b))`
    let fty ← opTy x func
    match x.ty? fty with
    | some (.fnItem _ targs) =>
      match targs.head?, args with
      | some (.ty f), [self, tupled] => closureCall f self tupled
      | _, _ => refuse "call:closure-shape" "arguments"
    | _ => refuse "call:closure-shape" "callee operand"
  | .fnPointer =>
    let f ← opTr x func
    let es ← args.mapM (opTr x)
    -- a pointer of a type that threads the heap takes the heap last and gives it back last
    let fty ← opTy x func
    let heapPtr : Bool := match x.ty? fty with
      | some (.fnPtr _ false _ tys) => (sigTr x.t 64 tys).toOption.any fun nt => x.t.w.heapPtrs.contains nt.fmt
      | _ => false
    if heapPtr then
      if x.hLoc.isNone then refuse "call:heap-unthreaded" "a call through a function pointer that threads the heap" else
      pure (threaded (applyArgs f ((if es.isEmpty then [B.lit (.lit .unit)] else es) ++ hArg)))
    else pure (plain (applyArgs f es))
  | .generic d _ =>
    let isFnCall := ((x.t.cv.def? d).map (·.path.startsWith "core::ops::function::")).getD false
    match args with
    | [self, tupled] =>
      if isFnCall then
        let sty ← opTy x self
        closureCall ((pointee? x.t sty).getD sty) self tupled
      else refuse "call:generic-unresolved" (((x.t.cv.def? d).map (·.path)).getD "")
    | _ => refuse "call:generic-unresolved" (((x.t.cv.def? d).map (·.path)).getD "")
  | .virtual_ d _ targs => do
    let isFnCall := ((x.t.cv.def? d).map (·.path.startsWith "core::ops::function::")).getD false
    if isFnCall then
      match args with
      | [self, tupled] =>
        let sty ← opTy x self
        closureCall ((pointee? x.t sty).getD sty) self tupled
      | _ => refuse "call:virtual" "a call of a closure object"
    else
    let (e, anyH) ← virtualTr x d targs args destTy
    -- implementations that thread the heap take it last and give it back last
    pure (if anyH then threaded e else plain e)
  | .intrinsic d _ => refuse "call:intrinsic" (((x.t.cv.def? d).map (·.path)).getD "")
  | .shim k d _ => refuse "call:shim" s!"{k} {((x.t.cv.def? d).map (·.path)).getD ""}"
  | .unknown => refuse "call:unknown-callee"

def termTr (x : BCtx) (live : Array Nat) (ret : NTy) : TermKind → Tr B
  | .goto b => jump x live b
  | .switchInt d targets other => do
    let ty ← opTy x d
    let e ← opTr x d
    let jo ← jump x live other
    let arms ← targets.mapM fun (v, b) => do
      pure (← switchTest x ty 3000001 v, ← jump x live b)
    pure (B.bind 3000001 e (arms.foldr (fun (c, j) acc => B.ite c j acc) jo))
  | .unwindResume | .unwindTerminate _ => pure (B.fail ret "unwind")
  | .return_ =>
    let r : B := match x.outLocals with
      | [] => B.var 0
      | os => B.con (tupleName (os.length + 1)) (x.retTy :: x.outTys) 0 (B.var 0 :: os.map B.var)
    -- in a thread computation the step ends by going on with the continuation
    match x.thr, x.hLoc with
    | true, some hl => pure (stepSome (B.app (B.var kVar) r) (B.var hl))
    | _, _ => pure r
  | .unreachable => pure (B.fail ret "entered unreachable code")
  | .drop p target _ _ => do
    let ty ← placeTy x p
    let guardOf : Option (String × String × Nat) :=
      match x.ty? ty with
      | some (.adt d a) =>
        match x.t.cv.def? d with
        | some di =>
          match guardDrop? di.path with
          | some (kind, op) => (a.reverse.findSome? fun g => match g with | .ty t => some t | _ => none).map (kind, op, ·)
          | none => none
        | none => none
      | _ => none
    match guardOf with
    | some (kind, op, tyArg) =>
      -- the guard releases its borrow: the flag of its cell goes back
      match x.hLoc with
      | none => refuse "call:heap-unthreaded" "drop of a guard"
      | some hl =>
        let k ← cellKeyOf x.t kind tyArg
        let g ← readPlace x p
        let j ← jump x live target
        pure (B.bind hl (B.appN (B.ref (cellOpName op k.key) []) [g, B.var hl]) j)
    | none =>
      if needsDrop x 6 ty then refuse "term:drop-impl" else jump x live target
  | .call func args dest target _ _ res => do
    let destTy : Option NTy := match (placeTy x dest) with
      | .ok ty => (match valTyIx x.t 64 ty with | .ok t => some t | .error _ => none)
      | .error _ => none
    -- a local is dead after the call when the block the call returns to does not take it
    let deadAfter : Nat → Bool := fun l => match target with
      | some t => ((live.getD t 0) >>> l) % 2 == 0
      | none => true
    let plan ← callTr x func args res destTy (if dest.projs.isEmpty then some dest.loc else none) deadAfter
    -- in a thread computation, a call of a thread computation ends the step: the rest of the block is a new step,
    -- given the call's answer
    let finish : B → Tr B := fun after => do
      let blocked : B → B := fun e => match plan.block with
        | some c => B.ite c stepNone e
        | none => e
      if !plan.cps then return blocked (B.bind 3000000 plan.expr after) else
      let some hl := x.hLoc | refuse "call:heap-unthreaded" "a thread computation"
      if !plan.comps.isEmpty then refuse "call:thread-inout" "a thread computation with in-out arguments" else
      let some rt := destTy | refuse "call:thread-value" "result type"
      pure (blocked (stepSome (B.app plan.expr (B.fnNamed 3000000 rt thrTy (thStep (B.fnNamed hl heapTy stepTy after))))
        (B.var hl)))
    match target with
    | none => finish (B.fail ret "a call that does not return returned")
    | some t => do
      let j0 ← jump x live t
      let sy ← syncCells x args
      let j := sy j0
      if plan.comps.isEmpty then
        let w ← assignW x dest (B.var 3000000)
        finish (w j)
      else
        -- the result is the tuple of the declared result and one value per in-out component
        let nms := (List.range (plan.comps.length + 1)).map (3000010 + ·)
        let w0 ← assignW x dest (B.var 3000010)
        let ws ← (plan.comps.zipIdx.mapM fun (asgs, i) =>
          asgs.mapM fun (pl, f) => do
            if pl.loc == 0 && false then pure id else assignW x pl (f (B.var (3000011 + i))))
        -- a result that is written through a `back` is assigned after the `back` itself has been
        let inner : B := if dest.projs.isEmpty && !(x.backsOf.getD dest.loc []).isEmpty
          then (ws.flatten).foldr (fun w acc => w acc) (w0 j)
          else w0 ((ws.flatten).foldr (fun w acc => w acc) j)
        finish (B.caseOf (B.var 3000000) [(nms, inner)])
  | .tailCall _ _ _ => refuse "term:tail-call"
  | .assert c expected msg target _ => do
    let e ← opTr x c
    let j ← jump x live target
    let cond : B := if expected then e else B.lift1 (fun v => .prim .boolNot [v]) e
    pure (B.ite cond j (B.fail ret (assertText msg)))
  | .yield | .coroutineDrop => refuse "term:coroutine"
  | .falseEdge r _ => jump x live r
  | .falseUnwind r _ => jump x live r
  | .inlineAsm _ _ _ => refuse "term:inline-asm"

def stmtTr (x : BCtx) : StmtKind → Tr (B → B)
  | .assign p rv => do
    let dt ← placeTy x p
    let v ← rvTr x dt rv
    assignW x p v
  | .setDiscriminant _ _ => refuse "stmt:set-discriminant"
  | .copyNonoverlapping _ _ _ => refuse "stmt:copy-nonoverlapping"
  | _ => pure id

/-! ## Bodies -/

structure Out where
  refusals : List Refusal := []
  defs : List (DefId × DefDecl) := []

def collect {α : Type} (rs : List (Tr α)) : List Refusal × List α :=
  rs.foldr (fun r (es, vs) => match r with | .error e => (e :: es, vs) | .ok v => (es, v :: vs)) ([], [])

def blockDef (x : BCtx) (live : Array Nat) (ret : NTy) (b : Nat) : List Refusal × Option (DefId × DefDecl) :=
  match x.blocks[b]? with
  | none => ([], none)
  | some blk =>
    let ls := bitsToList (live.getD b 0) (x.locals.size + (if x.hLoc.isSome then 1 else 0) + x.slots.size)
    let (e1, ws) := collect (blk.stmts.map fun s => stmtTr x s.kind)
    let tm := termTr x live ret blk.term.kind
    let (e2, tms) := collect [tm]
    let (e3, tys) := collect (ls.map (localTy x))
    let errs := e1 ++ e2 ++ e3
    match tms, errs with
    | [t], [] =>
      let inner0 : B := ws.foldr (fun w acc => w acc) t
      -- a block of a thread computation is one step: given its live locals and the continuation
      let (inner, ret) : B × NTy := match x.thr, x.hLoc with
        | true, some hl =>
          (B.fnNamed kVar (thrKTy x.kArg) thrTy (thStep (B.fnNamed hl heapTy stepTy inner0)), .arrow (thrKTy x.kArg) [] thrTy)
        | _, _ => (inner0, ret)
      let (dom, body) : NTy × B :=
        match ls, tys with
        | [], _ => (.unit, B.fn .unit ret inner x.effs)
        | [l], [ty] => (ty, B.fnNamed l ty ret inner x.effs)
        | _, _ =>
          let tup := NTy.tuple tys
          (tup, B.fn tup ret (B.caseOf (B.var 2000000) [(ls, inner)]) x.effs)
      ([], some (bbName x b, { params := x.nTparams, ty := .arrow dom x.effs ret, body := B.close body }))
    | _, _ => (errs, none)

/-- Curried function expression over `args` (name, type), with `ret` the final result type; the innermost function
may perform `effs`. -/
def entryFn (args : List (Nat × NTy)) (ret : NTy) (inner : B) (effs : List String := []) : B :=
  match args with
  | [] => B.fn .unit ret inner effs
  | _ =>
    let rec go : List (Nat × NTy) → B
      | [] => inner
      | (n, t) :: rest =>
        let cod := curryTy (rest.map (·.2)) ret effs
        match rest with
        | [] => B.fnNamed n t ret (go rest) effs
        | _ => B.fnNamed n t cod (go rest)
    go args

def isFnKind (k : Nat) : Bool := k == 11 || k == 16 || k == 17 || k == 30
def isConstKind (k : Nat) : Bool := k == 12 || k == 18 || k == 23 || k == 24

/-- Translate one body into its definitions, with every refusal found. -/
def translateBodyAt (t0 : TCtx) (b : Body) (path : String) (thr : Bool := false) : Out :=
  let t : TCtx := { t0 with fnBounds := t0.w.boundsFor t0.cv path b.generics.preds }
  let k := b.kind.val
  -- the thread form of a named function is `<path>@thr` (a closure of a thread body has only its thread form)
  let bpath := if thr && k != 30 then path ++ "@thr" else path
  let x0 : BCtx :=
    { t, body := b, path := bpath, nTparams := b.generics.parentCount + b.generics.params.length,
      locals := b.locals.toArray, blocks := b.blocks.toArray, isClosure := k == 30,
      effs := if thr then [] else t0.w.effs.getD path [], thr }
  if thr && !(t0.w.effs.getD path []).isEmpty then
    { refusals := [⟨"call:effect-thread", "a thread body that performs host effects"⟩] }
  else if thr && isConstKind k then { refusals := [⟨"item:const-heap", path⟩] }
  else
  if !(isFnKind k || isConstKind k) then
    { refusals := [⟨(if k == 14 || k == 15 then "item:static" else "item:coroutine-body" ), path⟩] }
  else
    match (x0.locals[0]?).map (·.ty) with
    | none => { refusals := [⟨"item:local-type", path⟩] }
    | some rt =>
      match x0.tyOf rt with
      | .error e => { refusals := [e] }
      | .ok ret0 =>
        let isH := thr || t.w.heapBodies.contains path
        let hLoc : Option Nat := if isH then some x0.locals.size else none
        -- a closure that runs on a thread gives nothing back through its environment: it is moved into the thread
        -- (a spawned or scoped closure) or shared (`dyn Fn`); a write through a captured `&mut` is refused below
        let outParams := ((List.range b.argCount).map (· + 1)).filter fun l =>
          !(thr && k == 30 && l == 1) &&
          match x0.locals[l]? with | some lc => isOutTy t lc.ty | none => false
        let envInout : Bool := thr && k == 30 &&
          (match (x0.locals[1]?).bind (fun lc => x0.ty? (match x0.ty? lc.ty with | some (.ref _ e) => e | _ => lc.ty)) with
           | some (.closure _ a) => ((closureUpvars? t a).getD []).any (isOutTy t)
           | _ => false)
        if envInout then { refusals := [⟨"call:thread-inout", "a thread closure that captures a `&mut`"⟩] } else
        -- a step of a thread takes the heap afresh: it is not passed from block to block
        let outLocals := outParams ++ (if thr then [] else hLoc.toList)
        let guards := (List.range x0.locals.size).filter fun l =>
          match (x0.locals[l]?).bind (fun lc => x0.ty? lc.ty) with
          | some (.adt d _) => ((t.cv.def? d).map fun di => (guardDrop? di.path).isSome).getD false
          | _ => false
        let seen := reachable x0.blocks
        let blocks := (List.range x0.blocks.size).filter fun i => seen.getD i false
        let (slots, carry, backsOf, cellErrs) := analyseCells { x0 with hLoc } blocks
        -- a value that holds a closure in a lazy iterator, or that a call derived from a borrowed argument with a `back`,
        -- is not a returned reference
        let (homes, fieldHomes, aliasErrs0) := analyseRefs x0 blocks (fun l => !(carry.getD l []).isEmpty || !(backsOf.getD l []).isEmpty)
        let aliasErrs := aliasErrs0 ++ cellErrs
        let pseudoBase := x0.locals.size + (if isH then 1 else 0)
        -- the cell ids are read wherever a value that holds their closures is read, and made by the call that makes them
        let xr : List Nat → List Nat := fun rs =>
          if slots.isEmpty then [] else
          rs.foldl (fun acc l => (carry.getD l []).foldl (fun a s => if a.contains (pseudoBase + s) then a else a ++ [pseudoBase + s]) acc) []
        let kl : Nat → List Nat := fun d =>
          if slots.isEmpty then [] else
          (List.range slots.size).filter (fun i => (slots[i]?).any (·.dest == d)) |>.map (pseudoBase + ·)
        -- writing a local that borrows a place (or holds borrowed fields) also reads the place it writes through to
        let direct : Nat → List Nat := fun l =>
          (match (homes[l]?).bind id with
            | some (.place h) => placeReads h
            | some (.cell _ i) => [i]
            | none => []) ++ ((backsOf.getD l []).flatMap fun s => (pseudoBase + s) :: (slots[s]?).elim [] fun sl => placeReads sl.tgt) ++ ((fieldHomes.getD l []).flatMap fun (e : Option Nat × Nat × Nat × Place) => placeReads e.2.2.2)
        let wrr : Nat → List Nat := fun l => Id.run do
          let mut seenL : List Nat := []
          let mut work := direct l
          for _ in [0:8] do
            match work with
            | [] => break
            | m :: rest =>
              work := rest
              if !seenL.contains m then
                seenL := m :: seenL
                work := direct m ++ work
          return seenL
        match liveIn wrr xr kl outLocals guards x0.blocks with
        | none => { refusals := [⟨"item:liveness", path⟩] }
        | some live =>
          let xh : BCtx := { x0 with hLoc }
          let (e0, outTys) := collect (outLocals.map (localTy xh))
          let x : BCtx := { x0 with homes, fieldHomes, outLocals, outTys, retTy := ret0, hLoc, slots, carry, backsOf, pseudoBase := (if slots.isEmpty then 0 else pseudoBase) }
          let ret : NTy := match outTys with | [] => ret0 | _ => NTy.tuple (ret0 :: outTys)
          let x := { x with retTy := ret0, kArg := ret }
          let results := blocks.map (blockDef x live (if thr then stepTy else ret))
          let errs := aliasErrs ++ e0 ++ results.flatMap (·.1)
          let defs := results.filterMap (·.2)
          let argLocals := (List.range b.argCount).map (· + 1)
          let (e4, atys) := collect (argLocals.map fun l => do pure (l, ← localTy x l))
          let entryArgs := (if k == 30 && b.argCount == 1 then atys ++ [(2000002, Noema.Ty.unit)]
              else if atys.isEmpty && hLoc.isSome then [(2000003, Noema.Ty.unit)] else atys) ++
            (if thr then [(kVar, thrKTy ret)] else match hLoc with | some h => [(h, heapTy)] | none => [])
          let entryRet := if thr then thrTy else ret
          let entryTy := curryTy (entryArgs.map (·.2)) entryRet x.effs
          let allErrs := errs ++ e4 ++ (if isH && isConstKind k then [⟨"item:const-heap", path⟩] else [])
          match allErrs with
          | [] =>
            let first := match jumpRaw x live 0 with
              | .ok j => if thr then B.app j (B.var kVar) else j
              | .error _ => B.fail entryRet "bad entry"
            let body : B := if isConstKind k then first else entryFn entryArgs entryRet first x.effs
            let ty := if isConstKind k then ret else entryTy
            let closed := B.close body
            -- a local that is used where no value of it is live: an incomplete rule, refused rather than emitted
            let all := (defName { kind := k, cls := 0, crate := t.cv.name, path := bpath, display := path },
                { params := x.nTparams, ty, body := closed : DefDecl }) :: defs
            if all.any (fun (_, d) => (d.body.fmt.splitOn "#1000000000").length > 1) then
              { refusals := [⟨"item:unbound-local", path⟩] }
            else { defs := all }
          | _ => { refusals := allErrs }

def translateBody (t0 : TCtx) (b : Body) : Out :=
  let path := (t0.cv.def? b.def_).map (·.path) |>.getD "<unknown>"
  -- a thread body (WG-6545): a closure is only a thread computation; a named function is translated both ways
  if t0.w.thrBodies.contains path then
    let o1 := translateBodyAt t0 b path true
    if b.kind.val == 30 then o1 else
    let o0 := translateBodyAt t0 b path false
    match o0.refusals ++ o1.refusals with
    | [] => { defs := o0.defs ++ o1.defs }
    | rs => { refusals := rs }
  else translateBodyAt t0 b path

/-- The name of the promoted body `idx` of the body of the def `owner`: a nullary definition of its own. -/
def promotedPath (t : TCtx) (owner : Nat) (idx : Nat) : Option String :=
  (t.cv.def? owner).map fun di => di.path ++ "::{promoted#" ++ toString idx ++ "}"

/-- Translate a promoted body (the value of a promoted constant: the borrowed temporary of `&[1, 2, 3]` and the like).
It is a constant of its owner: same generics, no arguments. -/
def translatePromoted (t : TCtx) (pb : PromotedBody) : Out :=
  match t.cv.def? pb.owner, (t.w.body.get? ((t.cv.def? pb.owner).map (·.path) |>.getD "")) with
  | some di, some l =>
    match (t.w.crates[l.crate]?).bind fun cv => (cv.bodies[l.idx]?) with
    | some ob =>
      let b : Body :=
        { def_ := pb.owner, kind := ⟨12, by decide⟩, sig := none, generics := ob.generics, span := ob.span,
          argCount := pb.argCount, locals := pb.locals, debug := pb.debug, blocks := pb.blocks }
      translateBodyAt t b (di.path ++ "::{promoted#" ++ toString pb.index ++ "}")
    | none => { refusals := [⟨"item:no-signature", di.path⟩] }
  | _, _ => { refusals := [⟨"item:no-signature", "promoted owner"⟩] }

end RustTranslate
