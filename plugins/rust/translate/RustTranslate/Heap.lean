import RustTranslate.Fn
import RustTranslate.Cells
/-!
# The heap of cells (WG-6441)

The heap part of the memory model (docs/design/rust-memory-model.md).  `Cell<T>` and `RefCell<T>` are ids of cells; the
cells live in one value, the heap, threaded as the last parameter and the last result component of every body that uses
one.  The heap is a record of arrays, one array per cell content type found in the workspace; every operation on a cell
is a definition generated here for one content type: the same rule for every type, stated once.

* `Cell<T>`: the content is a `T`.
* `RefCell<T>`: the content is `(T, flag)`; `flag` is 0 when free, `n > 0` for `n` live `Ref` guards, `-1` for a live
  `RefMut` guard.  `borrow` fails (the panic of `BorrowError`) when the flag is negative, `borrow_mut` fails (the panic
  of `BorrowMutError`) when it is not 0, and dropping a guard releases it, exactly as Rust does.
* A guard is the id of its cell.  `Rc<T>` and `Arc<T>` are `T` (see `Ty.lean`): all the sharing is in the cells.
-/
namespace RustTranslate
open Noema

/-- Every cell content type found in the type tables of the workspace, in key order (the atomics by their integer type:
the `Atomic<T>` type of the tables names it too). -/
def collectCellKeys (w : World) : List CellKey := Id.run do
  let mut m : Std.HashMap String CellKey := {}
  for cv in w.crates do
    let c : TCtx := { w, cv }
    for t in cv.tys do
      match t with
      | .adt d a =>
        match cv.defs[d]? with
        | some di =>
          match cellKind? di.path with
          | some (kind, _) =>
            let last : Option Nat := a.foldl (fun r g => match g with | .ty t => some t | _ => r) none
            match last with
            | some ti =>
              match cellKeyOf c kind ti with
              | .ok k => m := m.insert k.key k
              | .error _ => pure ()
            | none => pure ()
          | none => pure ()
        | none => pure ()
      | _ => pure ()
  -- the environment of a closure that writes its captures, held in a cell while an item with a heap-threading model
  -- runs it: only the closure types that are passed to such an item
  for cv in w.crates do
    let c : TCtx := { w, cv }
    for b in cv.bodies do
      for blk in b.blocks do
        match blk.term.kind with
        | .call _ args _ _ _ _ (.item d _) =>
          match cv.defs[d]? with
          | some di =>
            if di.cls == 2 && w.models.contains ("rust.std." ++ di.path ++ "@heap") then
              for o in args do
                match o with
                | .move p | .copy p =>
                  if p.projs.isEmpty then
                    let ty? := (b.locals[p.loc]?).map (·.ty)
                    let cl := match ty?.bind (cv.tys[·]?) with
                      | some (.ref _ t) => some t
                      | _ => ty?
                    match cl.bind fun t => (cv.tys[t]?).map (t, ·) with
                    | some (ti, .closure cd a) =>
                      if closureKind? c cd a == some 1 then
                        match cellKeyOf c "Cell" ti with
                        | .ok k => m := m.insert k.key k
                        | .error _ => pure ()
                    | _ => pure ()
                | _ => pure ()
          | none => pure ()
        | _ => pure ()
  -- the atomics named only by the items that act on them
  for n in ["bool", "u8", "u16", "u32", "u64", "usize", "i8", "i16", "i32", "i64", "isize"] do
    match atomicKeyOf n with
    | .ok k => if !m.contains k.key then m := m.insert k.key k
    | .error _ => pure ()
  return (m.toList.map (·.2)).toArray.qsort (fun a b => a.key < b.key) |>.toList

def heapDecl (ks : List CellKey) : TypeDecl :=
  { arity := 0, ctors := [⟨"Heap", ks.map (fun k => .array k.content) ++ [inputsTy]⟩] }

def borrowErrName : TypeId := "rust.std.core::cell::BorrowError"
def borrowMutErrName : TypeId := "rust.std.core::cell::BorrowMutError"
def resultName : TypeId := "rust.std.core::result::Result"

def poisonName : TypeId := "rust.std.std::sync::poison::PoisonError"
def orderingName : TypeId := "rust.std.core::sync::atomic::Ordering"

def heapTypes : List (TypeId × TypeDecl) :=
  [ (borrowErrName, ⟨0, [⟨"BorrowError", []⟩]⟩), (borrowMutErrName, ⟨0, [⟨"BorrowMutError", []⟩]⟩),
    (resultName, ⟨2, [⟨"Ok", [.tvar 0]⟩, ⟨"Err", [.tvar 1]⟩]⟩),
    (optionName, ⟨1, [⟨"None", []⟩, ⟨"Some", [.tvar 0]⟩]⟩),
    -- as `models/96_threads.nm` declares it (the thread models act on the same cells)
    (onceStName, ⟨1, [⟨"OnceEmpty", []⟩, ⟨"OnceBusy", []⟩, ⟨"OnceFull", [.tvar 0]⟩]⟩),
    (poisonName, ⟨1, [⟨"PoisonError", [.tvar 0]⟩]⟩),
    (orderingName, ⟨0, [⟨"Relaxed", []⟩, ⟨"Release", []⟩, ⟨"Acquire", []⟩, ⟨"AcqRel", []⟩, ⟨"SeqCst", []⟩]⟩) ]

namespace HeapDefs

def v (n : Nat) : B := B.var n
def i64 (n : Int) : B := B.lit (.lit (IntWidth.i64.lit (IntWidth.i64.wrap n)))
def def3 (params : List (Nat × NTy)) (ret : NTy) (body : B) : DefDecl :=
  { params := 0, ty := curryTy (params.map (·.2)) ret, body := B.close (entryFn params ret body) }

def idx (id : B) : B := B.lift1 (fun a => .prim (.iToInt .u64) [a]) id
def tup (ts : List NTy) (es : List B) : B := B.con (tupleName es.length) ts 0 es

/-- The heap with field `i` replaced by `f field_i`, from the case alternative that binds all `n` fields. -/
def withField (n i : Nat) (ns : List Nat) (f : B → B) : B :=
  B.con heapName [] 0 ((List.range n).map fun j => if j == i then f (v (ns.getD j 0)) else v (ns.getD j 0))

def alloc (ks : List CellKey) (k : CellKey) (i : Nat) : DefDecl :=
  def3 [(1, k.content), (2, heapTy)] (tuple2 .u64 heapTy)
    (B.caseF (v 2) [(ks.length + 1, fun ns =>
      let f := v (ns.getD i 0)
      tup [.u64, heapTy] [B.lift1 (fun a => .prim (.iOfInt .u64) [a]) (B.prim (.arrLen k.content) [f]),
        withField (ks.length + 1) i ns fun f => B.prim (.arrPush k.content) [f, v 1]])])

def read (ks : List CellKey) (k : CellKey) (i : Nat) : DefDecl :=
  def3 [(1, .u64), (2, heapTy)] k.content
    (B.caseF (v 2) [(ks.length + 1, fun ns => B.prim (.arrGet k.content) [v (ns.getD i 0), idx (v 1)])])

def write (ks : List CellKey) (k : CellKey) (i : Nat) : DefDecl :=
  def3 [(1, .u64), (2, k.content), (3, heapTy)] heapTy
    (B.caseF (v 3) [(ks.length + 1, fun ns =>
      withField (ks.length + 1) i ns fun f => B.prim (.arrSet k.content) [f, idx (v 1), v 2])])

def rd (k : CellKey) : B := B.appN (B.ref ("rust.heap.read@" ++ k.key) []) [v 1, v 2]
def wr (k : CellKey) (val : B) (h : B) : B := B.appN (B.ref ("rust.heap.write@" ++ k.key) []) [v 1, val, h]
/-- The value part of the content. -/
def valOf (k : CellKey) (content : B) : B :=
  if k.flagged then B.caseF content [(2, fun ns => v (ns.getD 0 0))] else content
def flagOf (content : B) : B := B.caseF content [(2, fun ns => v (ns.getD 1 0))]

/-- Write the value part, keeping the flag. -/
def valueWrite (k : CellKey) : DefDecl :=
  def3 [(1, .u64), (2, k.value), (3, heapTy)] heapTy
    (if k.flagged then
      B.appN (B.ref ("rust.heap.write@" ++ k.key) [])
        [v 1, tup [k.value, .i64] [v 2, flagOf (rd' k)], v 3]
     else B.appN (B.ref ("rust.heap.write@" ++ k.key) []) [v 1, v 2, v 3])
where rd' (k : CellKey) : B := B.appN (B.ref ("rust.heap.read@" ++ k.key) []) [v 1, v 3]

def valueRead (k : CellKey) : DefDecl :=
  def3 [(1, .u64), (2, heapTy)] k.value
    (valOf k (B.appN (B.ref ("rust.heap.read@" ++ k.key) []) [v 1, v 2]))

def opName (op : String) (k : CellKey) : String := cellOpName op k.key

/-- `(ret, heap)`. -/
def pairH (r : NTy) (a b : B) : B := tup [r, heapTy] [a, b]

def cellOps (k : CellKey) : List (String × DefDecl) :=
  let t := k.value
  let rdv : B := B.appN (B.ref ("rust.heap.vread@" ++ k.key) []) [v 1, v 2]
  let readF : B → B → B := fun id h => B.appN (B.ref ("rust.heap.read@" ++ k.key) []) [id, h]
  let allocF : B → B → B := fun c h => B.appN (B.ref ("rust.heap.alloc@" ++ k.key) []) [c, h]
  let vwrite : B → B → B → B := fun id val h => B.appN (B.ref ("rust.heap.vwrite@" ++ k.key) []) [id, val, h]
  if k.kind == "Cell" then
    [ (opName "new" k, def3 [(1, t), (2, heapTy)] (tuple2 .u64 heapTy) (allocF (v 1) (v 2))),
      (opName "get" k, def3 [(1, .u64), (2, heapTy)] (tuple2 t heapTy) (pairH t rdv (v 2))),
      (opName "set" k, def3 [(1, .u64), (2, t), (3, heapTy)] (tuple2 .unit heapTy)
        (pairH .unit (B.lit (.lit .unit)) (vwrite (v 1) (v 2) (v 3)))),
      (opName "replace" k, def3 [(1, .u64), (2, t), (3, heapTy)] (tuple2 t heapTy)
        (pairH t (readF (v 1) (v 3)) (vwrite (v 1) (v 2) (v 3)))),
      (opName "into_inner" k, def3 [(1, .u64), (2, heapTy)] (tuple2 t heapTy) (pairH t rdv (v 2))),
      (opName "clone" k, def3 [(1, .u64), (2, heapTy)] (tuple2 .u64 heapTy) (allocF (readF (v 1) (v 2)) (v 2))) ]
  else if k.kind == "Atomic" then
    let ordTy := Noema.Ty.adt orderingName []
    let wr3 : B → B → B → B := fun id val h => B.appN (B.ref ("rust.heap.write@" ++ k.key) []) [id, val, h]
    let w? : Option IntWidth := match t with
      | .u8 => some .u8 | .u16 => some .u16 | .u32 => some .u32 | .u64 => some .u64 | .u128 => some .u128
      | .i8 => some .i8 | .i16 => some .i16 | .i32 => some .i32 | .i64 => some .i64 | .i128 => some .i128
      | _ => none
    let zero : B := match t, w? with
      | .bool, _ => B.lit (.lit (.bool false))
      | _, some w => B.lit (.lit (w.lit (w.wrap 0)))
      | _, none => B.lit (.lit .unit)
    let arith : String → List (String × DefDecl) := fun op =>
      match w? with
      | none => []
      | some w =>
        [ (opName op k, def3 [(1, .u64), (2, t), (3, ordTy), (4, heapTy)] (tuple2 t heapTy)
            (pairH t (readF (v 1) (v 4))
              (wr3 (v 1) (B.prim (.iBin (if op == "fetch_add" then .add else .sub) w) [readF (v 1) (v 4), v 2]) (v 4)))) ]
    [ (opName "new" k, def3 [(1, t), (2, heapTy)] (tuple2 .u64 heapTy) (allocF (v 1) (v 2))),
      (opName "default" k, def3 [(1, .unit), (2, heapTy)] (tuple2 .u64 heapTy) (allocF zero (v 2))),
      (opName "load" k, def3 [(1, .u64), (2, ordTy), (3, heapTy)] (tuple2 t heapTy) (pairH t (readF (v 1) (v 3)) (v 3))),
      (opName "store" k, def3 [(1, .u64), (2, t), (3, ordTy), (4, heapTy)] (tuple2 .unit heapTy)
        (pairH .unit (B.lit (.lit .unit)) (wr3 (v 1) (v 2) (v 4)))),
      (opName "swap" k, def3 [(1, .u64), (2, t), (3, ordTy), (4, heapTy)] (tuple2 t heapTy)
        (pairH t (readF (v 1) (v 4)) (wr3 (v 1) (v 2) (v 4)))) ] ++ arith "fetch_add" ++ arith "fetch_sub"
  else if k.kind == "Once" then
    -- the content is the state `OnceSt T` (WG-6545): `get` answers the value once it is set; outside the thread
    -- models nothing else runs while an initialiser does, so `get_or_init` finding the cell busy is a reentrant
    -- initialisation, which Rust reports as a panic (`OnceCell`) or a deadlock (`OnceLock`)
    let optT := Noema.Ty.adt optionName [t]
    let wr3 : B → B → B → B := fun id val h => B.appN (B.ref ("rust.heap.write@" ++ k.key) []) [id, val, h]
    let valueOf : B → B := fun st => B.caseF st [(0, fun _ => B.con optionName [t] 0 []), (0, fun _ => B.con optionName [t] 0 []),
      (1, fun ns => B.con optionName [t] 1 [v (ns.getD 0 0)])]
    [ (opName "new" k, def3 [(1, .unit), (2, heapTy)] (tuple2 .u64 heapTy) (allocF (B.con onceStName [t] 0 []) (v 2))),
      (opName "get" k, def3 [(1, .u64), (2, heapTy)] (tuple2 optT heapTy) (pairH optT (valueOf (readF (v 1) (v 2))) (v 2))),
      (opName "into_inner" k, def3 [(1, .u64), (2, heapTy)] (tuple2 optT heapTy) (pairH optT (valueOf (readF (v 1) (v 2))) (v 2))),
      (opName "clone" k, def3 [(1, .u64), (2, heapTy)] (tuple2 .u64 heapTy) (allocF (readF (v 1) (v 2)) (v 2))),
      (opName "get_or_init" k, def3 [(1, .u64), (2, curryTy [.unit] t), (3, heapTy)] (tuple2 t heapTy)
        (B.caseF (readF (v 1) (v 3)) [
          (0, fun _ => B.bind 20 (B.app (v 2) (B.lit (.lit .unit)))
                (pairH t (v 20) (wr3 (v 1) (B.con onceStName [t] 2 [v 20]) (v 3)))),
          (0, fun _ => B.fail (tuple2 t heapTy) "reentrant init"),
          (1, fun ns => pairH t (v (ns.getD 0 0)) (v 3))])) ]
  else if k.kind == "Mutex" then
    let resOf := fun (a : NTy) => Noema.Ty.adt resultName [a, .adt poisonName [a]]
    let okOf := fun (a : NTy) (x : B) => B.con resultName [a, .adt poisonName [a]] 0 [x]
    let putFlag : B → B → B := fun (newFlag : B) (h : B) =>
      B.appN (B.ref ("rust.heap.write@" ++ k.key) []) [v 1, tup [t, .i64] [v 11, newFlag], h]
    let withContent : (B → B) → B := fun body =>
      B.caseF (readF (v 1) (v 2)) [(2, fun ns => B.bind 11 (v (ns.getD 0 0)) (B.bind 10 (v (ns.getD 1 0)) (body (v 2))))]
    let ne0 := B.prim (.iCmp .ne .i64) [v 10, i64 0]
    [ (opName "new" k, def3 [(1, t), (2, heapTy)] (tuple2 .u64 heapTy) (allocF (tup [t, .i64] [v 1, i64 0]) (v 2))),
      (opName "into_inner" k, def3 [(1, .u64), (2, heapTy)] (tuple2 (resOf t) heapTy) (pairH (resOf t) (okOf t rdv) (v 2))),
      (opName "lock" k, def3 [(1, .u64), (2, heapTy)] (tuple2 (resOf .u64) heapTy)
        (withContent fun h => B.ite ne0 (B.fail (tuple2 (resOf .u64) heapTy) "deadlock: the mutex is already locked")
          (pairH (resOf .u64) (okOf .u64 (v 1)) (putFlag (i64 (-1)) h)))),
      (opName "guard_deref" k, def3 [(1, .u64), (2, heapTy)] (tuple2 t heapTy) (pairH t rdv (v 2))),
      (opName "guard_deref_mut" k, def3 [(1, .u64), (2, heapTy)] (.adt (tupleName 3) [t, .u64, heapTy])
        (tup [t, .u64, heapTy] [rdv, v 1, v 2])),
      (opName "guard_drop_mut" k, def3 [(1, .u64), (2, heapTy)] heapTy
        (withContent fun h => putFlag (i64 0) h)) ]
  else
    let cont := k.content
    let okTy := fun (e : TypeId) => Noema.Ty.adt resultName [.u64, .adt e []]
    let putFlag : B → B → B := fun (newFlag : B) (h : B) =>
      -- the cell `v 1` with flag `newFlag(old flag)` (the old flag is `v 10`, the value `v 11`)
      B.appN (B.ref ("rust.heap.write@" ++ k.key) []) [v 1, tup [t, .i64] [v 11, newFlag], h]
    let withContent : (B → B) → B := fun body =>
      B.caseF (readF (v 1) (v 2)) [(2, fun ns => B.bind 11 (v (ns.getD 0 0)) (B.bind 10 (v (ns.getD 1 0)) (body (v 2))))]
    let lt0 := B.prim (.iCmp .lt .i64) [v 10, i64 0]
    let ne0 := B.prim (.iCmp .ne .i64) [v 10, i64 0]
    let borrowFail := B.fail (tuple2 .u64 heapTy) "already mutably borrowed: BorrowError"
    let borrowMutFail := B.fail (tuple2 .u64 heapTy) "already borrowed: BorrowMutError"
    [ (opName "new" k, def3 [(1, t), (2, heapTy)] (tuple2 .u64 heapTy) (allocF (tup [t, .i64] [v 1, i64 0]) (v 2))),
      (opName "into_inner" k, def3 [(1, .u64), (2, heapTy)] (tuple2 t heapTy) (pairH t rdv (v 2))),
      (opName "borrow" k, def3 [(1, .u64), (2, heapTy)] (tuple2 .u64 heapTy)
        (withContent fun h => B.ite lt0 borrowFail
          (pairH .u64 (v 1) (putFlag (B.prim (.iBin .add .i64) [v 10, i64 1]) h)))),
      (opName "borrow_mut" k, def3 [(1, .u64), (2, heapTy)] (tuple2 .u64 heapTy)
        (withContent fun h => B.ite ne0 borrowMutFail (pairH .u64 (v 1) (putFlag (i64 (-1)) h)))),
      (opName "try_borrow" k, def3 [(1, .u64), (2, heapTy)] (tuple2 (okTy borrowErrName) heapTy)
        (withContent fun h => B.ite lt0
          (pairH (okTy borrowErrName) (B.con resultName [.u64, .adt borrowErrName []] 1 [B.con borrowErrName [] 0 []]) h)
          (pairH (okTy borrowErrName) (B.con resultName [.u64, .adt borrowErrName []] 0 [v 1])
            (putFlag (B.prim (.iBin .add .i64) [v 10, i64 1]) h)))),
      (opName "try_borrow_mut" k, def3 [(1, .u64), (2, heapTy)] (tuple2 (okTy borrowMutErrName) heapTy)
        (withContent fun h => B.ite ne0
          (pairH (okTy borrowMutErrName) (B.con resultName [.u64, .adt borrowMutErrName []] 1 [B.con borrowMutErrName [] 0 []]) h)
          (pairH (okTy borrowMutErrName) (B.con resultName [.u64, .adt borrowMutErrName []] 0 [v 1])
            (putFlag (i64 (-1)) h)))),
      (opName "replace" k, def3 [(1, .u64), (2, t), (3, heapTy)] (tuple2 t heapTy)
        (B.caseF (readF (v 1) (v 3)) [(2, fun ns =>
          B.ite (B.prim (.iCmp .ne .i64) [v (ns.getD 1 0), i64 0])
            (B.fail (tuple2 t heapTy) "already borrowed: BorrowMutError")
            (pairH t (v (ns.getD 0 0)) (vwrite (v 1) (v 2) (v 3))))])),
      (opName "guard_deref" k, def3 [(1, .u64), (2, heapTy)] (tuple2 t heapTy) (pairH t rdv (v 2))),
      (opName "guard_deref_mut" k, def3 [(1, .u64), (2, heapTy)] (.adt (tupleName 3) [t, .u64, heapTy])
        (tup [t, .u64, heapTy] [rdv, v 1, v 2])),
      (opName "guard_drop_ref" k, def3 [(1, .u64), (2, heapTy)] heapTy
        (withContent fun h => putFlag (B.prim (.iBin .sub .i64) [v 10, i64 1]) h)),
      (opName "guard_drop_mut" k, def3 [(1, .u64), (2, heapTy)] heapTy
        (withContent fun h => putFlag (i64 0) h)) ]
    |>.map id
    |> fun l => let _ := cont; l

end HeapDefs

/-- The definitions of the heap part for the content types of the workspace: the heap type, its empty value, and for
each content type the accessors and the operations of its cell kind. -/
def heapLibrary (ks : List CellKey) : List (TypeId × TypeDecl) × List (DefId × DefDecl) :=
  -- the heap of a run: no cells yet, and the run's stated inputs (`89b_inputs.nm`) in the last field
  let startHeap : DefDecl := HeapDefs.def3 [(1, inputsTy)] heapTy
    (B.con heapName [] 0 (ks.map (fun k => B.prim (.arrEmpty k.content) []) ++ [HeapDefs.v 1]))
  let emptyHeap : DefDecl :=
    { params := 0, ty := heapTy,
      body := B.close (B.con heapName [] 0 (ks.map (fun k => B.prim (.arrEmpty k.content) []) ++
        [B.ref "rust.std.h.inputs_none" []])) }
  let inputsOf : DefDecl := HeapDefs.def3 [(1, heapTy)] inputsTy
    (B.caseF (HeapDefs.v 1) [(ks.length + 1, fun ns => HeapDefs.v (ns.getD ks.length 0))])
  let perKey := ks.zipIdx.flatMap fun (k, i) =>
    [ ("rust.heap.alloc@" ++ k.key, HeapDefs.alloc ks k i),
      ("rust.heap.read@" ++ k.key, HeapDefs.read ks k i),
      ("rust.heap.write@" ++ k.key, HeapDefs.write ks k i) ] ++
    (if k.kind == "Once" then []
     else [ ("rust.heap.vwrite@" ++ k.key, HeapDefs.valueWrite k), ("rust.heap.vread@" ++ k.key, HeapDefs.valueRead k) ]) ++
    HeapDefs.cellOps k
  ((heapName, heapDecl ks) :: heapTypes,
    ("rust.heap.empty", emptyHeap) :: ("rust.heap.start", startHeap) :: ("rust.heap.inputs", inputsOf) :: perKey)

end RustTranslate
