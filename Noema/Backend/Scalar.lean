import Noema.Core.Syntax
/-!
# Native backend: scalar representations and native primitives

The native backend (`Noema.Backend.LeanGen`) keeps a value in a native Lean scalar type
whenever its IR type is known statically, and in the uniform `IRValue` only at polymorphic
boundaries (closure arguments and results, constructor fields, environments, globals,
effects).  This module is the pure half of that:

* `SRep` — the scalar representations: `int` as `Int`, `bool` as `Bool`, `str` as
  `String`, the fixed-width integers as `UInt8`..`UInt64` (signed widths as their two's
  complement bit pattern), and the floating-point formats as their IEEE-754 bit pattern
  (`UInt32` / `UInt64`).  `SRep.box` / `SRep.unbox` convert to and from the kernel literal
  (`unbox_box`).
* `Sc.*` — native implementations of the primitives on those representations.  Each is
  the reference definition's core (the function `Prim.eval` applies after decoding its
  literals), applied to native values; the fixed-width and float ones compute on the
  bit pattern with the reference functions (`IntWidth.binop`, `FFmt.add`, ...).
* `Prim.native?` — the table the generator uses: for a primitive, the Lean term of its
  native implementation, argument and result representations, whether it can fail, and
  the same function as a Lean value (`Native.fn`).
* `Native.sound` — **agreement**: for every primitive with a native implementation and
  every native argument tuple, `Prim.eval` on the boxed arguments equals the native
  result, boxed.  So replacing `primApply` by the native function on unboxed values
  computes exactly the reference semantics.

Byte buffers are a native representation too (`SRep.bytes`, WG-6262: a render loop that writes a
buffer byte by byte allocates nothing per byte and updates the buffer in place).  Arrays and foreign
calls have no native implementation here (they stay on the uniform path; array operations go
through `primArrV`).
-/
namespace Noema.Backend

open Noema

/-- Scalar representations of values whose IR type is statically known. -/
inductive SRep where
  | int | bool | str | u8 | u16 | u32 | u64 | i32 | i64 | f32 | f64
  /-- WG-6416: the rest of the fixed-width family (128-bit values are a pair of 64-bit words, low
  word first) and the Unicode scalar value. -/
  | i8 | i16 | u128 | i128 | char
  /-- byte buffers (WG-6262): a Lean `ByteArray`, updated in place when unshared -/
  | bytes
  deriving Repr, Inhabited, DecidableEq

/-- The native Lean type of a representation. -/
abbrev SRep.T : SRep → Type
  | .int => Int | .bool => Bool | .str => String
  | .u8 => UInt8 | .u16 => UInt16 | .u32 => UInt32 | .u64 => UInt64
  | .i32 => UInt32 | .i64 => UInt64 | .f32 => UInt32 | .f64 => UInt64
  | .i8 => UInt8 | .i16 => UInt16 | .u128 => UInt64 × UInt64 | .i128 => UInt64 × UInt64
  | .char => Char
  | .bytes => ByteArray

def SRep.box : (r : SRep) → r.T → Lit
  | .int, x => .int x | .bool, x => .bool x | .str, x => .str x
  | .u8, x => .u8 x | .u16, x => .u16 x | .u32, x => .u32 x | .u64, x => .u64 x
  | .i32, x => .i32 x | .i64, x => .i64 x   | .f32, x => .f32 x | .f64, x => .f64 x | .bytes, x => .bytes x
  | .i8, x => .i8 x | .i16, x => .i16 x | .u128, x => .u128 x.1 x.2 | .i128, x => .i128 x.1 x.2
  | .char, x => .char x

def SRep.unbox : (r : SRep) → Lit → Option r.T
  | .int, .int x => some x | .bool, .bool x => some x | .str, .str x => some x
  | .u8, .u8 x => some x | .u16, .u16 x => some x | .u32, .u32 x => some x
  | .u64, .u64 x => some x | .i32, .i32 x => some x | .i64, .i64 x => some x
  | .f32, .f32 x => some x | .f64, .f64 x => some x | .bytes, .bytes x => some x
  | .i8, .i8 x => some x | .i16, .i16 x => some x | .u128, .u128 lo hi => some (lo, hi)
  | .i128, .i128 lo hi => some (lo, hi) | .char, .char x => some x
  | _, _ => none

theorem SRep.unbox_box (r : SRep) (x : r.T) : r.unbox (r.box x) = some x := by
  cases r <;> rfl

/-- Name of the `Lit` constructor (generated patterns `.lit (.<ctor> x)`). -/
def SRep.ctor : SRep → String
  | .int => "int" | .bool => "bool" | .str => "str" | .u8 => "u8" | .u16 => "u16"
  | .u32 => "u32" | .u64 => "u64" | .i32 => "i32" | .i64 => "i64" | .f32 => "f32" | .f64 => "f64"
  | .bytes => "bytes"
  | .i8 => "i8" | .i16 => "i16" | .u128 => "u128" | .i128 => "i128" | .char => "char"

/-- The native Lean type, as source. -/
def SRep.leanTy : SRep → String
  | .int => "Int" | .bool => "Bool" | .str => "String" | .u8 => "UInt8" | .u16 => "UInt16"
  | .u32 | .i32 | .f32 => "UInt32"
  | .u64 | .i64 | .f64 => "UInt64"
  | .i8 => "UInt8" | .i16 => "UInt16" | .u128 | .i128 => "(UInt64 × UInt64)" | .char => "Char"
  | .bytes => "ByteArray"

/-- Representation of a kernel type, when it is a scalar. -/
def SRep.ofTy : Ty → Option SRep
  | .int => some .int | .bool => some .bool | .str => some .str
  | .u8 => some .u8 | .u16 => some .u16 | .u32 => some .u32 | .u64 => some .u64
  | .i32 => some .i32 | .i64 => some .i64 | .f32 => some .f32 | .f64 => some .f64
  | .i8 => some .i8 | .i16 => some .i16 | .char => some .char
  -- `u128` and `i128` have a native pair representation (`SRep.u128`) used by `Sc`, but values of
  -- these types stay on the uniform path (see `SRep.twoWord`)
  | .bytes => some .bytes
  | _ => none

/-- A literal as a native value: its representation and Lean source. -/
def SRep.ofLit : Lit → Option (SRep × String)
  | .int v => some (.int, if 0 ≤ v then s!"({v} : Int)" else s!"(({v}) : Int)")
  | .bool b => some (.bool, toString b)
  | .str s => some (.str, s.quote)
  | .u8 v => some (.u8, s!"({v.toNat} : UInt8)")
  | .u16 v => some (.u16, s!"({v.toNat} : UInt16)")
  | .u32 v => some (.u32, s!"({v.toNat} : UInt32)")
  | .u64 v => some (.u64, s!"({v.toNat} : UInt64)")
  | .i32 v => some (.i32, s!"({v.toNat} : UInt32)")
  | .i64 v => some (.i64, s!"({v.toNat} : UInt64)")
  | .f32 v => some (.f32, s!"({v.toNat} : UInt32)")
  | .f64 v => some (.f64, s!"({v.toNat} : UInt64)")
  | .i8 v => some (.i8, s!"({v.toNat} : UInt8)")
  | .i16 v => some (.i16, s!"({v.toNat} : UInt16)")
  | .u128 _ _ | .i128 _ _ => none
  | .char c => some (.char, s!"(Char.ofNat {c.val.toNat})")
  | .unit | .bytes _ => none

theorem SRep.ofLit_ty (l : Lit) (r : SRep) (s : String) (h : SRep.ofLit l = some (r, s)) :
    SRep.ofTy l.ty = some r := by
  cases l <;> simp [SRep.ofLit] at h <;> (try obtain ⟨rfl, _⟩ := h) <;> rfl

def _root_.Noema.IntWidth.srep : IntWidth → SRep
  | .u8 => .u8 | .u16 => .u16 | .u32 => .u32 | .u64 => .u64 | .i32 => .i32 | .i64 => .i64
  | .i8 => .i8 | .i16 => .i16 | .u128 => .u128 | .i128 => .i128

def _root_.Noema.FloatWidth.srep : FloatWidth → SRep
  | .f32 => .f32 | .f64 => .f64

def _root_.Noema.MemScalar.srep : MemScalar → SRep
  | .int w => w.srep | .float w => w.srep

/-! ## Native implementations -/

namespace Sc

/-- Bit-pattern carriers of the fixed-width and floating-point representations. -/
class Bits (α : Type) where
  toNat : α → Nat
  ofNat : Nat → α

instance : Bits UInt8 := ⟨UInt8.toNat, UInt8.ofNat⟩
instance : Bits UInt16 := ⟨UInt16.toNat, UInt16.ofNat⟩
instance : Bits UInt32 := ⟨UInt32.toNat, UInt32.ofNat⟩
/-- A 128-bit pattern: low word, high word. -/
instance : Bits (UInt64 × UInt64) :=
  ⟨fun p => p.1.toNat + 2 ^ 64 * p.2.toNat, fun n => (UInt64.ofNat n, UInt64.ofNat (n / 2 ^ 64))⟩
instance : Bits UInt64 := ⟨UInt64.toNat, UInt64.ofNat⟩

@[inline] def intAdd (a b : Int) : Int := a + b
@[inline] def intSub (a b : Int) : Int := a - b
@[inline] def intMul (a b : Int) : Int := a * b
@[inline] def intDiv (a b : Int) : Except String Int := if b = 0 then .error "division by zero" else .ok (a / b)
@[inline] def intMod (a b : Int) : Except String Int := if b = 0 then .error "division by zero" else .ok (a % b)
@[inline] def intNeg (a : Int) : Int := -a
@[inline] def intLt (a b : Int) : Bool := decide (a < b)
@[inline] def intLe (a b : Int) : Bool := decide (a ≤ b)
@[inline] def intEq (a b : Int) : Bool := decide (a = b)
@[inline] def boolNot (a : Bool) : Bool := !a
@[inline] def boolAnd (a b : Bool) : Bool := a && b
@[inline] def boolOr (a b : Bool) : Bool := a || b
@[inline] def boolEq (a b : Bool) : Bool := a == b
@[inline] def strAppend (a b : String) : String := a ++ b
@[inline] def strEq (a b : String) : Bool := decide (a = b)
@[inline] def strLen (a : String) : Int := a.length
@[inline] def strLt (a b : String) : Bool := decide (a < b)
@[inline] def strByteLen (a : String) : Int := a.utf8ByteSize
@[inline] def strByteAt (a : String) (i : Int) : Except String UInt8 :=
  if h : 0 ≤ i ∧ i.toNat < a.utf8ByteSize then .ok (a.getUTF8Byte ⟨i.toNat⟩ h.2)
  else .error "str.byteAt: index out of range"
@[inline] def strSlice (a : String) (off len : Int) : Except String String :=
  if 0 ≤ off ∧ 0 ≤ len ∧ off.toNat + len.toNat ≤ a.utf8ByteSize then
    match String.fromUTF8? (a.toUTF8.extract off.toNat (off.toNat + len.toNat)) with
    | some r => .ok r
    | none => .error "str.slice: not on character boundaries"
  else .error "str.slice: range out of bounds"
@[inline] def strOfInt (a : Int) : String := toString a
@[inline] def u64Add (a b : UInt64) : UInt64 := a + b
@[inline] def u64Sub (a b : UInt64) : UInt64 := a - b
@[inline] def u64Mul (a b : UInt64) : UInt64 := a * b
@[inline] def u64AddChecked (a b : UInt64) : Except String UInt64 :=
  if a.toNat + b.toNat < UInt64.size then .ok (a + b) else .error "u64 overflow"
@[inline] def u64SubChecked (a b : UInt64) : Except String UInt64 :=
  if b.toNat ≤ a.toNat then .ok (a - b) else .error "u64 underflow"
@[inline] def u64MulChecked (a b : UInt64) : Except String UInt64 :=
  if a.toNat * b.toNat < UInt64.size then .ok (a * b) else .error "u64 overflow"
@[inline] def u64Lt (a b : UInt64) : Bool := decide (a < b)
@[inline] def u64Eq (a b : UInt64) : Bool := decide (a = b)
@[inline] def u64OfInt (a : Int) : Except String UInt64 :=
  if 0 ≤ a ∧ a < UInt64.size then .ok (UInt64.ofNat a.toNat) else .error "u64 out of range"
@[inline] def u64ToInt (a : UInt64) : Int := a.toNat

open Bits in
@[inline] def ibin {α : Type} [Bits α] (w : IntWidth) (op : IntOp) (a b : α) : Except String α :=
  (w.binop op (toNat a) (toNat b)).map ofNat
open Bits in
@[inline] def iun {α : Type} [Bits α] (w : IntWidth) (op : IntUnOp) (a : α) : α := ofNat (w.unop op (toNat a))
open Bits in
@[inline] def icmp {α : Type} [Bits α] (w : IntWidth) (c : NumCmp) (a b : α) : Bool := w.cmp c (toNat a) (toNat b)
open Bits in
@[inline] def iconv {α β : Type} [Bits α] [Bits β] (s d : IntWidth) (a : α) : β := ofNat (IntWidth.conv s d (toNat a))
open Bits in
@[inline] def iofint {β : Type} [Bits β] (w : IntWidth) (i : Int) : Except String β := (w.ofIntChecked i).map ofNat
open Bits in
@[inline] def itoint {α : Type} [Bits α] (w : IntWidth) (a : α) : Int := w.toInt (toNat a)
open Bits in
@[inline] def fbin {α : Type} [Bits α] (w : FloatWidth) (op : FloatOp) (a b : α) : α := ofNat (w.binop op (toNat a) (toNat b))
open Bits in
@[inline] def fun1 {α : Type} [Bits α] (w : FloatWidth) (op : FloatUnOp) (a : α) : α := ofNat (w.unop op (toNat a))
open Bits in
@[inline] def ffma {α : Type} [Bits α] (w : FloatWidth) (a b c : α) : α := ofNat (w.fmt.fma (toNat a) (toNat b) (toNat c))
open Bits in
@[inline] def fcmp {α : Type} [Bits α] (w : FloatWidth) (c : NumCmp) (a b : α) : Bool := w.fmt.cmp c (toNat a) (toNat b)
open Bits in
@[inline] def funo {α : Type} [Bits α] (w : FloatWidth) (a b : α) : Bool := w.fmt.unordered (toNat a) (toNat b)
@[inline] def fext (a : UInt32) : UInt64 := UInt64.ofNat (FFmt.ext a.toNat)
@[inline] def ftrunc (a : UInt64) : UInt32 := UInt32.ofNat (FFmt.trunc a.toNat)
open Bits in
@[inline] def fofint {β : Type} [Bits β] (w : FloatWidth) (i : Int) : β := ofNat (w.fmt.ofInt i)
open Bits in
@[inline] def ftoint {α : Type} [Bits α] (w : FloatWidth) (a : α) : Except String Int := w.fmt.toIntTrunc (toNat a)
open Bits in
@[inline] def ftointsat {α β : Type} [Bits α] [Bits β] (w : FloatWidth) (d : IntWidth) (a : α) : β :=
  ofNat (w.fmt.toIntSat d (toNat a))
open Bits in
/-- `fToBits` / `fOfBits`: the bit pattern is the value. -/
@[inline] def fbits {α β : Type} [Bits α] [Bits β] (a : α) : β := ofNat (toNat a)

/-- Byte buffers (WG-6262): the reference functions on a native `ByteArray` (they update in place
when the buffer is unshared); a scalar is read and written through its bit pattern. -/
@[inline] def bytesLen (b : ByteArray) : Int := b.size
@[inline] def bytesMake (n : Int) (fill : UInt8) : Except String ByteArray := bytesMakeBA n fill
open Bits in
@[inline] def bget {α : Type} [Bits α] (k : MemScalar) (b : ByteArray) (o : Int) : Except String α :=
  (bytesReadBA b o k.size).map ofNat
open Bits in
@[inline] def bset {α : Type} [Bits α] (k : MemScalar) (b : ByteArray) (o : Int) (v : α) : Except String ByteArray :=
  bytesWriteBA b o k.size (toNat v)
@[inline] def bytesSlice (b : ByteArray) (off len : Int) : Except String ByteArray := bytesSliceBA b off len
@[inline] def bytesConcat (a b : ByteArray) : ByteArray := a ++ b
@[inline] def strOfBytes (b : ByteArray) : Except String String := strOfBytesSpec b
@[inline] def charOfU32 (a : UInt32) : Except String Char := charOfNat a.toNat
@[inline] def charToU32 (c : Char) : UInt32 := UInt32.ofNat c.val.toNat
@[inline] def charCmp (c : NumCmp) (a b : Char) : Bool := IntWidth.u32.cmp c a.val.toNat b.val.toNat

end Sc

/-! ## The native table -/

/-- Curried native function type over argument representations. -/
def SRep.Fn : List SRep → Type → Type
  | [], R => R
  | a :: as, R => a.T → SRep.Fn as R

/-- A tuple of native arguments. -/
def SRep.Args : List SRep → Type
  | [] => Unit
  | a :: as => a.T × SRep.Args as

def SRep.Fn.call : {as : List SRep} → {R : Type} → SRep.Fn as R → SRep.Args as → R
  | [], _, f, _ => f
  | _ :: _, _, f, (x, xs) => SRep.Fn.call (f x) xs

def SRep.boxArgs : (as : List SRep) → SRep.Args as → List Lit
  | [], _ => []
  | a :: as, (x, xs) => a.box x :: SRep.boxArgs as xs

/-- A native primitive implementation.  `src` is the Lean term the generator applies to the
arguments; it returns `res.T`, or `Except String res.T` when `fallible`.  `fn` is the same
function as a Lean value (total ones wrapped in `.ok`), for `Native.sound`. -/
structure Native where
  src : String
  args : List SRep
  res : SRep
  fallible : Bool
  fn : SRep.Fn args (Except String res.T)

def Native.run (n : Native) (xs : SRep.Args n.args) : Except String Lit :=
  (SRep.Fn.call n.fn xs).map n.res.box

/-- Source of an argument value of an inductive parameter (`.u32`, `.add`, ...). -/
private def ctorArg {α : Type} [Repr α] (x : α) : String :=
  let s := reprStr x
  if s.startsWith "Noema." then "(" ++ s ++ ")" else s

private def sc (n : String) : String := "Noema.Backend.Sc." ++ n

private def iw (w : IntWidth) : String := ctorArg w
private def fw (w : FloatWidth) : String := ctorArg w

/-- Lift a function on a width's carrier with a `Bits` instance, uniformly over widths. -/
@[reducible] def _root_.Noema.IntWidth.bitsInst : (w : IntWidth) → Sc.Bits w.srep.T
  | .u8 => inferInstanceAs (Sc.Bits UInt8) | .u16 => inferInstanceAs (Sc.Bits UInt16)
  | .u32 => inferInstanceAs (Sc.Bits UInt32) | .u64 => inferInstanceAs (Sc.Bits UInt64)
  | .i32 => inferInstanceAs (Sc.Bits UInt32) | .i64 => inferInstanceAs (Sc.Bits UInt64)
  | .i8 => inferInstanceAs (Sc.Bits UInt8) | .i16 => inferInstanceAs (Sc.Bits UInt16)
  | .u128 => inferInstanceAs (Sc.Bits (UInt64 × UInt64))
  | .i128 => inferInstanceAs (Sc.Bits (UInt64 × UInt64))

@[reducible] def _root_.Noema.FloatWidth.bitsInst : (w : FloatWidth) → Sc.Bits w.srep.T
  | .f32 => inferInstanceAs (Sc.Bits UInt32) | .f64 => inferInstanceAs (Sc.Bits UInt64)

@[reducible] def _root_.Noema.MemScalar.bitsInst : (k : MemScalar) → Sc.Bits k.srep.T
  | .int w => w.bitsInst | .float w => w.bitsInst

/-- The native implementations the table defines (before the exclusion of the two-word widths). -/
def _root_.Noema.Prim.native0? : Prim → Option Native
  | .intAdd => some ⟨sc "intAdd", [.int, .int], .int, false, fun a b => .ok (Sc.intAdd a b)⟩
  | .intSub => some ⟨sc "intSub", [.int, .int], .int, false, fun a b => .ok (Sc.intSub a b)⟩
  | .intMul => some ⟨sc "intMul", [.int, .int], .int, false, fun a b => .ok (Sc.intMul a b)⟩
  | .intDiv => some ⟨sc "intDiv", [.int, .int], .int, true, Sc.intDiv⟩
  | .intMod => some ⟨sc "intMod", [.int, .int], .int, true, Sc.intMod⟩
  | .intNeg => some ⟨sc "intNeg", [.int], .int, false, fun a => .ok (Sc.intNeg a)⟩
  | .intLt => some ⟨sc "intLt", [.int, .int], .bool, false, fun a b => .ok (Sc.intLt a b)⟩
  | .intLe => some ⟨sc "intLe", [.int, .int], .bool, false, fun a b => .ok (Sc.intLe a b)⟩
  | .intEq => some ⟨sc "intEq", [.int, .int], .bool, false, fun a b => .ok (Sc.intEq a b)⟩
  | .boolNot => some ⟨sc "boolNot", [.bool], .bool, false, fun a => .ok (Sc.boolNot a)⟩
  | .boolAnd => some ⟨sc "boolAnd", [.bool, .bool], .bool, false, fun a b => .ok (Sc.boolAnd a b)⟩
  | .boolOr => some ⟨sc "boolOr", [.bool, .bool], .bool, false, fun a b => .ok (Sc.boolOr a b)⟩
  | .boolEq => some ⟨sc "boolEq", [.bool, .bool], .bool, false, fun a b => .ok (Sc.boolEq a b)⟩
  | .strAppend => some ⟨sc "strAppend", [.str, .str], .str, false, fun a b => .ok (Sc.strAppend a b)⟩
  | .strEq => some ⟨sc "strEq", [.str, .str], .bool, false, fun a b => .ok (Sc.strEq a b)⟩
  | .strLen => some ⟨sc "strLen", [.str], .int, false, fun a => .ok (Sc.strLen a)⟩
  | .strLt => some ⟨sc "strLt", [.str, .str], .bool, false, fun a b => .ok (Sc.strLt a b)⟩
  | .strByteLen => some ⟨sc "strByteLen", [.str], .int, false, fun a => .ok (Sc.strByteLen a)⟩
  | .strByteAt => some ⟨sc "strByteAt", [.str, .int], .u8, true, Sc.strByteAt⟩
  | .strSlice => some ⟨sc "strSlice", [.str, .int, .int], .str, true, Sc.strSlice⟩
  | .strOfBytes => some ⟨sc "strOfBytes", [.bytes], .str, true, Sc.strOfBytes⟩
  | .strOfInt => some ⟨sc "strOfInt", [.int], .str, false, fun a => .ok (Sc.strOfInt a)⟩
  | .u64Add => some ⟨sc "u64Add", [.u64, .u64], .u64, false, fun a b => .ok (Sc.u64Add a b)⟩
  | .u64Sub => some ⟨sc "u64Sub", [.u64, .u64], .u64, false, fun a b => .ok (Sc.u64Sub a b)⟩
  | .u64Mul => some ⟨sc "u64Mul", [.u64, .u64], .u64, false, fun a b => .ok (Sc.u64Mul a b)⟩
  | .u64AddChecked => some ⟨sc "u64AddChecked", [.u64, .u64], .u64, true, Sc.u64AddChecked⟩
  | .u64SubChecked => some ⟨sc "u64SubChecked", [.u64, .u64], .u64, true, Sc.u64SubChecked⟩
  | .u64MulChecked => some ⟨sc "u64MulChecked", [.u64, .u64], .u64, true, Sc.u64MulChecked⟩
  | .u64Lt => some ⟨sc "u64Lt", [.u64, .u64], .bool, false, fun a b => .ok (Sc.u64Lt a b)⟩
  | .u64Eq => some ⟨sc "u64Eq", [.u64, .u64], .bool, false, fun a b => .ok (Sc.u64Eq a b)⟩
  | .u64OfInt => some ⟨sc "u64OfInt", [.int], .u64, true, Sc.u64OfInt⟩
  | .charOfU32 => some ⟨sc "charOfU32", [.u32], .char, true, Sc.charOfU32⟩
  | .charToU32 => some ⟨sc "charToU32", [.char], .u32, false, fun a => .ok (Sc.charToU32 a)⟩
  | .charCmp c => some ⟨s!"({sc "charCmp"} {ctorArg c})", [.char, .char], .bool, false,
      fun a b => .ok (Sc.charCmp c a b)⟩
  | .u64ToInt => some ⟨sc "u64ToInt", [.u64], .int, false, fun a => .ok (Sc.u64ToInt a)⟩
  | .iBin op w => some ⟨s!"({sc "ibin"} {iw w} {ctorArg op})", [w.srep, w.srep], w.srep, true,
      fun a b => @Sc.ibin _ w.bitsInst w op a b⟩
  | .iUn op w => some ⟨s!"({sc "iun"} {iw w} {ctorArg op})", [w.srep], w.srep, false,
      fun a => .ok (@Sc.iun _ w.bitsInst w op a)⟩
  | .iCmp c w => some ⟨s!"({sc "icmp"} {iw w} {ctorArg c})", [w.srep, w.srep], .bool, false,
      fun a b => .ok (@Sc.icmp _ w.bitsInst w c a b)⟩
  | .iConv s d => some ⟨s!"({sc "iconv"} {iw s} {iw d})", [s.srep], d.srep, false,
      fun a => .ok (@Sc.iconv _ _ s.bitsInst d.bitsInst s d a)⟩
  | .iOfInt w => some ⟨s!"({sc "iofint"} {iw w})", [.int], w.srep, true,
      fun i => @Sc.iofint _ w.bitsInst w i⟩
  | .iToInt w => some ⟨s!"({sc "itoint"} {iw w})", [w.srep], .int, false,
      fun a => .ok (@Sc.itoint _ w.bitsInst w a)⟩
  | .fBin op w => some ⟨s!"({sc "fbin"} {fw w} {ctorArg op})", [w.srep, w.srep], w.srep, false,
      fun a b => .ok (@Sc.fbin _ w.bitsInst w op a b)⟩
  | .fUn op w => some ⟨s!"({sc "fun1"} {fw w} {ctorArg op})", [w.srep], w.srep, false,
      fun a => .ok (@Sc.fun1 _ w.bitsInst w op a)⟩
  | .fFma w => some ⟨s!"({sc "ffma"} {fw w})", [w.srep, w.srep, w.srep], w.srep, false,
      fun a b c => .ok (@Sc.ffma _ w.bitsInst w a b c)⟩
  | .fCmp c w => some ⟨s!"({sc "fcmp"} {fw w} {ctorArg c})", [w.srep, w.srep], .bool, false,
      fun a b => .ok (@Sc.fcmp _ w.bitsInst w c a b)⟩
  | .fUno w => some ⟨s!"({sc "funo"} {fw w})", [w.srep, w.srep], .bool, false,
      fun a b => .ok (@Sc.funo _ w.bitsInst w a b)⟩
  | .fExt => some ⟨sc "fext", [.f32], .f64, false, fun a => .ok (Sc.fext a)⟩
  | .fTrunc => some ⟨sc "ftrunc", [.f64], .f32, false, fun a => .ok (Sc.ftrunc a)⟩
  | .fOfInt w => some ⟨s!"({sc "fofint"} {fw w})", [.int], w.srep, false,
      fun i => .ok (@Sc.fofint _ w.bitsInst w i)⟩
  | .fToInt w => some ⟨s!"({sc "ftoint"} {fw w})", [w.srep], .int, true,
      fun a => @Sc.ftoint _ w.bitsInst w a⟩
  | .fToIntSat w d => some ⟨s!"({sc "ftointsat"} {fw w} {iw d})", [w.srep], d.srep, false,
      fun a => .ok (@Sc.ftointsat _ _ w.bitsInst d.bitsInst w d a)⟩
  | .fToBits w => some ⟨sc "fbits", [w.srep], w.bitsW.srep, false,
      fun a => .ok (@Sc.fbits _ _ w.bitsInst w.bitsW.bitsInst a)⟩
  | .fOfBits w => some ⟨sc "fbits", [w.bitsW.srep], w.srep, false,
      fun a => .ok (@Sc.fbits _ _ w.bitsW.bitsInst w.bitsInst a)⟩
  | .bytesMake => some ⟨sc "bytesMake", [.int, .u8], .bytes, true, Sc.bytesMake⟩
  | .bytesLen => some ⟨sc "bytesLen", [.bytes], .int, false, fun a => .ok (Sc.bytesLen a)⟩
  | .bytesGet k => some ⟨s!"({sc "bget"} {ctorArg k})", [.bytes, .int], k.srep, true,
      fun b o => @Sc.bget _ k.bitsInst k b o⟩
  | .bytesSet k => some ⟨s!"({sc "bset"} {ctorArg k})", [.bytes, .int, k.srep], .bytes, true,
      fun b o v => @Sc.bset _ k.bitsInst k b o v⟩
  | .bytesSlice => some ⟨sc "bytesSlice", [.bytes, .int, .int], .bytes, true, Sc.bytesSlice⟩
  | .bytesConcat => some ⟨sc "bytesConcat", [.bytes, .bytes], .bytes, false, fun a b => .ok (Sc.bytesConcat a b)⟩
  | .arrMake _ | .arrLen _ | .arrGet _ | .arrSet _ | .arrPush _ | .arrSlice _
  | .arrFold _ _ | .arrMap _ _ | .arrFoldK _ _ | .arrMapK _ _ | .arrEmpty _ => none
  | .callForeign _ _ _ => none

/-- Representations that are a pair of words (`u128`, `i128`): the generator's scalar patterns
(`.lit (.<ctor> x)`) and its boxing assume one field, so these values stay on the uniform path
(`SRep.ofTy` is `none` for them and no native primitive takes or returns one; WG-6416). -/
def SRep.twoWord : SRep → Bool
  | .u128 | .i128 => true
  | _ => false

/-- The native implementation of a primitive, if any: none involving a two-word representation. -/
def _root_.Noema.Prim.native? (p : Prim) : Option Native :=
  match p.native0? with
  | some n => if n.args.any SRep.twoWord || n.res.twoWord then none else some n
  | none => none

theorem _root_.Noema.Prim.native?_native0 {p : Prim} {n : Native} (h : p.native? = some n) :
    p.native0? = some n := by
  unfold Prim.native? at h
  cases h0 : p.native0? with
  | none => simp [h0] at h
  | some m =>
    simp only [h0] at h
    split at h
    · cases h
    · cases h; rfl

theorem _root_.Except.map_map_eq {ε α β γ : Type} {f : β → γ} {g : α → β} {h : α → γ} (e : Except ε α)
    (hfg : ∀ x, f (g x) = h x) : (e.map g).map f = e.map h := by
  cases e <;> simp [Except.map, hfg]

/-- **Native agreement.**  Every native primitive computes `Prim.eval` on unboxed values:
on boxed native arguments, the reference result is the native result, boxed. -/
theorem Native.sound {p : Prim} {n : Native} (h : p.native? = some n) (xs : SRep.Args n.args) :
    Prim.eval p (SRep.boxArgs n.args xs) = n.run xs := by
  replace h := Prim.native?_native0 h
  cases p <;> simp only [Prim.native0?, Option.some.injEq, reduceCtorEq] at h <;> subst h <;>
    (try cases ‹MemScalar›) <;> (try cases ‹IntWidth›) <;> (try cases ‹FloatWidth›) <;> (try cases ‹IntWidth›) <;>
    simp only [SRep.Args, IntWidth.srep, FloatWidth.srep, FloatWidth.bitsW] at xs <;>
    (repeat (first | obtain ⟨_, xs⟩ := xs)) <;>
    first
    | rfl
    | (simp only [Prim.eval, litBin, litUn, SRep.boxArgs, SRep.box, Native.run, SRep.Fn.call,
        IntWidth.get, Sc.ibin, Sc.iofint, Sc.Bits.toNat, Sc.Bits.ofNat, IntWidth.srep,
        Sc.bget, MemScalar.srep, MemScalar.lit, FloatWidth.srep]
       apply Eq.symm; apply Except.map_map_eq; intro; rfl)

end Noema.Backend
