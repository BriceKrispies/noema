import Noema.Lib.Stdlib.Build
/-!
# Structural equality and total order, derived from a type declaration (WG-6706)

The language has no type classes, so structural equality and the order that keys a map are *dictionaries*: an
equality of `t` is a value of `t -> t -> bool` and a comparator a value of `t -> t -> std.Ordering`. They are found
for a type by one rule (`eqOf`, `cmpOf`, used by the front end's `eq(Ty)` and `cmp(Ty)` and by the derivations):

| type | equality | comparator |
|---|---|---|
| a base type `b` (`int`, `bool`, `str`, `unit`, `char`, the fixed widths, `f32`, `f64`) | `std.eq.b` | `std.cmp.b` |
| `array(t)` | `std.eq.array[t]` applied to the equality of `t` | `std.cmp.array[t]` applied to the comparator of `t` |
| an algebraic type `T(a1..an)` | `T#eq[a1..an]` applied to the equalities of the arguments whose parameter a field uses | `T#cmp[..]` likewise |
| a function type, `bytes`, a type variable with no dictionary | refused, by name | refused |

`T#eq` and `T#cmp` are ordinary definitions derived from the declaration of `T` (`deriveEq`, `deriveCmp`; written in
the language as `derive T :: [eq, cmp].`). A parameter that no field uses (a phantom parameter, `Id(T) :: Mk(u64)`)
takes no dictionary, so `Id(Sprite)` is comparable whatever `Sprite` is.

Semantics. Two values are equal when they have the same constructor and their fields are equal, left to right
(`f64` and `f32` fields compare with the IEEE equality, so a NaN field is unequal to itself, as Rust's derived
`PartialEq`). The order is by constructor index, then lexicographic over the fields; floats are ordered by IEEE 754
total order (`-NaN < -inf < .. < -0 < +0 < .. < +inf < +NaN`), so every type with a comparator is totally ordered and
a map keyed by it iterates in one order on every target.
-/
namespace Noema.Stdlib

open Noema Noema.Regex.Dsl

/-- The name of a base type in `std.eq.<name>` / `std.cmp.<name>`. -/
def baseName : Ty → Option String
  | .int => some "int" | .bool => some "bool" | .str => some "str" | .unit => some "unit"
  | .char => some "char" | .u8 => some "u8" | .u16 => some "u16" | .u32 => some "u32" | .u64 => some "u64"
  | .u128 => some "u128" | .i8 => some "i8" | .i16 => some "i16" | .i32 => some "i32" | .i64 => some "i64"
  | .i128 => some "i128" | .f32 => some "f32" | .f64 => some "f64"
  | _ => none

/-- The base types with a library equality and comparator. -/
def baseTys : List Ty :=
  [.int, .bool, .str, .unit, .char, .u8, .u16, .u32, .u64, .u128, .i8, .i16, .i32, .i64, .i128, .f32, .f64]

mutual
def tyMentions (i : Nat) : Ty → Bool
  | .tvar j => i == j
  | .array t => tyMentions i t
  | .arrow a _ b => tyMentions i a || tyMentions i b
  | .adt _ args => tysMentions i args
  | _ => false
def tysMentions (i : Nat) : List Ty → Bool
  | [] => false
  | t :: ts => tyMentions i t || tysMentions i ts
end

/-- The type parameters some field of the declaration uses: the ones that take a dictionary. -/
def usedParams (d : TypeDecl) : List Nat :=
  (List.range d.arity).filter fun i => d.ctors.any fun c => tysMentions i c.fields

/-- Which dictionary: equality or comparator. -/
inductive DictKind where
  | eq
  | cmp
  deriving DecidableEq

def DictKind.word : DictKind → String
  | .eq => "eq"
  | .cmp => "cmp"

/-- The id of the derived dictionary of a type. -/
def derivedId (k : DictKind) (t : TypeId) : String := t ++ "#" ++ k.word

/-- The dictionary of type `t`: `look` finds declarations, `dict i` is the dictionary of type parameter `i` (inside a
derivation).  A refusal names the type that has none. -/
def dictOf (k : DictKind) (look : TypeId → Option TypeDecl) (dict : Nat → Option B) : Nat → Ty → Except String B
  | 0, _ => .error "lang.no_structural_order: type nested too deeply"
  | f + 1, t =>
    match baseName t with
    | some n => .ok (refT s!"std.{k.word}.{n}" [])
    | none =>
      match t with
      | .array e => do return appB (refT s!"std.{k.word}.array" [e]) (← dictOf k look dict f e)
      | .tvar i => match dict i with
        | some b => .ok b
        | none => .error s!"lang.no_structural_order: the type parameter {i} has no {k.word} dictionary here"
      | .adt n args => do
        let some d := look n | .error s!"lang.no_structural_order: the type {n} is not declared"
        let mut acc := refT (derivedId k n) args
        for u in usedParams d do
          let some a := args[u]? | .error s!"lang.no_structural_order: {n} applied to {args.length} argument(s), it has {d.arity}"
          acc := appB acc (← dictOf k look dict f a)
        return acc
      | .arrow .. => .error s!"lang.no_structural_order: a function type has no structural {k.word}"
      | .bytes => .error s!"lang.no_structural_order: bytes has no library {k.word}"
      | _ => .error s!"lang.no_structural_order: {t.fmt} has no {k.word}"

/-- The elements with their positions. -/
def withIdx {α : Type} (xs : List α) : List (Nat × α) := (List.range xs.length).zip xs

/-- The position of `x` in `xs`. -/
def idxIn (x : Nat) (xs : List Nat) : Option Nat := ((withIdx xs).find? (·.2 == x)).map (·.1)

/-- `a && b` from left to right. -/
def andAll : List B → B
  | [] => trueB
  | [x] => x
  | x :: xs => iteB x (andAll xs) falseB

/-- The constructor index of a value, as an `int`. -/
def tagB (d : TypeDecl) (x : B) : B := caseB x ((withIdx d.ctors).map fun (i, c) => (c.fields.length, fun _ => intB i))

/-- Compare field lists lexicographically with the given comparators. -/
def lexB : List (B × B × B) → B
  | [] => eqO
  | (c, x, y) :: rest => caseB (appsB c [x, y]) [(0, fun _ => ltO), (0, fun _ => lexB rest), (0, fun _ => gtO)]

/-- The declaration with its own id visible (a recursive type refers to its own dictionary). -/
def withSelf (look : TypeId → Option TypeDecl) (n : TypeId) (d : TypeDecl) : TypeId → Option TypeDecl :=
  fun m => if m == n then some d else look m

/-- The derived dictionary of type `n` (declaration `d`): `n#eq` or `n#cmp`. -/
def deriveDict (k : DictKind) (look : TypeId → Option TypeDecl) (n : TypeId) (d : TypeDecl) : Except String DefDecl := do
  let look := withSelf look n d
  let U := usedParams d
  let selfT : Ty := .adt n ((List.range d.arity).map tv)
  let cod : Ty := if k == .eq then .bool else ordT
  let dictTy (u : Nat) : Ty := fn2T (tv u) (tv u) cod
  -- check every field once, with placeholder dictionaries
  let probe : Nat → Option B := fun i => if U.contains i then some unitB else none
  for c in d.ctors do
    for ft in c.fields do
      match dictOf k look probe 64 ft with
      | .ok _ => pure ()
      | .error e => throw s!"{e} (field of {c.name} in {n})"
  let body (xs : List B) : B :=
    let dicts := xs.take U.length
    let x := xs.getD U.length unitB
    let y := xs.getD (U.length + 1) unitB
    let dict : Nat → Option B := fun i => (idxIn i U).bind (dicts[·]?)
    let dOf (t : Ty) : B := match dictOf k look dict 64 t with
      | .ok b => b
      | .error e => failB (dictTy 0) e
    let fieldsCmp (c : CtorDecl) (fs gs : List B) : List (B × B × B) :=
      (c.fields.zip (fs.zip gs)).map fun (t, f, g) => (dOf t, f, g)
    let same (c : CtorDecl) (fs gs : List B) : B :=
      if k == .eq then andAll ((fieldsCmp c fs gs).map fun (e, f, g) => appsB e [f, g])
      else lexB (fieldsCmp c fs gs)
    let other : B := if k == .eq then falseB else eqO
    match d.ctors with
    | [] => if k == .eq then trueB else eqO
    | [c] => caseB x [(c.fields.length, fun fs => caseB y [(c.fields.length, fun gs => same c fs gs)])]
    | cs =>
      let inner : B := caseB x ((withIdx cs).map fun (i, c) =>
        (c.fields.length, fun fs =>
          if c.fields.isEmpty then (if k == .eq then trueB else eqO)
          else caseB y ((withIdx cs).map fun (j, c2) => (c2.fields.length, fun gs => if i == j then same c fs gs else other))))
      letB (tagB d x) fun tx => letB (tagB d y) fun ty =>
        if k == .eq then iteB (eqB tx ty) inner falseB
        else iteB (ltB tx ty) ltO (iteB (ltB ty tx) gtO inner)
  return gdef d.arity (U.map dictTy ++ [selfT, selfT]) cod body

def deriveEq (look : TypeId → Option TypeDecl) (n : TypeId) (d : TypeDecl) : Except String DefDecl :=
  deriveDict .eq look n d

def deriveCmp (look : TypeId → Option TypeDecl) (n : TypeId) (d : TypeDecl) : Except String DefDecl :=
  deriveDict .cmp look n d

end Noema.Stdlib
