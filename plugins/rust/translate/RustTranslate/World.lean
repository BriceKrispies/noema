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
  /-- The ADT projection records (FORMAT.md 5.9): the alias slots' values of closed ADT types. -/
  adtProjs : Array AdtProj := #[]

def utf8 (b : ByteArray) : String := (String.fromUTF8? b).getD "<invalid utf8>"

def CV.str (c : CV) (i : Nat) : String := c.strs.getD i "<bad string index>"

/-- The canonical rendering of a type in the name of a monomorphised instance (`NAMING.md`): paths, not table
indices, so two crates that instantiate an item with the same arguments give the same name.  A closure type is its
path and its parent's arguments (the three synthetic arguments rustc adds follow from them). -/
def tyKey (defs : Array DefInfo) (tys : Array RustMir.Ty) (consts : Array RustMir.Const) : Nat → Nat → String
  | 0, _ => "..."
  | f + 1, ix =>
    let dp := fun (d : Nat) => ((defs[d]?).map (·.path)).getD "?"
    let ck := fun (c : Nat) => match consts[c]? with
      | some (.value _ (.leaf _ b)) => toString b
      | _ => "?"
    let gs := fun (as : List GArg) => as.filterMap fun a => match a with
      | .lifetime => none
      | .ty t => some (tyKey defs tys consts f t)
      | .const c => some (ck c)
    let ga := fun (as : List GArg) => let xs := gs as; if xs.isEmpty then "" else "<" ++ ",".intercalate xs ++ ">"
    match tys[ix]? with
    | none => "?"
    | some t =>
      match t with
      | .bool => "bool" | .char => "char" | .str => "str" | .never => "!"
      | .sint k => (["isize","i8","i16","i32","i64","i128"].getD k.val "i?")
      | .uint k => (["usize","u8","u16","u32","u64","u128"].getD k.val "u?")
      | .float k => (["f16","f32","f64","f128"].getD k.val "f?")
      | .adt d a => dp d ++ ga a
      | .foreignTy d => dp d
      | .array e n => "[" ++ tyKey defs tys consts f e ++ ";" ++ ck n ++ "]"
      | .pattern e => tyKey defs tys consts f e
      | .slice e => "[" ++ tyKey defs tys consts f e ++ "]"
      | .rawPtr m e => (if m then "*mut " else "*const ") ++ tyKey defs tys consts f e
      | .ref m e => (if m then "&mut " else "&") ++ tyKey defs tys consts f e
      | .fnItem d a => "{fn " ++ dp d ++ ga a ++ "}"
      | .fnPtr _ _ _ ts =>
        "fn(" ++ ",".intercalate (ts.dropLast.map (tyKey defs tys consts f)) ++ ")->" ++
          ((ts.getLast?.map (tyKey defs tys consts f)).getD "()")
      | .dyn ps =>
        "dyn " ++ "+".intercalate (ps.map fun p => match p with
          | .trait d a => dp d ++ ga a
          | .proj d a tm => dp d ++ ga a ++ "=" ++ (match tm with | .ty t => tyKey defs tys consts f t | .const c => ck c)
          | .auto d => dp d)
      | .closure d a => "{closure " ++ dp d ++ ga (a.take (a.length - 3)) ++ "}"
      | .coroutine d a | .coroutineClosure d a | .coroutineWitness d a => "{coroutine " ++ dp d ++ ga a ++ "}"
      | .tuple ts => "(" ++ ",".intercalate (ts.map (tyKey defs tys consts f)) ++ ")"
      | .alias _ d a => "{alias " ++ dp d ++ ga a ++ "}"
      | _ => "?"

/-- The name of the instance of item `d` at arguments `args` (`NAMING.md`): `<path>@<arguments>`.  The arguments of a
closure are its parent's. -/
def instKey (defs : Array DefInfo) (tys : Array RustMir.Ty) (consts : Array RustMir.Const) (d : Nat)
    (args : List GArg) : String :=
  let di := defs[d]?
  let args := if (di.map (·.kind)) == some 30 then args.take (args.length - 3) else args
  let xs := args.filterMap fun a => match a with
    | .lifetime => none
    | .ty t => some (tyKey defs tys consts 24 t)
    | .const c => some (match consts[c]? with | some (.value _ (.leaf _ b)) => toString b | _ => "?")
  ((di.map (·.path)).getD "?") ++ "@" ++ ",".intercalate xs

/-- Retarget every use of an instantiated item to its instance (`NAMING.md`): a call resolved to `d` at `args`, a
closure built at `args`, and the fn item and closure types at `args`, when the crate has the instance. -/
structure InstMap where
  defs : Array DefInfo
  tys : Array RustMir.Ty
  consts : Array RustMir.Const
  map : Std.HashMap String Nat

def InstMap.get? (m : InstMap) (d : Nat) (args : List GArg) : Option Nat :=
  if args.isEmpty then none else m.map.get? (instKey m.defs m.tys m.consts d args)

def InstMap.rvalue (m : InstMap) : Rvalue → Rvalue
  | .aggregate (.closure d a) ops =>
    match m.get? d a with
    | some d' => .aggregate (.closure d' a) ops
    | none => .aggregate (.closure d a) ops
  | r => r

def InstMap.res (m : InstMap) : Resolution → Resolution
  | .item d a =>
    match m.get? d a with
    | some d' => .item d' []
    | none => .item d a
  | r => r

def InstMap.blocks (m : InstMap) (bs : List Block) : List Block :=
  bs.map fun blk =>
    { blk with
      stmts := blk.stmts.map fun st => match st.kind with
        | .assign p r => { st with kind := .assign p (m.rvalue r) }
        | _ => st
      term := { blk.term with kind := match blk.term.kind with
        | .call f as d t u s r => .call f as d t u s (m.res r)
        | .tailCall f as r => .tailCall f as (m.res r)
        | k => k } }

def InstMap.body (m : InstMap) (b : Body) : Body := { b with blocks := m.blocks b.blocks }

/-- The item a body belongs to: a closure's is the function it is written in. -/
def rootPath (p : String) : String := (p.splitOn "::{closure#").headD p

/-- Does a type (index into `tys`) mention a type parameter (`param`) or an alias (`alias`)? -/
def tyMentions (tys : Array RustMir.Ty) (param : Bool) : Nat → Nat → Bool
  | 0, _ => false
  | f + 1, ix =>
    let ga := fun (as : List GArg) => as.any fun a => match a with | .ty t => tyMentions tys param f t | _ => false
    match tys[ix]? with
    | none => false
    | some t =>
      match t with
      | .param _ _ => param
      | .alias _ _ a => !param || ga a
      | .adt _ a | .fnItem _ a | .closure _ a | .coroutine _ a | .coroutineClosure _ a => ga a
      | .array e _ | .slice e | .ref _ e | .rawPtr _ e | .pattern e => tyMentions tys param f e
      | .tuple ts | .fnPtr _ _ _ ts => ts.any (tyMentions tys param f)
      | .dyn ps => ps.any fun p => match p with | .trait _ a | .proj _ a _ => ga a | _ => false
      | _ => false

/-- The alias slots met walking the type `ix` (FORMAT.md 5.9), after `acc`: an alias is a slot and is not entered;
the type arguments of an ADT, fn item or closure, an element type, tuple elements and a fn pointer's types are. -/
def slotWalk (tys : Array RustMir.Ty) : Nat → List Nat → Nat → List Nat
  | 0, acc, _ => acc
  | f + 1, acc, ix =>
    let ga := fun (acc : List Nat) (as : List GArg) =>
      as.foldl (fun acc g => match g with | .ty t => slotWalk tys f acc t | _ => acc) acc
    match tys[ix]? with
    | some (.alias _ _ _) => if acc.contains ix then acc else acc ++ [ix]
    | some (.adt _ as) | some (.fnItem _ as) | some (.closure _ as) => ga acc as
    | some (.array e _) | some (.slice e) | some (.pattern e) | some (.rawPtr _ e) | some (.ref _ e) =>
      slotWalk tys f acc e
    | some (.tuple ts) | some (.fnPtr _ _ _ ts) => ts.foldl (slotWalk tys f) acc
    | _ => acc

/-- The alias slots of an ADT's declaration, in the exporter's order (FORMAT.md 5.9): the distinct alias types of its
fields, variants and fields in order.  They are extra type parameters of the ADT, after its own (`NAMING.md`). -/
def declSlots (tys : Array RustMir.Ty) (a : AdtDef) : List Nat :=
  a.variants.foldl (fun acc v => v.fields.foldl (fun acc fd => slotWalk tys 64 acc fd.ty) acc) []

/-- The key of the closed ADT type `d<args>`, as `tyKey` renders it: the key of its projection record. -/
def adtKey (defs : Array DefInfo) (tys : Array RustMir.Ty) (consts : Array RustMir.Const) (d : Nat)
    (args : List GArg) : String :=
  let ck := fun (c : Nat) => match consts[c]? with
    | some (.value _ (.leaf _ b)) => toString b
    | _ => "?"
  let xs := args.filterMap fun a => match a with
    | .lifetime => none
    | .ty t => some (tyKey defs tys consts 64 t)
    | .const c => some (ck c)
  ((defs[d]?).map (·.path)).getD "?" ++ (if xs.isEmpty then "" else "<" ++ ",".intercalate xs ++ ">")

/-- Does the type `ix` mention an ADT with alias slots (`slotted`, by path) at arguments that mention a parameter? -/
def slottedAtParam (tys : Array RustMir.Ty) (pathOf : Nat → String) (slotted : Std.HashMap String Unit) :
    Nat → Nat → Bool
  | 0, _ => false
  | f + 1, ix =>
    let ga := fun (as : List GArg) => as.any fun a => match a with | .ty t => slottedAtParam tys pathOf slotted f t | _ => false
    match tys[ix]? with
    | some (.adt d a) =>
      (slotted.contains (pathOf d) && a.any (fun g => match g with | .ty t => tyMentions tys true 32 t | _ => false)) || ga a
    | some (.fnItem _ a) | some (.closure _ a) => ga a
    | some (.array e _) | some (.slice e) | some (.ref _ e) | some (.rawPtr _ e) | some (.pattern e) =>
      slottedAtParam tys pathOf slotted f e
    | some (.tuple ts) | some (.fnPtr _ _ _ ts) => ts.any (slottedAtParam tys pathOf slotted f)
    | _ => false

/-- Does the type `ix` mention a cell (`cellKind?`, defined below by path) whose content type mentions a type parameter? -/
def cellAtParam (tys : Array RustMir.Ty) (pathOf : Nat → String) : Nat → Nat → Bool
  | 0, _ => false
  | f + 1, ix =>
    let ga := fun (as : List GArg) => as.any fun a => match a with | .ty t => cellAtParam tys pathOf f t | _ => false
    let cellPaths := ["core::cell::Cell", "core::cell::RefCell", "core::sync::atomic::Atomic",
      "std::sync::poison::mutex::Mutex", "core::cell::once::OnceCell", "std::sync::once_lock::OnceLock"]
    match tys[ix]? with
    | some (.adt d a) =>
      (cellPaths.contains (pathOf d) &&
        (match a.foldl (fun r g => match g with | .ty t => some t | _ => r) none with
         | some t => tyMentions tys true 32 t
         | none => false)) || ga a
    | some (.array e _) | some (.slice e) | some (.ref _ e) | some (.rawPtr _ e) => cellAtParam tys pathOf f e
    | some (.tuple ts) => ts.any (cellAtParam tys pathOf f)
    | some (.closure _ a) => ga a
    | _ => false

/-- The model items whose model takes a length that Rust carries in a typenum type argument, with the position of that
argument: the length is the model's first value argument (after the dictionaries), a `u64` (`NAMING.md`,
"generic_array" and "Model items"). -/
def lengthItems : List (String × Nat) :=
  [("generic_array::impls::{impl#0}::default", 1), ("generic_array::{impl#21}::from_slice", 1),
   ("block_buffer::sealed::{impl#0}::split_blocks", 0)]

def lengthArgIx? (path : String) : Option Nat := lengthItems.lookup path

/-- The generic items whose polymorphic translation cannot work, so their uses at concrete arguments call the
monomorphised instances (`NAMING.md`): an item one of whose bodies (its own or a closure's) has a call that depends on a
type parameter (resolution tag 3, other than a call of a closure parameter), a call of a `lengthItems` model at a
parametric length, or a local of an alias type or of an ADT with alias slots at parametric arguments, and, to a fixed point, an item that calls such an item at
arguments that mention its own type parameters.  By root path (`rootPath`). -/
def instanceRoots (cs : Array Crate) : Std.HashMap String Unit := Id.run do
  -- per body: its root, whether it needs instances itself, and the roots it calls at parameter-dependent arguments
  let mut info : Array (String × Bool × List String) := #[]
  -- the ADTs with alias slots (FORMAT.md 5.9): a local of one at parametric arguments has no projection record
  let mut slotted : Std.HashMap String Unit := {}
  for c in cs do
    let strs := c.strings.toArray
    let defs := c.defs.toArray
    let tys := c.types.toArray
    for a in c.adts do
      if !(declSlots tys a).isEmpty then
        match defs[a.def_]? with
        | some dr => slotted := slotted.insert (utf8 (strs.getD dr.path ByteArray.empty)) ()
        | none => pure ()
  for c in cs do
    let strs := c.strings.toArray
    let defs := c.defs.toArray
    let tys := c.types.toArray
    let pathOf := fun (d : Nat) => match defs[d]? with
      | some dr => utf8 (strs.getD dr.path ByteArray.empty)
      | none => ""
    for b in c.bodies do
      let root := rootPath (pathOf b.def_)
      let aliasLocal := b.locals.any fun l => tyMentions tys false 32 l.ty || slottedAtParam tys pathOf slotted 32 l.ty
      -- a cell whose content mentions a type parameter has no heap array (`type:cell-generic`): the item is translated
      -- once per closed instantiation (WG-6545, option 1 of docs/design/kernel-proposal-existential-cells.md)
      let cellLocal := b.locals.any fun l => cellAtParam tys pathOf 16 l.ty
      let mut direct := aliasLocal || cellLocal
      let mut calls : List String := []
      for blk in b.blocks do
        match blk.term.kind with
        -- a call of a closure parameter is the closure-bound convention's (`F: FnMut`), not a missing resolution
        | .call _ _ _ _ _ _ (.generic d _) => if !(pathOf d).startsWith "core::ops::function::" then direct := true
        | .call _ _ _ _ _ _ (.item d a) =>
          if a.any (fun g => match g with | .ty t => tyMentions tys true 32 t | _ => false) then
            -- a `generic_array` model that takes the length needs `N` concrete
            if (lengthArgIx? (pathOf d)).isSome then direct := true
            calls := rootPath (pathOf d) :: calls
        | _ => pure ()
      info := info.push (root, direct, calls)
  let mut need : Std.HashMap String Unit := info.foldl (fun m (r, d, _) => if d then m.insert r () else m) {}
  for _ in [0:40] do
    let before := need.size
    need := info.foldl (fun m (r, _, cl) => if !m.contains r && cl.any m.contains then m.insert r () else m) need
    if need.size == before then break
  return need

def CV.ofCrate (c : Crate) (roots : Std.HashMap String Unit := {}) : CV :=
  let strs := c.strings.toArray.map utf8
  let sg := fun (i : Nat) => strs.getD i "<bad string index>"
  let defs0 := c.defs.toArray.map fun d =>
    { kind := d.kind.val, cls := d.cls.val, crate := sg d.crate, path := sg d.path, display := sg d.display : DefInfo }
  let tys0 := c.types.toArray
  let consts := c.consts.toArray
  -- the monomorphised instances (FORMAT.md 5.8): one def each, named `<path>@<arguments>`
  let (defs, imap) := c.instances.foldl (fun (acc : Array DefInfo × Std.HashMap String Nat) ib =>
    let k := instKey defs0 tys0 consts ib.def_ ib.args
    let root := rootPath ((defs0[ib.def_]?).map (·.path) |>.getD "")
    if acc.2.contains k || !roots.contains root then acc else
    let base := defs0.getD ib.def_ { kind := 0, cls := 0, crate := "", path := "", display := "" }
    (acc.1.push { base with path := k, display := base.display ++ "@" ++ (k.drop (base.path.length + 1)).toString },
      acc.2.insert k acc.1.size)) (defs0, {})
  let im : InstMap := { defs := defs0, tys := tys0, consts, map := imap }
  let tys := tys0.map fun t => match t with
    | .closure d a => match im.get? d a with | some d' => .closure d' a | none => t
    | .fnItem d a => match im.get? d a with | some d' => .fnItem d' [] | none => t
    | t => t
  let instBodies : Array Body := c.instances.toArray.filterMap fun ib =>
    (imap.get? (instKey defs0 tys0 consts ib.def_ ib.args)).map fun d' =>
      { def_ := d', kind := ⟨(defs0.getD ib.def_ { kind := 0, cls := 0, crate := "", path := "", display := "" }).kind % 32, Nat.mod_lt _ (by decide)⟩,
        sig := ib.sig, generics := { parentCount := 0, params := [], preds := [] }, span := ib.span,
        argCount := ib.argCount, locals := ib.locals, debug := ib.debug, blocks := ib.blocks }
  -- a function that returns `impl Trait` has the opaque type in its signature and the hidden type as its return place
  let reveal := fun (b : Body) => match b.sig, b.locals.head? with
    | some sg, some l0 =>
      match sg.tys.getLast? >>= (tys0[·]?) with
      | some (.alias k _ _) => if k.val == 2 then { b with sig := some { sg with tys := sg.tys.dropLast ++ [l0.ty] } } else b
      | _ => b
    | _, _ => b
  let bodies := (c.bodies.toArray ++ instBodies).map (im.body ∘ reveal)
  let adts := c.adts.toArray
  let none' : DefInfo := { kind := 0, cls := 0, crate := "", path := "", display := "" }
  { name := sg c.crateName, overflow := c.overflowChecks, strs, defs,
    tys, consts, allocs := c.allocs.toArray,
    adts, adtDefs := adts.map fun a => (defs.getD a.def_ none').path,
    impls := c.impls.toArray, traits := c.traits.toArray, bodies,
    bodyPaths := bodies.map fun b => (defs.getD b.def_ none').path,
    callees := c.callees.toArray, promoted := c.promoted.toArray.map (fun pb => { pb with blocks := im.blocks pb.blocks }),
    adtProjs := c.adtProjs.toArray }

/-- A readable path of a standard item as every crate writes it: rustc prints `core::`, `alloc::` or `std::` for the
same item depending on what the printing crate sees. -/
def normDisplay (s : String) : String :=
  ((s.replace "alloc::alloc::Global" "std::alloc::Global").replace "core::" "std::").replace "alloc::" "std::"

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
   "std::sync::poison::PoisonError",
   -- the handles of scoped threads are ids (WG-6545): a scope's id, a thread's id
   "std::thread::scoped::Scope", "std::thread::scoped::ScopedJoinHandle"]

/-- Interior mutability the rules do not cover (the cells above are covered): a shared borrow of one is refused. -/
def interiorMutable (path : String) : Bool :=
  interiorPaths.any (fun p => path.startsWith p) && (cellKind? path).isNone && !plainInterior.contains path

/-- An operation of the heap part: the cell kind, the operation, and for the atomics the integer type (they have no
type argument at the call: `Atomic::<u64>::load`). -/
structure HeapOp where
  kind : String
  op : String
  ty : Option String := none

/-- The items that read the stated inputs (`plugins/rust/std/models/89b_inputs.nm`; owner decision 2026-12-07): the
read-only part of the heap.  A body that calls one threads the heap, and the item's model takes the heap's `Inputs`
last. -/
def inputItem? (display : String) : Bool :=
  display == "std::env::var" || display == "std::env::var_os" || display == "std::env::current_dir" ||
  display == "std::fs::canonicalize" || display == "std::thread::available_parallelism" ||
  display == "std::time::Instant::now"

/-- The scoped-thread items (WG-6545, docs/design/rust-threads.md): `scope`, `spawn` and `join`.  A body that calls one
threads the heap (the threads' shared state is the heap), and is translated onto the thread models. -/
def threadItem? (display : String) : Option String :=
  if display == "std::thread::scope" then some "scope"
  else if display == "std::thread::Scope::<'scope, 'env>::spawn" then some "spawn"
  else if display.startsWith "std::thread::ScopedJoinHandle::<" && display.endsWith ">::join" then some "join"
  else none

/-- Is the type `ix` (under references) a `dyn Fn(..) + Sync`: a function shared between threads?  Its value is a
thread computation (`NAMING.md`, "Threads"). -/
def syncDynFn (defs : Array DefInfo) (tys : Array RustMir.Ty) : Nat → Nat → Bool
  | 0, _ => false
  | f + 1, ix =>
    match tys[ix]? with
    | some (.ref _ e) => syncDynFn defs tys f e
    | some (.dyn ps) =>
      ps.any (fun p => match p with
        | .trait d _ => ((defs[d]?).map (·.path)) == some "core::ops::function::Fn"
        | _ => false) &&
      ps.any (fun p => match p with
        | .auto d => ((defs[d]?).map (·.path)) == some "core::marker::Sync"
        | _ => false)
    | _ => false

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
  /-- The number of alias slots of each ADT that has some, by path (FORMAT.md 5.9). -/
  adtSlotCount : Std.HashMap String Nat := {}
  /-- The ADT projection records of every crate, by the closed type's key (`adtKey`): the crate and the slots' types. -/
  adtProj : Std.HashMap String (Nat × List Nat) := {}
  /-- The host effect operations each body may perform (WG-6519, `NAMING.md` "Effects"): its exact set, sorted, to a
  fixed point over the calls (the models it calls, the bodies and closures it calls, the closures it passes to a model).
  A body that performs none is absent. -/
  effs : Std.HashMap String (List String) := {}
  /-- The program effect list: what the effect models perform, together; the functions of an `@eff` model perform it. -/
  effAll : List String := []
  /-- Promoted bodies by owner path and index (`<path>#<index>`). -/
  promotedAt : Std.HashMap String Loc := {}
  /-- Callee records by unique path of the callee. -/
  calleeRec : Std.HashMap String Loc := {}
  /-- The standard-library models by kernel name (`rust.std.<id>`), when they are linked. -/
  models : Std.HashMap String ModelSig := {}
  /-- Standard-library items by kernel name (`rust.std.<path>`) to their readable path. -/
  stdDisplay : Std.HashMap String String
  /-- The standard-library models by readable path, normalised (`normDisplay`), when they are linked. -/
  stdByDisplay : Std.HashMap String String := {}
  /-- For each `dyn` type (by its rendering) the concrete types it can hold, in constructor order (see `Dyn.lean`). -/
  dyns : Std.HashMap String (Array DynSrc) := {}
  /-- The bodies translated as thread computations (WG-6545, `World.withThreads`): the closures a scope runs, spawns
  or shares as `dyn Fn + Sync`, and the bodies they reach that act on shared state.  A closure here is a thread
  computation as a value; a named function here is translated both ways (`<path>@thr` is its thread form). -/
  thrBodies : Std.HashMap String Unit := {}
  /-- Per thread body, the thread body it was reached from (a seed has none): the reason it is one. -/
  thrFrom : Std.HashMap String String := {}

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
  let roots := instanceRoots cs
  let cvs : Array CV := cs.map (CV.ofCrate · roots)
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
            if di.cls == 2 || di.cls == 3 then ((heapOp? di.display).isSome || inputItem? di.display || (threadItem? di.display).isSome, [])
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
          -- a cell operation passed as a function value (`.map(OnceLock::into_inner)`, WG-6545) runs on the heap
          let heapOpArg := args.any fun o => match o with
            | .const (.value t .zeroSized) => match cv.tys[t]? with
              | some (.fnItem fd _) => ((cv.defs[fd]?).map fun di => (di.cls == 2 || di.cls == 3) && (heapOp? di.display).isSome).getD false
              | _ => false
            | _ => false
          -- a function shared between threads (`dyn Fn + Sync`) is a thread computation, run on the heap (WG-6545)
          let syncArg := args.any fun o => match o with
            | .move p | .copy p => p.projs.isEmpty && ((b.locals[p.loc]?).map fun lc => syncDynFn cv.defs cv.tys 4 lc.ty).getD false
            | _ => false
          (st.1 || d || (heapClosures && stdCall && args.any writing) || heapOpArg || syncArg, closPaths ++ c ++ st.2)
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
  let slotCount := cvs.foldl (fun (m : Std.HashMap String Nat) cv =>
    (cv.adts.zip cv.adtDefs).foldl (fun m (a, p) =>
      let k := (declSlots cv.tys a).length
      if k == 0 then m else m.insert p k) m) {}
  let adtProj := (cvs.zipIdx).foldl (fun (m : Std.HashMap String (Nat × List Nat)) (cv, ci) =>
    cv.adtProjs.foldl (fun m r => m.insert (tyKey cv.defs cv.tys cv.consts 64 r.ty) (ci, r.slots)) m) {}
  { crates := cvs, adt := r.1, body := r.2, dropAdts := drops, nonFree := nf, carries := cr, heapBodies := h, heapCalls := info,
    stdDisplay := disp, calleeRec := callees, promotedAt := proms, adtSlotCount := slotCount, adtProj }

/-- The bodies translated as thread computations (WG-6545; `World.thrBodies`, docs/design/rust-translation.md
"Threads").

* A body acts on shared state directly when it calls an operation of an atomic, a `Mutex` or a `OnceLock`, a scoped
  thread item (`threadItem?`), or passes or calls a `dyn Fn + Sync`.  It acts on it through a call when a body or
  closure it calls or makes does: a fixed point.
* The seeds are the closures that run on a thread of a scope: those passed to `std::thread::scope` and
  `Scope::spawn`, and those unsized to a `dyn Fn + Sync` (the task a pool shares between its threads).
* The thread bodies are the seeds, and every body that acts on shared state and is called or made by a thread body.
  Each step of a thread is one block of such a body, so at most one operation on shared state happens in a step: a
  body that does not act on shared state runs inside the step that calls it, which no other thread can observe. -/
def World.withThreads (w : World) : World := Id.run do
  let sharedOp := fun (di : DefInfo) =>
    (threadItem? di.display).isSome ||
      (match heapOp? di.display with
       | some ho => ho.kind == "Atomic" || ho.kind == "Mutex" || di.display.startsWith "std::sync::OnceLock"
       | none => false)
  let mut direct : Std.HashMap String Unit := {}
  let mut edges : Array (String × List String) := #[]
  let mut seeds : List String := []
  for cv in w.crates do
    for b in cv.bodies do
      let path := ((cv.defs[b.def_]?).map (·.path)).getD ""
      let localTy : Operand → Option Nat := fun o => match o with
        | .move p | .copy p => if p.projs.isEmpty then (b.locals[p.loc]?).map (·.ty) else none
        | _ => none
      let closureOf : Nat → Option String := fun t =>
        let t' := match cv.tys[t]? with | some (RustMir.Ty.ref _ e) => e | _ => t
        match cv.tys[t']? with
        | some (RustMir.Ty.closure cd _) => (cv.defs[cd]?).map (·.path)
        | _ => none
      let mut dir := false
      let mut es : List String := []
      for blk in b.blocks do
        for st in blk.stmts do
          match st.kind with
          | .assign _ (.aggregate (.closure d _) _) => es := (((cv.defs[d]?).map (·.path)).toList) ++ es
          | .assign _ (.cast (.ptrCoercion c _) o t) =>
            -- a closure unsized to `dyn Fn + Sync`
            if c.val ≥ 5 && syncDynFn cv.defs cv.tys 4 t then
              match o with
              | .move p | .copy p =>
                match (if p.projs.isEmpty then (b.locals[p.loc]?).map (·.ty) else none).bind closureOf with
                | some c => seeds := c :: seeds
                | none => pure ()
              | _ => pure ()
          | _ => pure ()
        match blk.term.kind with
        | .call _ args _ _ _ _ res =>
          if args.any (fun o => ((localTy o).map (syncDynFn cv.defs cv.tys 4)).getD false) then dir := true
          match res with
          | .item d _ =>
            match cv.defs[d]? with
            | some di =>
              if (di.cls == 2 || di.cls == 3) && sharedOp di then dir := true
              if (di.cls == 2 || di.cls == 3) && ((threadItem? di.display) == some "scope" || (threadItem? di.display) == some "spawn") then
                seeds := (args.filterMap fun o => (localTy o).bind closureOf) ++ seeds
              -- a closure body called as an item (`f(x)` with `f` a closure, after instantiation) runs in the step
              -- that calls it
              if (di.cls == 0 || di.cls == 1) && di.kind != 30 then es := di.path :: es
              -- a closure passed to an item (`for_each(f)`) runs where the item runs; but the initialiser of a
              -- `OnceLock` (the task of a pool) runs as one step of its thread: tasks touch no shared state but their
              -- own slot (docs/design/rust-threads.md, "Assumptions")
              if !(di.display.startsWith "std::sync::OnceLock::<T>::get_or_init") && !di.path.startsWith "core::ops::function::" && di.kind != 30 then
                es := (args.filterMap fun o => (localTy o).bind closureOf) ++ es
            | none => pure ()
          -- a closure called through a type parameter (a task the caller hands in) runs as one step of the thread
          -- that calls it, as an initialiser does
          | _ => pure ()
        | _ => pure ()
      if dir then direct := direct.insert path ()
      edges := edges.push (path, es)
  let mut sync := direct
  for _ in [0:60] do
    let mut changed := false
    for (p, es) in edges do
      if !sync.contains p && es.any sync.contains then
        sync := sync.insert p ()
        changed := true
    if !changed then break
  let edgeMap : Std.HashMap String (List String) := edges.foldl (fun m (p, es) => m.insert p (es ++ m.getD p [])) {}
  let mut thr : Std.HashMap String Unit := {}
  let mut from_ : Std.HashMap String String := {}
  let mut work : List (String × String) := seeds.map (·, "")
  for _ in [0:100000] do
    match work with
    | [] => break
    | (p, q) :: rest =>
      work := rest
      if !thr.contains p then
        thr := thr.insert p ()
        if q != "" then from_ := from_.insert p q
        work := ((edgeMap.getD p []).filter sync.contains).map (·, p) ++ work
  return { w with thrBodies := thr, thrFrom := from_ }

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
