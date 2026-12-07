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

/-- The kernel name of a def: items of the workspace are `rust.<path>`, standard-library items `rust.std.<path>`. -/
def defName (d : DefInfo) : String :=
  match d.cls with
  | 2 | 3 => "rust.std." ++ d.path
  | 4 => "rust.foreign." ++ d.path
  | _ => "rust." ++ d.path

def tupleName (n : Nat) : String := s!"rust.tuple.{n}"
def neverName : String := "rust.never"

def NTy.never : NTy := .adt neverName []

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

/-- Standard items that hold interior mutability: a shared borrow of one cannot be the referent's value. -/
def interiorPaths : List String :=
  ["core::cell::", "core::sync::atomic::", "std::sync::", "std::thread::", "core::sync::exclusive::"]

def interiorMutable (path : String) : Bool := interiorPaths.any fun p => path.startsWith p

/-- No interior mutability reachable by value from the type.  Type parameters are assumed to be Freeze: a generic
definition is translated for those instantiations only, and a call that instantiates one with a type that is not
Freeze is refused where the call is. -/
def freeTy (c : TCtx) : Nat → Nat → Bool
  | 0, _ => false
  | fuel + 1, ix =>
    let rec args (l : List GArg) : Bool :=
      l.all fun a => match a with
        | .ty t => freeTy c fuel t
        | _ => true
    match c.cv.tys[ix]? with
    | none => false
    | some t =>
      match t with
      | .adt d a =>
        match c.cv.def? d with
        | none => false
        | some di =>
          if interiorMutable di.path then false
          else
            let fieldsFree :=
              if di.cls == 0 || di.cls == 1 then
                match c.w.adt.get? di.path with
                | none => true
                | some l =>
                  match (c.w.crates[l.crate]?).bind (fun cv => (cv.adts[l.idx]?).map (fun x => (cv, x))) with
                  | none => true
                  | some (cv, x) =>
                    -- field types are indices of the defining crate; their instantiation does not change Freeze
                    -- except through type arguments, which are checked below
                    x.variants.all fun v => v.fields.all fun f => freeTy { c with cv := cv } fuel f.ty
              else true
            fieldsFree && args a
      | .array e _ => freeTy c fuel e
      | .slice e => freeTy c fuel e
      | .tuple ts => ts.all (freeTy c fuel)
      | .ref _ e => freeTy c fuel e
      | .closure _ a | .coroutine _ a => args a
      | .rawPtr _ _ => false
      | .dyn _ => false
      | _ => true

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
def closureKind? (c : TCtx) (args : List GArg) : Option Nat :=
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
        if di.cls == 4 then refuse "type:foreign" di.path
        else
          let ts ← gargsTr c fuel a
          pure (.adt (defName di) ts)
      | .foreignTy _ => refuse "type:foreign"
      | .str => pure .str
      | .array e _ => do pure (.array (← tyTr c fuel e))
      | .pattern _ => refuse "type:pattern"
      | .slice e => do pure (.array (← tyTr c fuel e))
      | .rawPtr _ _ => refuse "type:raw-pointer"
      | .ref isMut e =>
        if isMut && !c.mutRefs then refuse "type:mut-reference"
        else if isMut || freeTy c 64 e then tyTr c fuel e
        else refuse "type:ref-to-interior-mutable"
      | .fnItem d a => do
        let di ← (c.cv.def? d).elim (refuse "type:unbound" "fn def") pure
        match c.w.body.get? di.path with
        | none => refuse "type:fn-item-std" di.path
        | some l =>
          match (c.w.crates[l.crate]?).bind (fun cv => (cv.bodies[l.idx]?).map (fun b => (cv, b))) with
          | some (cv, b) =>
            match b.sig with
            | none => refuse "item:no-signature" di.path
            | some s =>
              let cc : TCtx := { c with cv := cv }
              let ts ← gargsTr c fuel a
              let sg ← sigTr cc fuel s.tys
              pure (sg.subst ts)
          | none => refuse "type:fn-item-std" di.path
      | .fnPtr _ v _ tys => if v then refuse "type:fn-pointer-variadic" else sigTr c fuel tys
      | .unsafeBinder => refuse "type:unsafe-binder"
      | .dyn _ => refuse "type:dyn"
      | .closure _ a =>
        match closureKind? c a, closureSig? c a with
        | some 1, _ => refuse "type:closure-fnmut"
        | some _, some (ins, out) => sigTr c fuel (ins ++ [out])
        | _, _ => refuse "type:unbound" "closure signature"
      | .coroutineClosure _ _ | .coroutine _ _ | .coroutineWitness _ _ => refuse "type:coroutine"
      | .never => pure NTy.never
      | .tuple ts => do pure (NTy.tuple (← tysTr c fuel ts))
      | .alias _ _ _ => refuse "type:assoc-projection"
      | .param i _ => pure (.tvar i)
      | .bound | .placeholder | .infer | .error => refuse "type:unbound" "unresolved type"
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
/-- A function signature (inputs then output, as the blob lists them) as a curried arrow.  A `&mut` input is an
in-out parameter: the result is the tuple of the declared result and the final value of each such input. -/
def sigTr (c : TCtx) (fuel : Nat) (tys : List Nat) : Tr NTy :=
  match tys.reverse with
  | [] => refuse "item:no-signature"
  | out :: insRev => do
    let ins := insRev.reverse
    let ps ← tysTr c fuel ins
    let r ← tyTr c fuel out
    let muts ← tysTr c fuel (ins.filter (isMutRef c))
    pure (curryTy ps (match muts with | [] => r | _ => NTy.tuple (r :: muts)))
end

def tyOf (c : TCtx) (ix : Nat) : Tr NTy := tyTr c 64 ix

end RustTranslate
