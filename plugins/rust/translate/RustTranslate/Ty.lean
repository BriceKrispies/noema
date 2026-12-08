import Noema.Core.Syntax
import RustTranslate.World
import RustTranslate.Refusal
/-!
# Rust types as Noema types (WG-6441)

The rules for types, stated once (docs/design/rust-translation.md, "Types"):

| Rust | Noema |
|---|---|
| `bool`, `char`, `i8..i128`, `u8..u128`, `f32`, `f64` | the same kernel type; `usize` is `u64`, `isize` is `i64` |
| `()` | `unit`; `(A, B, ..)` is `rust.tuple.N[A, B, ..]`; `!` is `rust.never` (no constructor) |
| `str`, `[T]`, `[T; N]` | `str`, `array T`, `array T` (the length is a runtime property of the value) |
| `&T`, shared | the type of `T`: a shared borrow is its referent's value (the Freeze rule) |
| `&mut T` | the type of `T`: a mutable borrow is an in-out parameter or a statically known alias of a place |
| struct, enum | `adt <name> [args]`; every generic parameter, lifetimes and consts included, is one type argument |
| closure, fn item, fn pointer | the curried arrow of its signature; a closure value is its code applied to its captured values |

Every generic parameter keeps the slot rustc numbers it with: `Param i` is `tvar i`, and a lifetime or const
argument is `unit`.  Refusals name what is not covered (`Refusal.names`).
-/
namespace RustTranslate
open RustMir

abbrev NTy := Noema.Ty

/-- What a type translation reads: the world and the crate whose tables the indices refer to. -/
structure TCtx where
  w : World
  cv : CV
  /-- Whether `&mut` types translate (the in-out rules); off until the mutable-borrow rules are on. -/
  mutRefs : Bool := false
  /-- Instance-specific model names available (see NAMING.md): `rust.std.<path>@<type arguments>`. -/
  instances : Std.HashMap String Unit := {}
  /-- The closure bounds of the definition being translated (`F: FnMut(A) -> B`), see `fnBoundsOf`. -/
  fnBounds : List FnBound := []
  /-- In an ADT's declaration, its alias slots (type index) and the type variable each is (FORMAT.md 5.9). -/
  aliasVars : List (Nat × Nat) := []
  /-- Translating a standard-library signature before its type arguments are substituted (WG-6545): a cell whose
  content is one of the item's type parameters is still the id of a cell (`u64`); the content is closed at the call. -/
  sigOnly : Bool := false

/-- The kernel name of a def: items of the workspace are `rust.<path>`, standard-library items `rust.std.<path>`. -/
def defName (d : DefInfo) : String :=
  match d.cls with
  | 2 | 3 => "rust.std." ++ d.path
  | 4 => "rust.foreign." ++ d.path
  | _ => "rust." ++ d.path

def tupleName (n : Nat) : String := s!"rust.tuple.{n}"
def neverName : String := "rust.never"

def NTy.never : NTy := .adt neverName []

/-- The parameter types and the result of a curried arrow. -/
def uncurryTy : NTy → List NTy × NTy
  | .arrow a _ b => (a :: (uncurryTy b).1, (uncurryTy b).2)
  | t => ([], t)

/-- The union of two effect sets, sorted (the canonical order: kernel arrows compare their effect lists as lists). -/
def effUnion (a b : List String) : List String := ((a ++ b).eraseDups.toArray.qsort (· < ·)).toList

/-- The host effect operations of a curried spine (WG-6519): the latent effects of its arrows, sorted, without repeats. -/
def spineEffs : NTy → List String
  | .arrow _ e b => effUnion e (spineEffs b)
  | _ => []

/-- The explicit heap of cells, threaded as the last parameter and the last component of the result of every body that
uses a cell (docs/design/rust-memory-model.md). -/
def dynName (key : String) : String := "rust.dyn." ++ key
def heapName : String := "rust.heap"
def heapTy : NTy := .adt heapName []
/-- The stated inputs, the heap's last field (`89b_inputs.nm`). -/
def inputsTy : NTy := .adt "rust.std.h.Inputs" []

def NTy.tuple (ts : List NTy) : NTy :=
  match ts with
  | [] => .unit
  | _ => .adt (tupleName ts.length) ts

/-- `fn(A1, .., An) -> R` as curried arrows; no parameter takes a `unit`. -/
def curryTy (params : List NTy) (ret : NTy) (effs : List String := []) : NTy :=
  match params.reverse with
  | [] => .arrow .unit effs ret
  | last :: rest => rest.foldl (fun acc a => .arrow a [] acc) (.arrow last effs ret)

def CV.def? (c : CV) (i : Nat) : Option DefInfo := c.defs[i]?

/-! ### Thread computations (WG-6545, `models/96_threads.nm`, NAMING.md "Threads")

A body that runs on a thread of a scope is a thread computation over the heap: `Thr Heap unit`, in
continuation-passing style.  A function `A1 -> .. -> An -> R` of such a body is `A1 -> .. -> An -> (R -> Thr) -> Thr`,
and each of its blocks is one step `ThStep (fun heap => Some (next, heap'))`, or `None` while it is blocked. -/

def thrName : String := "rust.std.h.Thr"
def thrTy : NTy := .adt thrName [heapTy, .unit]
/-- The continuation of a thread computation that answers an `r`. -/
def thrKTy (r : NTy) : NTy := .arrow r [] thrTy
/-- What one step answers: the rest of the thread and the heap, or `None` when it is blocked. -/
def stepTy : NTy := .adt "rust.std.core::option::Option" [NTy.tuple [thrTy, heapTy]]
/-- The thread form of the function type `A1 -> .. -> An -> R`. -/
def thrFormTy (f : NTy) : NTy :=
  let (ps, r) := uncurryTy f
  curryTy (ps ++ [thrKTy r]) thrTy
/-- The handles of scoped threads: a scope is its id, a join handle the id of its thread (`models/96_threads.nm`). -/
def threadHandle (path : String) : Bool :=
  path == "std::thread::scoped::Scope" || path == "std::thread::scoped::ScopedJoinHandle"

/-- The shape of an algebraic type: what the rules need to build, test and take apart its values. -/
structure AdtShape where
  isEnum : Bool
  /-- Per variant: the number of fields and the explicit discriminant, if any. -/
  variants : Array (Nat × Option Int)
  /-- The names of the fields, per variant. -/
  names : Array (Array String)

/-- Standard-library shapes the rules know (the blobs hold no declaration of an item outside the workspace).  The
models (`rust.std.<path>`) must declare the same constructors in the same order. -/
def stdShape? (path : String) : Option AdtShape :=
  let mk (isEnum : Bool) (vs : List (Nat × Option Int)) : AdtShape :=
    { isEnum, variants := vs.toArray, names := vs.toArray.map fun _ => #[] }
  match path with
  | "core::option::Option" => some (mk true [(0, none), (1, none)])
  | "core::result::Result" => some (mk true [(1, none), (1, none)])
  | "core::cmp::Ordering" => some (mk true [(0, some (-1)), (0, some 0), (0, some 1)])
  | "core::ops::control_flow::ControlFlow" => some (mk true [(1, none), (1, none)])
  | "core::ops::range::Bound" => some (mk true [(1, none), (1, none), (0, none)])
  | "alloc::borrow::Cow" => some (mk true [(1, none), (1, none)])
  | "core::ops::range::Range" => some (mk false [(2, none)])
  | "core::ops::range::RangeFrom" => some (mk false [(1, none)])
  | "core::ops::range::RangeTo" => some (mk false [(1, none)])
  | "core::ops::range::RangeFull" => some (mk false [(0, none)])
  | "core::ops::range::RangeInclusive" => some (mk false [(3, none)])
  | "core::marker::PhantomData" => some (mk false [(0, none)])
  | "core::cell::BorrowError" => some (mk false [(0, none)])
  | "core::cell::BorrowMutError" => some (mk false [(0, none)])
  | "core::sync::atomic::Ordering" => some (mk true [(0, none), (0, none), (0, none), (0, none), (0, none)])
  | "std::sync::poison::PoisonError" => some (mk false [(1, none)])
  | _ => none

def shapeOfDecl (a : AdtDef) : AdtShape :=
  { isEnum := a.kind.val == 1,
    variants := a.variants.toArray.map fun v => (v.fields.length, v.discr.map Int.ofNat),
    names := a.variants.toArray.map fun _ => #[] }

/-- The shape of the algebraic type `d` (workspace items from their blob, standard items from `stdShape?`). -/
def adtShape? (c : TCtx) (d : DefInfo) : Option AdtShape :=
  match d.cls with
  | 0 | 1 => (c.w.adtOf? d.path).map shapeOfDecl
  | 2 | 3 => stdShape? d.path
  | _ => none

/-! ## Interior mutability (the Freeze rule) -/

/-- No interior mutability reachable by value from the type (see `tyNonFree`). -/
def freeTy (c : TCtx) (_fuel : Nat) (ix : Nat) : Bool := !tyNonFree c.cv c.w.nonFree 64 ix

/-- A short rendering of a type, for the detail of a refusal. -/
def showTy (c : TCtx) : Nat → Nat → String
  | 0, _ => "..."
  | fuel + 1, ix =>
    let args := fun (l : List GArg) =>
      ", ".intercalate (l.filterMap fun a => match a with | .ty t => some (showTy c fuel t) | _ => none)
    match c.cv.tys[ix]? with
    | none => "?"
    | some t =>
      match t with
      | .adt d a => ((c.cv.def? d).map (·.path)).getD "?" ++ "<" ++ args a ++ ">"
      | .ref m e => (if m then "&mut " else "&") ++ showTy c fuel e
      | .slice e => "[" ++ showTy c fuel e ++ "]"
      | .array e _ => "[" ++ showTy c fuel e ++ "; N]"
      | .tuple ts => "(" ++ ", ".intercalate (ts.map (showTy c fuel)) ++ ")"
      | .closure d _ => "closure " ++ ((c.cv.def? d).map (·.path)).getD "?"
      | .param _ n => c.cv.str n
      | .str => "str" | .bool => "bool" | .char => "char"
      | .sint k => (["isize","i8","i16","i32","i64","i128"].getD k.val "i?")
      | .uint k => (["usize","u8","u16","u32","u64","u128"].getD k.val "u?")
      | .float k => (["f16","f32","f64","f128"].getD k.val "f?")
      | .fnItem d _ => "fn " ++ ((c.cv.def? d).map (·.path)).getD "?"
      | .dyn ps =>
        "dyn " ++ " + ".intercalate (ps.map fun p => match p with
          | .trait d a => ((c.cv.def? d).map (·.path)).getD "?" ++ "<" ++ args a ++ ">"
          | .proj d a t => "proj " ++ ((c.cv.def? d).map (·.path)).getD "?" ++ "<" ++ args a ++ ">"
              ++ (match t with | .ty t => "=" ++ showTy c fuel t | _ => "")
          | .auto d => ((c.cv.def? d).map (·.path)).getD "?")
      | _ => "type"

/-- A type as rustc prints it in the readable path of an impl (`<std::string::String as std::convert::From<&str>>`):
the readable paths of its items, the default allocator argument left out. -/
def dispTy (c : TCtx) : Nat → Nat → String
  | 0, _ => "..."
  | fuel + 1, ix =>
    let isGlobal := fun (t : Nat) => (match c.cv.tys[t]? with
      | some (.adt d _) => ((c.cv.def? d).map (·.path)) == some "alloc::alloc::Global"
      | _ => false : Bool)
    let args := fun (l : List GArg) =>
      let xs := l.filterMap fun a => match a with | .ty t => if isGlobal t == true then none else some (dispTy c fuel t) | _ => none
      if xs.isEmpty then "" else "<" ++ ", ".intercalate xs ++ ">"
    match c.cv.tys[ix]? with
    | none => "?"
    | some t =>
      match t with
      | .adt d a => ((c.cv.def? d).map (·.display)).getD "?" ++ args a
      | .ref m e => (if m then "&mut " else "&") ++ dispTy c fuel e
      | .slice e => "[" ++ dispTy c fuel e ++ "]"
      | .array e _ => "[" ++ dispTy c fuel e ++ "; N]"
      | .tuple ts => "(" ++ ", ".intercalate (ts.map (dispTy c fuel)) ++ ")"
      | .str => "str" | .bool => "bool" | .char => "char"
      | .sint k => (["isize","i8","i16","i32","i64","i128"].getD k.val "i?")
      | .uint k => (["usize","u8","u16","u32","u64","u128"].getD k.val "u?")
      | .float k => (["f16","f32","f64","f128"].getD k.val "f?")
      | _ => "?"

/-- The type mentions no type parameter. -/
def tyClosed (c : TCtx) : Nat → Nat → Bool
  | 0, _ => false
  | fuel + 1, ix =>
    let args := fun (l : List GArg) => l.all fun a => match a with | .ty t => tyClosed c fuel t | _ => true
    match c.cv.tys[ix]? with
    | none => false
    | some t =>
      match t with
      | .param _ _ | .alias _ _ _ | .bound | .placeholder | .infer | .error => false
      | .adt _ a | .closure _ a | .fnItem _ a | .coroutine _ a => args a
      | .array e _ | .slice e | .ref _ e | .rawPtr _ e | .pattern e => tyClosed c fuel e
      | .tuple ts => ts.all (tyClosed c fuel)
      | .fnPtr _ _ _ ts => ts.all (tyClosed c fuel)
      | _ => true

/-- The name of the model for one instance of a standard item: `<name>@<type arguments>` (NAMING.md). -/
def instanceName (c : TCtx) (name : String) (args : List GArg) : Option String :=
  let tys := args.filterMap fun a => match a with | .ty t => some t | _ => none
  if tys.all (tyClosed c 16) then
    some (name ++ "@" ++ ",".intercalate (tys.map (showTy c 8)))
  else none

/-! ## Types -/

def intTy (signed : Bool) (k : Nat) : NTy :=
  if signed then
    match k with | 0 => .i64 | 1 => .i8 | 2 => .i16 | 3 => .i32 | 4 => .i64 | _ => .i128
  else
    match k with | 0 => .u64 | 1 => .u8 | 2 => .u16 | 3 => .u32 | 4 => .u64 | _ => .u128

/-- The kernel width of a Rust integer type index, with its signedness (`isize` and `usize` are 64 bits). -/
def intWidth? : RustMir.Ty → Option Noema.IntWidth
  | .sint k => some (match k.val with | 0 => .i64 | 1 => .i8 | 2 => .i16 | 3 => .i32 | 4 => .i64 | _ => .i128)
  | .uint k => some (match k.val with | 0 => .u64 | 1 => .u8 | 2 => .u16 | 3 => .u32 | 4 => .u64 | _ => .u128)
  | _ => none

/-- The closure kind of a closure type's arguments (`i8` Fn, `i16` FnMut, `i32` FnOnce), 0 / 1 / 2. -/
def closureKindRaw? (c : TCtx) (args : List GArg) : Option Nat :=
  match args.getLast? with
  | none => none
  | some _ =>
    match args.reverse with
    | _ :: _ :: .ty k :: _ =>
      match c.cv.tys[k]? with
      | some (.sint 1) => some 0
      | some (.sint 2) => some 1
      | some (.sint 3) => some 2
      | _ => none
    | _ => none

/-- The signature of a closure type: the input types (untupled) and the output, as type indices. -/
def closureSig? (c : TCtx) (args : List GArg) : Option (List Nat × Nat) :=
  match args.reverse with
  | _ :: .ty s :: _ =>
    match c.cv.tys[s]? with
    | some (.fnPtr _ _ _ tys) =>
      match tys.reverse with
      | out :: ins =>
        match ins with
        | [inp] =>
          match c.cv.tys[inp]? with
          | some (.tuple xs) => some (xs, out)
          | _ => none
        | _ => none
      | [] => none
    | _ => none
  | _ => none

/-- The captured-value types of a closure type (its last argument is the tuple of them). -/
def closureUpvars? (c : TCtx) (args : List GArg) : Option (List Nat) :=
  match args.getLast? with
  | some (.ty u) =>
    match c.cv.tys[u]? with
    | some (.tuple xs) => some xs
    | _ => none
  | _ => none

/-- The type carries a `&mut` (see `tyCarries`). -/
def carriesTy (c : TCtx) (ix : Nat) : Bool := tyCarries c.cv c.w.carries 64 ix

/-- Does the closure `d` write to its captures? -/
def closureWrites (c : TCtx) (d : Nat) : Bool :=
  match (c.cv.def? d).bind fun di => c.w.body.get? di.path with
  | some l =>
    match (c.w.crates[l.crate]?).bind fun cv => cv.bodies[l.idx]? with
    | some b => bodyWritesCaptures b
    | none => true
  | none => true

/-- The closure kind as the rules treat it: only a closure that writes to what it captures is state-passing (kind 1,
whatever its declared kind: an `FnOnce` over borrows it only reads is a plain function). -/
def closureKind? (c : TCtx) (d : Nat) (args : List GArg) : Option Nat :=
  match closureKindRaw? c args with
  | some 0 => some 0
  | some k => if closureWrites c d then some 1 else some (if k == 1 then 0 else k)
  | none => none

def closureKindIs1 (c : TCtx) (d : Nat) (a : List GArg) : Bool := closureKind? c d a == some 1

/-- A `dyn Fn(A, B) -> C` or `dyn FnOnce(..)`: the closure kind (0 Fn, 2 FnOnce, 1 FnMut), the argument types and the
result type. -/
def dynFnSig? (c : TCtx) (ix : Nat) : Option (Nat × List Nat × Nat) :=
  match c.cv.tys[ix]? with
  | some (.dyn ps) =>
    let kind : Option (Nat × List Nat) := ps.findSome? fun p => match p with
      | .trait d [.ty t] =>
        let k := match (c.cv.def? d).map (·.path) with
          | some "core::ops::function::Fn" => some 0
          | some "core::ops::function::FnMut" => some 1
          | some "core::ops::function::FnOnce" => some 2
          | _ => none
        match k, c.cv.tys[t]? with
        | some k, some (.tuple xs) => some (k, xs)
        | _, _ => none
      | _ => none
    let out : Option Nat := ps.findSome? fun p => match p with
      | .proj _ _ (.ty t) => some t
      | _ => none
    match kind, out with
    | some (k, ins), some o => some (k, ins, o)
    | _, _ => none
  | _ => none


/-- `dyn Debug` and `dyn Display` when the models are linked: the `fmt` of the value, awaiting the formatter. -/
def fmtThunkTy : NTy :=
  .arrow (.adt "rust.std.h.Fmt" []) []
    (.adt "rust.tuple.2" [.adt "rust.std.core::result::Result" [.unit, .adt "rust.std.core::fmt::Error" []], .adt "rust.std.h.Fmt" []])

/-- An in-out value: a `&mut`, or a value holding one.  Its final value is returned with the result. -/
def isOutTy (c : TCtx) (ix : Nat) : Bool :=
  match c.cv.tys[ix]? with
  | some (.ref false _) => false
  | some (.ref true e) =>
    -- a `&mut` to a closure is in-out only when the closure writes to its captures
    match c.cv.tys[e]? with
    | some (.closure cd a) => closureKindIs1 c cd a
    | _ => carriesTy c ix
  | some (.closure cd a) => closureKindIs1 c cd a
  | some (.param i _) => (c.fnBounds.find? (·.param == i)).any (fun b => b.kind == 1 || b.kind == 2)
  | _ => carriesTy c ix

/-- Whether the closure `cd` threads the heap (its body uses a cell). -/
def closureHeap (c : TCtx) (cd : Nat) : Bool :=
  match c.cv.defs[cd]? with
  | some di => c.w.heapBodies.contains di.path
  | none => false

/-- Is the closure `cd` a thread computation (`World.thrBodies`)? -/
def closureThr (c : TCtx) (cd : Nat) : Bool :=
  match c.cv.defs[cd]? with
  | some di => c.w.thrBodies.contains di.path
  | none => false

/-- The host effects the closure `cd`'s body may perform (`World.effs`). -/
def closureEffs (c : TCtx) (cd : Nat) : List String :=
  match c.cv.defs[cd]? with
  | some di => c.w.effs.getD di.path []
  | none => []

def isMutRef (c : TCtx) (ix : Nat) : Bool :=
  match c.cv.tys[ix]? with
  | some (.ref true _) => true
  | _ => false

/-- The value of a `typenum` unsigned-integer type: `UTerm` is 0, `UInt<U, B0>` is `2u` and `UInt<U, B1>` is `2u + 1`.
The length of a `generic_array::GenericArray<T, N>` (`NAMING.md`, "generic_array"). -/
def typenumVal? (c : TCtx) : Nat → Nat → Option Nat
  | 0, _ => none
  | fuel + 1, ix =>
    match c.cv.tys[ix]? with
    | some (.adt d a) =>
      match (c.cv.def? d).map (·.path), a with
      | some "typenum::uint::UTerm", _ => some 0
      | some "typenum::uint::UInt", [.ty u, .ty b] => do
        let v ← typenumVal? c fuel u
        match c.cv.tys[b]? with
        | some (.adt bd _) =>
          match (c.cv.def? bd).map (·.path) with
          | some "typenum::bit::B0" => some (2 * v)
          | some "typenum::bit::B1" => some (2 * v + 1)
          | _ => none
        | _ => none
      | _, _ => none
    | _ => none

mutual
/-- The Noema type of the Rust type at `ix`. -/
def tyTr (c : TCtx) : Nat → Nat → Tr NTy
  | 0, _ => refuse "type:too-deep"
  | fuel + 1, ix =>
    match c.cv.tys[ix]? with
    | none => refuse "type:unbound" s!"type index {ix}"
    | some t =>
      match t with
      | .bool => pure .bool
      | .char => pure .char
      | .sint k => pure (intTy true k.val)
      | .uint k => pure (intTy false k.val)
      | .float k => match k.val with
        | 1 => pure .f32
        | 2 => pure .f64
        | _ => refuse "type:f16-f128"
      | .adt d a => do
        let di ← (c.cv.def? d).elim (refuse "type:unbound" "adt def") pure
        let lastTy : Option Nat := a.foldl (fun r g => match g with | .ty t => some t | _ => r) none
        let firstTy : Option Nat := a.findSome? fun g => match g with | .ty t => some t | _ => none
        if di.cls == 4 then refuse "type:foreign" di.path
        else if c.w.badAdts.contains di.path then refuse "type:adt-refused" di.path
        else if threadHandle di.path then pure .u64
        else if (cellKind? di.path).isSome then
          -- a cell is the id of its content in the heap; the content type must be known for the heap to hold it
          match lastTy with
          | some t =>
            if !tyClosed c 16 t then
              if c.sigOnly then pure .u64 else refuse "type:cell-generic" (showTy c 6 t)
            else do
              let _ ← tyTr c fuel t
              pure .u64
          | none => refuse "type:unbound" "cell content"
        else if di.path == "alloc::rc::Rc" || di.path == "alloc::sync::Arc" || di.path == "alloc::boxed::Box" then
          -- a reference-counted pointer is the shared value itself: the sharing flows through the cells inside
          match firstTy with
          | some t => tyTr c fuel t
          | none => refuse "type:unbound" "Rc content"
        else
          match ← stdAdtTr c fuel ix di.path a with
          | some t => pure t
          | none =>
          let ts ← match gargsTr c fuel a with
            | .error e => if e.name == "type:mut-reference" then refuse e.name (di.path ++ "<&mut " ++ e.detail ++ ">") else .error e
            | .ok ts => pure ts
          pure (.adt (defName di) (ts ++ (← slotArgsTr c fuel d a di.path)))
      | .foreignTy _ => refuse "type:foreign"
      | .str => pure .str
      | .array e _ => do pure (.array (← tyTr c fuel e))
      | .pattern _ => refuse "type:pattern"
      | .slice e => do pure (.array (← tyTr c fuel e))
      | .rawPtr _ e =>
        -- a pointer to a slice or a string, which only measures it (`&raw const (fake) *s`, `PtrMetadata`), is its value
        match c.cv.tys[e]? with
        | some (.slice _) | some .str => tyTr c fuel e
        | _ => refuse "type:raw-pointer"
      | .ref isMut e =>
        -- a `&mut` is only translated at the top of a local, a parameter or a captured value (`valTyIx`); nested in a
        -- type it is a stored reference, which the in-out rules do not cover
        if isMut then tyTr c fuel e
        else if freeTy c 64 e then tyTr c fuel e
        else refuse "type:ref-to-interior-mutable" (showTy c 6 e)
      | .fnItem d a => do
        let di ← (c.cv.def? d).elim (refuse "type:unbound" "fn def") pure
        match c.w.body.get? di.path with
        | none =>
          -- a standard-library item: its signature is in the callee records
          match c.w.calleeRec.get? di.path with
          | none => refuse "type:fn-item-std" di.path
          | some l =>
            match (c.w.crates[l.crate]?).bind (fun cv => (cv.callees[l.idx]?).map (fun r => (cv, r))) with
            | some (cv, r) =>
              match r.sig with
              | none => refuse "item:no-signature" di.path
              | some s =>
                let cc : TCtx := { c with cv := cv, fnBounds := fnBoundsOf cv r.generics.preds, sigOnly := true }
                let ts ← gargsTr c fuel a
                let sg ← sigTrOut cc fuel s.tys [] false
                pure (sg.subst ts)
            | none => refuse "type:fn-item-std" di.path
        | some l =>
          match (c.w.crates[l.crate]?).bind (fun cv => (cv.bodies[l.idx]?).map (fun b => (cv, b))) with
          | some (cv, b) =>
            match b.sig with
            | none => refuse "item:no-signature" di.path
            | some s =>
              let cc : TCtx := { c with cv := cv, fnBounds := c.w.boundsFor cv di.path b.generics.preds }
              let ts ← gargsTr c fuel a
              let sg ← sigTrOut cc fuel s.tys [] (c.w.heapBodies.contains di.path) (c.w.effs.getD di.path [])
              pure (sg.subst ts)
          | none => refuse "type:fn-item-std" di.path
      | .fnPtr _ v _ tys =>
        if v then refuse "type:fn-pointer-variadic" else do
        -- a pointer type that a function threading the heap is stored in threads the heap (`World.heapPtrs`)
        let pure_ ← sigTr c fuel tys
        if c.w.heapPtrs.contains pure_.fmt then sigTrOut c fuel tys [] true else pure pure_
      | .unsafeBinder => refuse "type:unsafe-binder"
      | .dyn _ =>
        if !c.w.models.isEmpty && (showTy c 8 ix == "dyn core::fmt::Debug<>" || showTy c 8 ix == "dyn core::fmt::Display<>") then
          pure fmtThunkTy
        else
        match dynFnSig? c ix with
        | some (1, _, _) => refuse "type:dyn" "dyn FnMut"
        -- a function shared between threads is a thread computation (WG-6545)
        | some (_, ins, out) =>
          if !c.w.models.isEmpty && syncDynFn c.cv.defs c.cv.tys 4 ix then do
            pure (thrFormTy (← sigTrOut c fuel (ins ++ [out]) []))
          -- `dyn Fn` and `dyn FnOnce` are the closure value itself, an arrow
          else sigTrOut c fuel (ins ++ [out]) []
        -- any other trait object is the sum of the concrete types it is made from (Dyn.lean)
        | none => pure (.adt (dynName (showTy c 8 ix)) [])
      | .closure cd a =>
        match closureKind? c cd a, closureSig? c a with
        -- a closure that runs on a thread is a thread computation, whatever its kind (WG-6545)
        | some _, some (ins, out) =>
          if closureThr c cd then do pure (thrFormTy (← sigTrOut c fuel (ins ++ [out]) [])) else
          if closureKind? c cd a == some 1 then upvarsTr c fuel a
          else sigTrOut c fuel (ins ++ [out]) [] (closureHeap c cd) (closureEffs c cd)
        | some 1, _ => upvarsTr c fuel a
        | _, _ => refuse "type:unbound" "closure signature"
      | .coroutineClosure _ _ | .coroutine _ _ | .coroutineWitness _ _ => refuse "type:coroutine"
      | .never => pure NTy.never
      | .tuple ts => do
        -- a `&mut` element is the value of its referent, as a field of a struct is (the in-out rules, `Census.adtDecl`)
        let r ← ts.mapM (valTyIx c fuel)
        pure (NTy.tuple r)
      | .alias k d _ =>
        match c.aliasVars.lookup ix with
        | some v => pure (.tvar v)
        | none => refuse "type:assoc-projection" (toString k.val ++ " " ++ (((c.cv.def? d).map (·.path)).getD "?"))
      | .param i _ =>
        match c.fnBounds.find? (·.param == i) with
        | none => pure (.tvar i)
        | some b =>
          if b.kind == 9 then pure (.adt "rust.std.h.Sip" [])
          else if b.kind != 0 then do
            -- an `FnMut` or `FnOnce` parameter is the pair of its code and its state (`NAMING.md`); the type parameter is the state
            let ins ← tysTr c fuel b.ins
            let out ← tyTr c fuel b.out
            pure (NTy.tuple [curryTy (.tvar i :: (if ins.isEmpty then [Noema.Ty.unit] else ins)) (NTy.tuple [out, .tvar i]), .tvar i])
          else sigTrOut c fuel (b.ins ++ [b.out]) []
      | .bound | .placeholder | .infer | .error => refuse "type:unbound" "unresolved type"
/-- The value type of a local, a parameter or a captured value: a `&mut T` at the top is the value of `T` (in-out
parameter or statically known alias of a place), anything else is its type. -/
def valTyIx (c : TCtx) (fuel : Nat) (ix : Nat) : Tr NTy :=
  match c.cv.tys[ix]? with
  | some (.ref true e) => tyTr c fuel e
  | _ => tyTr c fuel ix

def tysTr (c : TCtx) (fuel : Nat) : List Nat → Tr (List NTy)
  | [] => pure []
  | t :: ts => do
    let a ← tyTr c fuel t
    let r ← tysTr c fuel ts
    pure (a :: r)
def gargsTr (c : TCtx) (fuel : Nat) : List GArg → Tr (List NTy)
  | [] => pure []
  | a :: as => do
    let x ← match a with
      | .ty t => tyTr c fuel t
      | _ => pure .unit
    let r ← gargsTr c fuel as
    pure (x :: r)
/-- The type arguments of a closure's code: its parent's then its own.  The closure's copy of an `FnMut`/`FnOnce`
parameter of its parent is that parameter's state, as in the parent (`tyTr`: the parameter's value is the pair of its
code and its state; the type parameter is the state). -/
def closureTargsTr (c : TCtx) (fuel : Nat) (args : List GArg) : Tr (List NTy) :=
  args.mapM fun (g : GArg) => (match g with
    | GArg.ty t => match c.cv.tys[t]? with
      | some (.param i _) =>
        match c.fnBounds.find? (fun bd => bd.param == i) with
        | some bd => if bd.kind != 0 && bd.kind != 9 then pure (Noema.Ty.tvar i) else tyTr c fuel t
        | none => tyTr c fuel t
      | _ => tyTr c fuel t
    | _ => pure Noema.Ty.unit : Tr NTy)

/-- The tuple of the captured values of a closure type. -/
def upvarsTr (c : TCtx) (fuel : Nat) (args : List GArg) : Tr NTy :=
  match closureUpvars? c args with
  | none => refuse "item:closure-kind"
  | some us => do
    let ts ← us.mapM (valTyIx c fuel)
    pure (NTy.tuple ts)

/-- A function signature (inputs then output, as the blob lists them) as a curried arrow.  A `&mut` input is an
in-out parameter: the result is the tuple of the declared result, then `outs`, then the final value of each such input. -/
def sigTrOut (c : TCtx) (fuel : Nat) (tys : List Nat) (outs : List NTy) (h : Bool := false) (effs : List String := []) :
    Tr NTy :=
  match tys.reverse with
  | [] => refuse "item:no-signature"
  | out :: insRev => do
    let ins := insRev.reverse
    let ps0 ← ins.mapM (valTyIx c fuel)
    -- a function with no arguments takes one `unit`
    let ps := if ps0.isEmpty then [Noema.Ty.unit] else ps0
    let r ← match tyTr c fuel out with
      | .error e => if e.name == "type:mut-reference" then refuse e.name ("returned " ++ e.detail) else .error e
      | .ok r => pure r
    let muts ← (ins.filter (isOutTy c)).mapM (valTyIx c fuel)
    let hs := if h then [heapTy] else []
    pure (curryTy (ps ++ hs) (match outs ++ muts ++ hs with | [] => r | os => NTy.tuple (r :: os)) effs)


/-- The output type of the callable type `ix` (a closure, a fn item, a fn pointer): what `Map`'s function returns. -/
def callOutTy (c : TCtx) : Nat → Nat → Tr NTy
  | 0, _ => refuse "type:too-deep"
  | fuel + 1, ix =>
    match c.cv.tys[ix]? with
    | some (.closure _ a) =>
      match closureSig? c a with
      | some (_, out) => valTyIx c fuel out
      | none => refuse "type:std-item" "closure signature"
    | _ => do pure (uncurryTy (← tyTr c fuel ix)).2

/-- The payload of an `Option` type. -/
def optionPayload (t : NTy) : Tr NTy :=
  match t with
  | .adt "rust.std.core::option::Option" [b] => pure b
  | _ => refuse "type:std-item" "an Option was expected"

/-- The `Item` of `IntoIterator` for a kernel type: the element of an array, an option, or an iterator. -/
def intoItemK (t : NTy) : Tr NTy :=
  match t with
  | .array e => pure e
  | .adt "rust.std.core::option::Option" [e] => pure e
  | .adt "rust.std.h.Iter" [e] => pure e
  | .adt "rust.std.h.IterE" [e] => pure e
  | .adt "rust.std.h.BMap" [k, v] => pure (match v with | .unit => k | _ => NTy.tuple [k, v])
  | _ => refuse "type:std-item" "IntoIterator of this type"

/-- The `Item` of the iterator type at `ix` (the models' `Iter T` carries it, `NAMING.md`). -/
def itemTy (c : TCtx) : Nat → Nat → Tr NTy
  | 0, _ => refuse "type:too-deep"
  | fuel + 1, ix =>
    match c.cv.tys[ix]? with
    | some (.adt d a) =>
      match (c.cv.def? d).map (·.path) with
      | none => refuse "type:std-item" "iterator definition"
      | some p =>
        let tys := a.filterMap fun g => match g with | .ty t => some t | _ => none
        let arg := fun (i : Nat) => (tys[i]?).elim (refuse "type:std-item" p) pure
        let tr := fun (i : Nat) => do tyTr c fuel (← arg i)
        let item := fun (i : Nat) => do itemTy c fuel (← arg i)
        let out := fun (i : Nat) => do callOutTy c fuel (← arg i)
        let pair := fun (x y : NTy) => NTy.tuple [x, y]
        match p with
        | "core::slice::iter::Iter" | "alloc::vec::into_iter::IntoIter" | "core::array::iter::IntoIter"
        | "core::option::IntoIter" | "core::option::Iter" | "core::iter::sources::once::Once"
        | "core::iter::sources::repeat::Repeat" | "core::iter::sources::repeat_n::RepeatN"
        | "core::iter::sources::successors::Successors" | "alloc::collections::btree::set::Iter"
        | "alloc::collections::btree::set::IntoIter" | "alloc::collections::btree::set::Union"
        | "alloc::collections::btree::set::Difference" | "alloc::collections::btree::set::Intersection"
        | "core::ops::range::Range" | "core::ops::range::RangeInclusive" | "core::ops::range::RangeFrom" => tr 0
        | "core::iter::adapters::filter::Filter" | "core::iter::adapters::skip::Skip" | "core::iter::adapters::take::Take"
        | "core::iter::adapters::rev::Rev" | "core::iter::adapters::cloned::Cloned" | "core::iter::adapters::copied::Copied"
        | "core::iter::adapters::take_while::TakeWhile" | "core::iter::adapters::chain::Chain"
        | "core::iter::adapters::peekable::Peekable" | "core::iter::adapters::fuse::Fuse"
        | "core::iter::adapters::step_by::StepBy" | "core::iter::adapters::skip_while::SkipWhile" => item 0
        | "core::iter::adapters::map::Map" => out 1
        | "core::iter::adapters::filter_map::FilterMap" => do optionPayload (← out 1)
        | "core::iter::adapters::map_while::MapWhile" => do optionPayload (← out 1)
        | "core::iter::adapters::scan::Scan" => do optionPayload (← out 2)
        | "core::iter::sources::from_fn::FromFn" => do optionPayload (← out 0)
        | "core::iter::adapters::enumerate::Enumerate" => do pure (pair .u64 (← item 0))
        | "core::iter::adapters::zip::Zip" => do pure (pair (← item 0) (← item 1))
        | "core::iter::adapters::flatten::FlatMap" => do intoItemK (← tr 1)
        | "core::iter::adapters::flatten::Flatten" => do intoItemK (← item 0)
        | "core::iter::adapters::inspect::Inspect" => item 0
        | "core::str::iter::Chars" => pure .char
        | "core::str::iter::CharIndices" => pure (pair .u64 .char)
        | "core::str::iter::Bytes" => pure .u8
        | "core::str::iter::MatchIndices" => pure (pair .u64 .str)
        | "core::str::iter::Split" | "core::str::iter::RSplit" | "core::str::iter::SplitWhitespace"
        | "core::str::iter::SplitInclusive" | "core::str::iter::Lines" => pure .str
        | "core::slice::iter::Windows" | "core::slice::iter::Chunks" | "core::slice::iter::ChunkBy" => do
          pure (.array (← tr 0))
        | "alloc::collections::btree::map::Iter" | "alloc::collections::btree::map::IntoIter"
        | "alloc::collections::btree::map::Range" => do pure (pair (← tr 0) (← tr 1))
        | "alloc::collections::btree::map::Keys" => tr 0
        | "alloc::collections::btree::map::Values" | "alloc::collections::btree::map::IntoValues" => tr 1
        | _ => refuse "type:std-adt-shape" p
    | _ => refuse "type:std-item" "an iterator type was expected"

/-- The paths of the standard-library iterator types (every one is the models' `Iter Item`). -/
def iterPaths : List String :=
  ["core::slice::iter::Iter", "alloc::vec::into_iter::IntoIter", "core::array::iter::IntoIter",
   "core::option::IntoIter", "core::option::Iter", "core::iter::sources::once::Once",
   "core::iter::sources::repeat::Repeat", "core::iter::sources::repeat_n::RepeatN",
   "core::iter::sources::successors::Successors", "alloc::collections::btree::set::Iter",
   "alloc::collections::btree::set::IntoIter", "alloc::collections::btree::set::Union",
   "alloc::collections::btree::set::Difference", "alloc::collections::btree::set::Intersection",
   "core::iter::adapters::filter::Filter", "core::iter::adapters::skip::Skip", "core::iter::adapters::take::Take",
   "core::iter::adapters::rev::Rev", "core::iter::adapters::cloned::Cloned", "core::iter::adapters::copied::Copied",
   "core::iter::adapters::take_while::TakeWhile", "core::iter::adapters::chain::Chain",
   "core::iter::adapters::peekable::Peekable", "core::iter::adapters::fuse::Fuse",
   "core::iter::adapters::step_by::StepBy", "core::iter::adapters::skip_while::SkipWhile",
   "core::iter::adapters::map::Map", "core::iter::adapters::filter_map::FilterMap",
   "core::iter::adapters::map_while::MapWhile", "core::iter::adapters::scan::Scan",
   "core::iter::sources::from_fn::FromFn", "core::iter::adapters::enumerate::Enumerate",
   "core::iter::adapters::zip::Zip", "core::iter::adapters::flatten::FlatMap",
   "core::iter::adapters::flatten::Flatten", "core::iter::adapters::inspect::Inspect",
   "core::str::iter::Chars", "core::str::iter::CharIndices", "core::str::iter::Bytes",
   "core::str::iter::MatchIndices", "core::str::iter::Split", "core::str::iter::RSplit",
   "core::str::iter::SplitWhitespace", "core::str::iter::SplitInclusive", "core::str::iter::Lines",
   "core::slice::iter::Windows", "core::slice::iter::Chunks", "core::slice::iter::ChunkBy",
   "alloc::collections::btree::map::Iter", "alloc::collections::btree::map::IntoIter",
   "alloc::collections::btree::map::Range", "alloc::collections::btree::map::Keys",
   "alloc::collections::btree::map::Values", "alloc::collections::btree::map::IntoValues"]

/-- An iterator type that holds a closure which writes its captures, or one whose body threads the heap (it uses a
cell), directly or through the iterators it adapts: the models run it as an `IterH`, whose steps thread the heap
(`NAMING.md`, `@heap`).  It is the same test the call takes to choose the `@heap` model, so a local's type and the value
the call gives it agree. -/
def iterStateful (c : TCtx) : Nat → Nat → Bool
  | 0, _ => false
  | f + 1, ix =>
    match c.cv.tys[ix]? with
    | some (.closure cd a) => closureKind? c cd a == some 1 || closureHeap c cd
    -- a cell operation as the adapter's function (`.map(OnceLock::into_inner)`, WG-6545)
    | some (.fnItem d _) => ((c.cv.def? d).map fun di => (di.cls == 2 || di.cls == 3) && (heapOp? di.display).isSome).getD false
    | some (.ref _ t) => iterStateful c f t
    | some (.adt d a) =>
      match (c.cv.def? d).map (·.path) with
      | some p => iterPaths.contains p && a.any fun g => match g with | .ty t => iterStateful c f t | _ => false
      | none => false
    | _ => false

/-- Does the iterator type at `ix` hold a function that performs host effects (WG-6519)?  Its values are then the
`@eff` models' `IterE`, whose functions perform the program effect list (`NAMING.md` "Effects"); the same test chooses
the `@eff` model at a call, so a local's type and the value the call gives it agree. -/
def iterEffectful (c : TCtx) : Nat → Nat → Bool
  | 0, _ => false
  | f + 1, ix =>
    match c.cv.tys[ix]? with
    | some (.closure cd _) => !(closureEffs c cd).isEmpty
    | some (.fnItem d _) => match c.cv.def? d with
      | some di => !(c.w.effs.getD di.path []).isEmpty
      | none => false
    | some (.ref _ t) => iterEffectful c f t
    | some (.adt d a) =>
      match (c.cv.def? d).map (·.path) with
      | some p => iterPaths.contains p && a.any fun g => match g with | .ty t => iterEffectful c f t | _ => false
      | none => false
    | _ => false

/-- A standard-library algebraic type the models represent otherwise (`NAMING.md`, the types table).  `none` when the
type is its own algebraic type, or when the models are not linked. -/
def stdAdtTr (c : TCtx) : Nat → Nat → String → List GArg → Tr (Option NTy)
  | 0, _, _, _ => refuse "type:too-deep"
  | fuel + 1, ix, p, a =>
    if c.w.models.isEmpty then pure none else
    let tys := a.filterMap fun g => match g with | .ty t => some t | _ => none
    let arg := fun (i : Nat) => (tys[i]?).elim (refuse "type:std-item" p) pure
    let tr := fun (i : Nat) => do tyTr c fuel (← arg i)
    match p with
    | "alloc::vec::Vec" | "alloc::collections::vec_deque::VecDeque" => do pure (some (.array (← tr 0)))
    | "alloc::string::String" => pure (some .str)
    -- a path is its text (`plugins/rust/std/models/88_path.nm`): `Path`, `PathBuf` and `path::Display` are the one type
    -- `PathBuf`, whose order and equality are component-wise; `OsStr` and `OsString` are `str`
    | "std::path::Path" | "std::path::PathBuf" | "std::path::Display" => pure (some (.adt "rust.std.std::path::PathBuf" []))
    | "std::ffi::os_str::OsStr" | "std::ffi::os_str::OsString" => pure (some .str)
    -- an `Instant` is the stated clock reading (`89b_inputs.nm`); a `NonZero<T>` is its `T`
    | "std::time::Instant" => pure (some .u64)
    -- `Ancestors` is the iterator of the path and its parents (`88_path.nm`)
    | "std::path::Ancestors" | "std::env::SplitPaths" => pure (some (.adt "rust.std.h.Iter" [.adt "rust.std.std::path::PathBuf" []]))
    | "core::num::nonzero::NonZero" => do pure (some (← tr 0))
    -- `ReadDir` is the iterator of the entries (`89_io.nm`)
    | "std::fs::ReadDir" => pure (some (.adt "rust.std.h.Iter" [.adt "rust.std.core::result::Result"
        [.adt "rust.std.std::fs::DirEntry" [], .adt "rust.std.std::io::error::Error" []]]))
    -- the trusted base's fixed-length array (`NAMING.md`, "generic_array"): its length is a type, the value an array
    | "generic_array::GenericArray" => do pure (some (.array (← tr 0)))
    | "alloc::borrow::Cow" => do pure (some (← tr 0))
    | "core::mem::maybe_uninit::MaybeUninit" | "core::mem::manually_drop::ManuallyDrop"
    | "core::mem::maybe_dangling::MaybeDangling" => do pure (some (← tr 0))
    | "alloc::collections::btree::map::BTreeMap" => do pure (some (.adt "rust.std.h.BMap" [← tr 0, ← tr 1]))
    | "alloc::collections::btree::set::BTreeSet" => do pure (some (.adt "rust.std.h.BMap" [← tr 0, .unit]))
    | "std::collections::hash::map::HashMap" => do pure (some (.adt "rust.std.h.HMap" [← tr 0, ← tr 1]))
    | "std::collections::hash::set::HashSet" => do pure (some (.adt "rust.std.h.HMap" [← tr 0, .unit]))
    | "core::fmt::Formatter" => pure (some (.adt "rust.std.h.Fmt" []))
    | "core::fmt::Arguments" => pure (some (.adt "rust.std.h.Arguments" []))
    | "core::fmt::rt::Argument" => pure (some (.adt "rust.std.h.Argument" []))
    -- the types that hold a `&mut` (`NAMING.md`, "Returned `&mut`"): lifetimes and the allocator are not arguments
    | "core::slice::iter::IterMut" => do pure (some (.adt ("rust.std." ++ p) [← tr 0]))
    | "alloc::collections::btree::map::entry::Entry" | "alloc::collections::btree::map::ValuesMut" =>
      do pure (some (.adt ("rust.std." ++ p) [← tr 0, ← tr 1]))
    | "core::fmt::builders::DebugStruct" | "core::fmt::builders::DebugTuple" => pure (some (.adt ("rust.std." ++ p) []))
    | _ =>
      -- the iterator of an `Option<&mut T>` is an in-place iterator of at most one element, as `IterMut` is, and the
      -- zip of an `IterMut` with another iterator is an in-place iterator of the pairs
      let mutOpt := p == "core::option::IntoIter" && (match (tys.head?).bind fun t => c.cv.tys[t]? with
        | some (.ref true _) => true | _ => false)
      if mutOpt then do
        let e ← match (tys.head?).bind fun t => c.cv.tys[t]? with | some (.ref true e) => pure e | _ => refuse "type:std-item" p
        pure (some (.adt "rust.std.core::slice::iter::IterMut" [← tyTr c fuel e]))
      else
      let zipMut : Option Nat := if p != "core::iter::adapters::zip::Zip" then none else
        match tys with
        | t0 :: t1 :: _ =>
          match c.cv.tys[t0]? with
          | some (.adt d0 _) => if ((c.cv.def? d0).map (·.path)) == some "core::slice::iter::IterMut" then some t1 else none
          | _ => none
        | _ => none
      if let some t1 := zipMut then do
        let a0 ← tr 0
        match a0 with
        | .adt "rust.std.core::slice::iter::IterMut" [t] => pure (some (.adt "rust.std.core::slice::iter::IterMut" [NTy.tuple [t, ← itemTy c fuel t1]]))
        | _ => refuse "type:std-item" p
      else
      if iterPaths.contains p then do
        let eff := iterEffectful c 6 ix
        if iterStateful c 6 ix then
          -- an iterator that holds a closure writing its captures and performing effects: the `@heap@eff` models' kind
          if eff then pure (some (.adt "rust.std.h.IterHE" [heapTy, ← itemTy c fuel ix]))
          else pure (some (.adt "rust.std.h.IterH" [heapTy, ← itemTy c fuel ix]))
        else if eff then pure (some (.adt "rust.std.h.IterE" [← itemTy c fuel ix]))
        else pure (some (.adt "rust.std.h.Iter" [← itemTy c fuel ix]))
      else pure none

/-- The values of an ADT's alias slots at the closed arguments `a`, its extra type arguments (FORMAT.md 5.9, `NAMING.md`):
from the projection record of `d<a>`, translated in the crate that wrote it. -/
def slotArgsTr (c : TCtx) : Nat → Nat → List GArg → String → Tr (List NTy)
  | 0, _, _, _ => refuse "type:too-deep"
  | fuel + 1, d, a, path =>
    match c.w.adtSlotCount.get? path with
    | none => pure []
    | some k =>
      let key := adtKey c.cv.defs c.cv.tys c.cv.consts d a
      match c.w.adtProj.get? key with
      | none => refuse "type:assoc-projection" (path ++ " at " ++ key)
      | some (ci, vs) =>
        if vs.length != k then refuse "type:assoc-projection" (path ++ ": " ++ toString vs.length ++ " slot values for " ++ toString k ++ " slots") else
        match c.w.crates[ci]? with
        | none => refuse "type:unbound" "projection record"
        | some cv2 => tysTr { c with cv := cv2, fnBounds := [], aliasVars := [] } fuel vs

def sigTr (c : TCtx) (fuel : Nat) (tys : List Nat) : Tr NTy := sigTrOut c fuel tys []
end

/-- The code of an `FnMut` closure: its environment, then its arguments, giving the result and the final environment. -/
def fnmutCodeTy (c : TCtx) (fuel : Nat) (cd : Nat) (a : List GArg) : Tr NTy := do
  match closureSig? c a with
  | none => refuse "type:unbound" "closure signature"
  | some (ins, out) =>
    let env ← upvarsTr c fuel a
    let sg ← sigTrOut c fuel (ins ++ [out]) [env] (closureHeap c cd) (closureEffs c cd)
    pure (curryTy [env] sg)

def tyOf (c : TCtx) (ix : Nat) : Tr NTy := tyTr c 64 ix

end RustTranslate
