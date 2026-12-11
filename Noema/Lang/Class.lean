import Noema.Lang.Term
/-!
# The Noema language, Tier 0: values to terms and back (WG-6693)

`NmTerm α` is the one correspondence between a Lean type and the canonical terms that denote its values.
The instances for the leaf types are written here, once.  The instances of every inductive type and
structure are *derived* from its declaration by `deriving NmTerm` (`Noema.Lang.Derive`):

* a constructor `c f1 .. fn` is the compound `c(F1, .., Fn)`, with the constructor name in lower camel
  case; a nullary constructor is the atom `c`;
* a structure `S f1 .. fn` is the compound `s(F1, .., Fn)` of its fields in declaration order;
* `List` is a list, `Option` is `none` or `some(X)`, a pair is `pair(A, B)`;
* `Nat`, `Int`, the fixed-width unsigned integers and `Char` (its code point) are decimal numbers, checked
  against their range on the way in; `Bool` is `true` or `false`; `String` is a string;
* `ByteArray` and `List UInt8` are `bytes("hex")`;
* a field typed as an identifier of an object (`ObjId`, `TypeId`, `DefId`, `EffId`, `PropId`, `MachineId`)
  is an atom (bare when it has the shape of one, quoted otherwise).

The reader side is total: a term of the wrong shape is a positioned refusal, never an exception.
-/
namespace Noema.Lang

/-- Values of `α` and their canonical terms. -/
class NmTerm (α : Type) where
  toTerm : α → Term
  ofTerm : Term → Except Err α

export NmTerm (toTerm ofTerm)

def mkAtom (s : String) : Term := .atom {} s
def mkApp (f : String) (args : List Term) : Term := .app {} f args

/-! ## Identifiers -/

def encId (s : String) : Term := .atom {} s

def decId : Term → Except Err String
  | .atom _ s => .ok s
  | t => t.fail s!"expected an identifier (an atom), found {t.describe}"

/-! ## Combinators used by derived instances -/

def encList {α : Type} (f : α → Term) (xs : List α) : Term := .list {} (xs.map f)

def decList {α : Type} (f : Term → Except Err α) : Term → Except Err (List α)
  | .list _ items => items.mapM f
  | t => t.fail s!"expected a list, found {t.describe}"

def encOpt {α : Type} (f : α → Term) : Option α → Term
  | none => .atom {} "none"
  | some a => .app {} "some" [f a]

def decOpt {α : Type} (f : Term → Except Err α) : Term → Except Err (Option α)
  | .atom _ "none" => .ok none
  | .app _ "some" [a] => (some <$> f a)
  | t => t.fail s!"expected none or some(X), found {t.describe}"

/-- The arguments of a compound named `f` with exactly `n` of them. -/
def expectApp (f : String) (n : Nat) (t : Term) : Except Err (List Term) :=
  match t with
  | .app _ g args =>
    if g != f then t.fail s!"expected {f}(..), found {t.describe}"
    else if args.length != n then t.fail s!"{f} takes {n} argument(s), found {args.length}"
    else .ok args
  | _ => t.fail s!"expected {f}(..), found {t.describe}"

/-- A derived decoder met a constructor with the wrong number of arguments. -/
def arityErr {α : Type} (p : Pos) (f : String) (want got : Nat) : Except Err α :=
  .error ⟨p, if want == 0 then s!"{f} takes no arguments, found {got}" else s!"{f} takes {want} argument(s), found {got}"⟩

/-- A derived decoder met a term that is no constructor of the type. -/
def unknownCtor {α : Type} (ty : String) (names : List String) (t : Term) : Except Err α :=
  match t with
  | .atom p s => .error ⟨p, s!"'{s}' is not a constructor of {ty} (expected one of: {", ".intercalate names})"⟩
  | .app p f args => .error ⟨p, s!"{f}/{args.length} is not a constructor of {ty} (expected one of: {", ".intercalate names})"⟩
  | _ => t.fail s!"expected a constructor of {ty}, found {t.describe}"

/-! ## Leaf instances -/

instance : NmTerm Int where
  toTerm v := .num {} v
  ofTerm | .num _ v => .ok v | t => t.fail s!"expected an integer, found {t.describe}"

instance : NmTerm Nat where
  toTerm v := .num {} v
  ofTerm
    | .num p v => if 0 ≤ v then .ok v.toNat else .error ⟨p, s!"expected a natural number, found {v}"⟩
    | t => t.fail s!"expected a natural number, found {t.describe}"

/-- A fixed-width unsigned integer: a decimal number below `2 ^ w`. -/
def decUInt {α : Type} (w : Nat) (mk : Nat → α) : Term → Except Err α
  | .num p v =>
    if 0 ≤ v && v < 2 ^ w then .ok (mk v.toNat) else .error ⟨p, s!"{v} is out of range for a {w}-bit unsigned integer"⟩
  | t => t.fail s!"expected a {w}-bit unsigned integer, found {t.describe}"

instance : NmTerm UInt8 := ⟨fun v => .num {} v.toNat, decUInt 8 UInt8.ofNat⟩
instance : NmTerm UInt16 := ⟨fun v => .num {} v.toNat, decUInt 16 UInt16.ofNat⟩
instance : NmTerm UInt32 := ⟨fun v => .num {} v.toNat, decUInt 32 UInt32.ofNat⟩
instance : NmTerm UInt64 := ⟨fun v => .num {} v.toNat, decUInt 64 UInt64.ofNat⟩

instance : NmTerm Char where
  toTerm c := .num {} c.toNat
  ofTerm
    | .num p v =>
      if 0 ≤ v && Nat.isValidChar v.toNat then .ok (Char.ofNat v.toNat)
      else .error ⟨p, s!"{v} is not a Unicode scalar value"⟩
    | t => t.fail s!"expected a Unicode scalar value, found {t.describe}"

instance : NmTerm String where
  toTerm s := .str {} s
  ofTerm | .str _ s => .ok s | t => t.fail s!"expected a string, found {t.describe}"

instance : NmTerm Bool where
  toTerm b := .atom {} (if b then "true" else "false")
  ofTerm
    | .atom _ "true" => .ok true
    | .atom _ "false" => .ok false
    | t => t.fail s!"expected true or false, found {t.describe}"

instance : NmTerm Unit where
  toTerm _ := .atom {} "unit"
  ofTerm | .atom _ "unit" => .ok () | t => t.fail s!"expected unit, found {t.describe}"

instance {α : Type} [NmTerm α] : NmTerm (List α) where
  toTerm := encList toTerm
  ofTerm := decList ofTerm

instance {α : Type} [NmTerm α] : NmTerm (Option α) where
  toTerm := encOpt toTerm
  ofTerm := decOpt ofTerm

instance {α β : Type} [NmTerm α] [NmTerm β] : NmTerm (α × β) where
  toTerm p := .app {} "pair" [toTerm p.1, toTerm p.2]
  ofTerm t := do
    match ← expectApp "pair" 2 t with
    | [a, b] => return (← ofTerm a, ← ofTerm b)
    | _ => t.fail "expected pair(A, B)"

/-! ## Bytes -/

def hexOfBytes (bs : List UInt8) : String :=
  bs.foldl (init := "") fun acc b => hexByte acc b.toNat

def bytesOfHex (p : Pos) (s : String) : Except Err (List UInt8) := do
  let cs := s.toUTF8
  if cs.size % 2 != 0 then throw ⟨p, "bytes(\"..\") needs an even number of hexadecimal digits"⟩
  let mut out : Array UInt8 := Array.mkEmpty (cs.size / 2)
  for k in [0:cs.size / 2] do
    match cs[2 * k]?.bind hexVal?, cs[2 * k + 1]?.bind hexVal? with
    | some h, some l => out := out.push (h * 16 + l).toUInt8
    | _, _ => throw ⟨p, "bytes(\"..\") holds hexadecimal digits only"⟩
  return out.toList

def encBytes (bs : List UInt8) : Term := .app {} "bytes" [.str {} (hexOfBytes bs)]

def decBytes : Term → Except Err (List UInt8)
  | .app _ "bytes" [.str p s] => bytesOfHex p s
  | t => t.fail s!"expected bytes(\"hex\"), found {t.describe}"

instance (priority := high) : NmTerm (List UInt8) := ⟨encBytes, decBytes⟩

instance : NmTerm ByteArray where
  toTerm b := encBytes b.data.toList
  ofTerm t := do return ByteArray.mk (← decBytes t).toArray

end Noema.Lang
