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
  | .arrow a [] b => (a :: (uncurryTy b).1, (uncurryTy b).2)
  | t => ([], t)

/-- The explicit heap of cells, threaded as the last parameter and the last component of the result of every body that
uses a cell (docs/design/rust-memory-model.md). -/
def dynName (key : String) : String := "rust.dyn." ++ key
def heapName : String := "rust.heap"
def heapTy : NTy := .adt heapName []

def NTy.tuple (ts : List NTy) : NTy :=
  match ts with
  | [] => .unit
  | _ => .adt (tupleName ts.length) ts

/-- `fn(A1, .., An) -> R` as curried arrows; no parameter takes a `unit`. -/
def curryTy (params : List NTy) (ret : NTy) : NTy :=
  match params with
  | [] => .arrow .unit [] ret
  | _ => params.foldr (fun a acc => .arrow a [] acc) ret

def CV.def? (c : CV) (i : Nat) : Option DefInfo := c.defs[i]?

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

/-- The closure kind as the rules treat it: a closure that runs once (`FnOnce`) over captured `&mut` borrows is
state-passing like an `FnMut`, because its effects on the borrowed places must reach them. -/
def closureKind? (c : TCtx) (args : List GArg) : Option Nat :=
  match closureKindRaw? c args with
  | some 2 =>
    match closureUpvars? c args with
    | some us => if us.any (carriesTy c) then some 1 else some 2
    | none => some 2
  | k => k

def closureKindIs1 (c : TCtx) (a : List GArg) : Bool := closureKind? c a == some 1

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


/-- An in-out value: a `&mut`, or a value holding one.  Its final value is returned with the result. -/
def isOutTy (c : TCtx) (ix : Nat) : Bool :=
  match c.cv.tys[ix]? with
  | some (.ref false _) => false
  | some (.closure _ a) => closureKindIs1 c a || carriesTy c ix
  | some (.param i _) => (c.fnBounds.find? (·.param == i)).any (·.kind != 0)
  | _ => carriesTy c ix

/-- Whether the closure `cd` threads the heap (its body uses a cell). -/
def closureHeap (c : TCtx) (cd : Nat) : Bool :=
  match c.cv.defs[cd]? with
  | some di => c.w.heapBodies.contains di.path
  | none => false

def isMutRef (c : TCtx) (ix : Nat) : Bool :=
  match c.cv.tys[ix]? with
  | some (.ref true _) => true
  | _ => false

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
        else if (cellKind? di.path).isSome then
          -- a cell is the id of its content in the heap; the content type must be known for the heap to hold it
          match lastTy with
          | some t =>
            if !tyClosed c 16 t then refuse "type:cell-generic" (showTy c 6 t)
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
          let ts ← match gargsTr c fuel a with
            | .error e => if e.name == "type:mut-reference" then refuse e.name (di.path ++ "<&mut " ++ e.detail ++ ">") else .error e
            | .ok ts => pure ts
          pure (.adt (defName di) ts)
      | .foreignTy _ => refuse "type:foreign"
      | .str => pure .str
      | .array e _ => do pure (.array (← tyTr c fuel e))
      | .pattern _ => refuse "type:pattern"
      | .slice e => do pure (.array (← tyTr c fuel e))
      | .rawPtr _ _ => refuse "type:raw-pointer"
      | .ref isMut e =>
        -- a `&mut` is only translated at the top of a local, a parameter or a captured value (`valTyIx`); nested in a
        -- type it is a stored reference, which the in-out rules do not cover
        if isMut then refuse "type:mut-reference" (showTy c 6 e)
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
                let cc : TCtx := { c with cv := cv, fnBounds := fnBoundsOf cv r.generics.preds }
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
              let sg ← sigTrOut cc fuel s.tys [] (c.w.heapBodies.contains di.path)
              pure (sg.subst ts)
          | none => refuse "type:fn-item-std" di.path
      | .fnPtr _ v _ tys => if v then refuse "type:fn-pointer-variadic" else sigTr c fuel tys
      | .unsafeBinder => refuse "type:unsafe-binder"
      | .dyn _ =>
        match dynFnSig? c ix with
        | some (1, _, _) => refuse "type:dyn" "dyn FnMut"
        -- `dyn Fn` and `dyn FnOnce` are the closure value itself, an arrow
        | some (_, ins, out) => sigTrOut c fuel (ins ++ [out]) []
        -- any other trait object is the sum of the concrete types it is made from (Dyn.lean)
        | none => pure (.adt (dynName (showTy c 8 ix)) [])
      | .closure cd a =>
        match closureKind? c a, closureSig? c a with
        | some 1, _ => upvarsTr c fuel a
        | some _, some (ins, out) => sigTrOut c fuel (ins ++ [out]) [] (closureHeap c cd)
        | _, _ => refuse "type:unbound" "closure signature"
      | .coroutineClosure _ _ | .coroutine _ _ | .coroutineWitness _ _ => refuse "type:coroutine"
      | .never => pure NTy.never
      | .tuple ts => do
        -- a `&mut` element is the value of its referent, as a field of a struct is (the in-out rules, `Census.adtDecl`)
        let r ← ts.mapM (valTyIx c fuel)
        pure (NTy.tuple r)
      | .alias _ _ _ => refuse "type:assoc-projection"
      | .param i _ =>
        match c.fnBounds.find? (·.param == i) with
        | none => pure (.tvar i)
        | some b =>
          if b.kind != 0 then do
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
/-- The tuple of the captured values of a closure type. -/
def upvarsTr (c : TCtx) (fuel : Nat) (args : List GArg) : Tr NTy :=
  match closureUpvars? c args with
  | none => refuse "item:closure-kind"
  | some us => do
    let ts ← us.mapM (valTyIx c fuel)
    pure (NTy.tuple ts)

/-- A function signature (inputs then output, as the blob lists them) as a curried arrow.  A `&mut` input is an
in-out parameter: the result is the tuple of the declared result, then `outs`, then the final value of each such input. -/
def sigTrOut (c : TCtx) (fuel : Nat) (tys : List Nat) (outs : List NTy) (h : Bool := false) : Tr NTy :=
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
    pure (curryTy (ps ++ hs) (match outs ++ muts ++ hs with | [] => r | os => NTy.tuple (r :: os)))

def sigTr (c : TCtx) (fuel : Nat) (tys : List Nat) : Tr NTy := sigTrOut c fuel tys []
end

/-- The code of an `FnMut` closure: its environment, then its arguments, giving the result and the final environment. -/
def fnmutCodeTy (c : TCtx) (fuel : Nat) (cd : Nat) (a : List GArg) : Tr NTy := do
  match closureSig? c a with
  | none => refuse "type:unbound" "closure signature"
  | some (ins, out) =>
    let env ← upvarsTr c fuel a
    let sg ← sigTrOut c fuel (ins ++ [out]) [env] (closureHeap c cd)
    pure (curryTy [env] sg)

def tyOf (c : TCtx) (ix : Nat) : Tr NTy := tyTr c 64 ix

end RustTranslate
