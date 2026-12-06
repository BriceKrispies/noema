import Noema.Core.Num
import Noema.Core.StrBytes
/-!
# Noema kernel syntax

The smallest vocabulary from which every Noema program is built.  These
definitions *are* the formal specification: the reference machine
(`Noema.Core.Machine`), the type system (`Noema.Core.Typing`) and every later
layer use exactly these types.

* Variables are de Bruijn indices, so alpha-equivalent terms are *equal*
  (`Noema.Core.Binding` states this formally).
* Type parameters of definitions and algebraic types are de Bruijn indices
  `Ty.tvar i`; instantiation is parallel substitution `Ty.subst`.
* Every binder carries its type annotation, so type checking is syntax
  directed and needs no inference.
-/
namespace Noema

/-- Logical identities of semantic objects.  Stable across revisions. -/
abbrev TypeId := String
abbrev DefId := String
abbrev EffId := String

/-- Types.  `arrow dom eff cod` is a function whose body may perform the
effect operations listed in `eff` (its *latent* effects). -/
inductive Ty where
  | int
  | bool
  | str
  | unit
  | u64
  | u8 | u16 | u32 | i32 | i64
  /-- WG-6416: the rest of the fixed-width family, and the Unicode scalar value. -/
  | i8 | i16 | u128 | i128 | char
  /-- IEEE-754 binary32 / binary64 (`Noema.Core.Num`). -/
  | f32 | f64
  /-- Immutable byte buffers. -/
  | bytes
  /-- Immutable arrays of elements of one type (WG-6253). -/
  | array (elem : Ty)
  | tvar (i : Nat)
  | arrow (dom : Ty) (eff : List EffId) (cod : Ty)
  | adt (name : TypeId) (args : List Ty)
  deriving Inhabited

mutual
/-- Structural rendering (derived `Repr` would be `partial` for nested types). -/
def Ty.fmt : Ty → String
  | .int => "int" | .bool => "bool" | .str => "str" | .unit => "unit" | .u64 => "u64"
  | .u8 => "u8" | .u16 => "u16" | .u32 => "u32" | .i32 => "i32" | .i64 => "i64"
  | .i8 => "i8" | .i16 => "i16" | .u128 => "u128" | .i128 => "i128" | .char => "char"
  | .f32 => "f32" | .f64 => "f64" | .bytes => "bytes"
  | .array t => "array[" ++ Ty.fmt t ++ "]"
  | .tvar i => s!"'{i}"
  | .arrow a e b => "(" ++ Ty.fmt a ++ " -" ++ toString e ++ "-> " ++ Ty.fmt b ++ ")"
  | .adt n args => n ++ "[" ++ Ty.fmtList args ++ "]"
def Ty.fmtList : List Ty → String
  | [] => ""
  | [t] => Ty.fmt t
  | t :: ts => Ty.fmt t ++ ", " ++ Ty.fmtList ts
end

instance : Repr Ty := ⟨fun t _ => Std.Format.text t.fmt⟩
instance : ToString Ty := ⟨Ty.fmt⟩

mutual
/-- Structural equality test on types (Lean cannot derive it for nested types). -/
def Ty.beq : Ty → Ty → Bool
  | .int, .int | .bool, .bool | .str, .str | .unit, .unit | .u64, .u64 => true
  | .u8, .u8 | .u16, .u16 | .u32, .u32 | .i32, .i32 | .i64, .i64 => true
  | .i8, .i8 | .i16, .i16 | .u128, .u128 | .i128, .i128 | .char, .char => true
  | .f32, .f32 | .f64, .f64 | .bytes, .bytes => true
  | .array a, .array b => Ty.beq a b
  | .tvar i, .tvar j => i == j
  | .arrow a e b, .arrow a' e' b' => Ty.beq a a' && e == e' && Ty.beq b b'
  | .adt n as, .adt n' as' => n == n' && Ty.beqList as as'
  | _, _ => false
def Ty.beqList : List Ty → List Ty → Bool
  | [], [] => true
  | a :: as, b :: bs => Ty.beq a b && Ty.beqList as bs
  | _, _ => false
end

mutual
theorem Ty.eq_of_beq : (a b : Ty) → Ty.beq a b = true → a = b
  | .int, b, h | .bool, b, h | .str, b, h | .unit, b, h | .u64, b, h
  | .u8, b, h | .u16, b, h | .u32, b, h | .i32, b, h | .i64, b, h
  | .i8, b, h | .i16, b, h | .u128, b, h | .i128, b, h | .char, b, h
  | .f32, b, h | .f64, b, h | .bytes, b, h => by
      cases b <;> simp_all [Ty.beq]
  | .tvar i, b, h => by cases b <;> simp_all [Ty.beq]
  | .array x, b, h => by
      cases b <;> simp [Ty.beq] at h
      case array y => rw [Ty.eq_of_beq x y h]
  | .arrow x e y, b, h => by
      cases b <;> simp [Ty.beq] at h
      case arrow x' e' y' =>
        rw [Ty.eq_of_beq x x' h.1.1, h.1.2, Ty.eq_of_beq y y' h.2]
  | .adt n as, b, h => by
      cases b <;> simp [Ty.beq] at h
      case adt n' as' => rw [h.1, Ty.eq_of_beqList as as' h.2]
theorem Ty.eq_of_beqList : (a b : List Ty) → Ty.beqList a b = true → a = b
  | [], b, h => by cases b <;> simp_all [Ty.beqList]
  | x :: xs, b, h => by
      cases b <;> simp [Ty.beqList] at h
      case cons y ys => rw [Ty.eq_of_beq x y h.1, Ty.eq_of_beqList xs ys h.2]
end

mutual
theorem Ty.beq_refl : (a : Ty) → Ty.beq a a = true
  | .int | .bool | .str | .unit | .u64 | .u8 | .u16 | .u32 | .i32 | .i64
  | .i8 | .i16 | .u128 | .i128 | .char
  | .f32 | .f64 | .bytes => rfl
  | .tvar i => by simp [Ty.beq]
  | .array x => by simp [Ty.beq, Ty.beq_refl x]
  | .arrow x e y => by simp [Ty.beq, Ty.beq_refl x, Ty.beq_refl y]
  | .adt n as => by simp [Ty.beq, Ty.beqList_refl as]
theorem Ty.beqList_refl : (a : List Ty) → Ty.beqList a a = true
  | [] => rfl
  | x :: xs => by simp [Ty.beqList, Ty.beq_refl x, Ty.beqList_refl xs]
end

instance : DecidableEq Ty := fun a b =>
  if h : Ty.beq a b = true then isTrue (Ty.eq_of_beq a b h)
  else isFalse (fun e => h (e ▸ Ty.beq_refl a))

mutual
/-- Parallel type substitution.  Out-of-range variables map to `unit`, which
makes substitution composition hold unconditionally (`Ty.subst_subst`). -/
def Ty.subst (σ : List Ty) : Ty → Ty
  | .int => .int
  | .bool => .bool
  | .str => .str
  | .unit => .unit
  | .u64 => .u64
  | .u8 => .u8
  | .u16 => .u16
  | .u32 => .u32
  | .i32 => .i32
  | .i64 => .i64
  | .i8 => .i8
  | .i16 => .i16
  | .u128 => .u128
  | .i128 => .i128
  | .char => .char
  | .f32 => .f32
  | .f64 => .f64
  | .bytes => .bytes
  | .array t => .array (Ty.subst σ t)
  | .tvar i => σ.getD i .unit
  | .arrow a e b => .arrow (Ty.subst σ a) e (Ty.subst σ b)
  | .adt n args => .adt n (Ty.substList σ args)
def Ty.substList (σ : List Ty) : List Ty → List Ty
  | [] => []
  | t :: ts => Ty.subst σ t :: Ty.substList σ ts
end

mutual
/-- A type is closed when it mentions no type variable. -/
def Ty.closed : Ty → Bool
  | .tvar _ => false
  | .array t => Ty.closed t
  | .arrow a _ b => Ty.closed a && Ty.closed b
  | .adt _ args => Ty.closedList args
  | _ => true
def Ty.closedList : List Ty → Bool
  | [] => true
  | t :: ts => Ty.closed t && Ty.closedList ts
end

/-- Literal values. -/
inductive Lit where
  | int (v : Int)
  | bool (v : Bool)
  | str (v : String)
  | unit
  | u64 (v : UInt64)
  | u8 (v : UInt8)
  | u16 (v : UInt16)
  | u32 (v : UInt32)
  /-- Two's complement bit pattern. -/
  | i32 (v : UInt32)
  | i64 (v : UInt64)
  | i8 (v : UInt8)
  | i16 (v : UInt16)
  /-- 128-bit patterns: low and high 64-bit words (WG-6416). -/
  | u128 (lo hi : UInt64)
  | i128 (lo hi : UInt64)
  /-- A Unicode scalar value (never a surrogate, never above U+10FFFF). -/
  | char (v : Char)
  /-- IEEE-754 bit pattern. -/
  | f32 (v : UInt32)
  | f64 (v : UInt64)
  /-- Held as a `ByteArray`: `O(1)` access, in-place update when unshared (WG-6253). -/
  | bytes (v : ByteArray)
  deriving Repr, Inhabited, DecidableEq

def Lit.ty : Lit → Ty
  | .int _ => .int
  | .bool _ => .bool
  | .str _ => .str
  | .unit => .unit
  | .u64 _ => .u64
  | .u8 _ => .u8
  | .u16 _ => .u16
  | .u32 _ => .u32
  | .i32 _ => .i32
  | .i64 _ => .i64
  | .i8 _ => .i8
  | .i16 _ => .i16
  | .u128 _ _ => .u128
  | .i128 _ _ => .i128
  | .char _ => .char
  | .f32 _ => .f32
  | .f64 _ => .f64
  | .bytes _ => .bytes

/-- Base types: inhabited only by literals. -/
def Ty.isBase : Ty → Bool
  | .int | .bool | .str | .unit | .u64 | .u8 | .u16 | .u32 | .i32 | .i64
  | .i8 | .i16 | .u128 | .i128 | .char
  | .f32 | .f64 | .bytes => true
  | _ => false

def IntWidth.ty : IntWidth → Ty
  | .u8 => .u8 | .u16 => .u16 | .u32 => .u32 | .u64 => .u64 | .i32 => .i32 | .i64 => .i64
  | .i8 => .i8 | .i16 => .i16 | .u128 => .u128 | .i128 => .i128

/-- Bit pattern of a literal of this width. -/
def IntWidth.get : IntWidth → Lit → Option Nat
  | .u8, .u8 v => some v.toNat
  | .u16, .u16 v => some v.toNat
  | .u32, .u32 v => some v.toNat
  | .u64, .u64 v => some v.toNat
  | .i32, .i32 v => some v.toNat
  | .i64, .i64 v => some v.toNat
  | .i8, .i8 v => some v.toNat
  | .i16, .i16 v => some v.toNat
  | .u128, .u128 lo hi => some (lo.toNat + 2 ^ 64 * hi.toNat)
  | .i128, .i128 lo hi => some (lo.toNat + 2 ^ 64 * hi.toNat)
  | _, _ => none

/-- Literal of a bit pattern (reduced modulo the width). -/
def IntWidth.lit : IntWidth → Nat → Lit
  | .u8, n => .u8 (UInt8.ofNat n)
  | .u16, n => .u16 (UInt16.ofNat n)
  | .u32, n => .u32 (UInt32.ofNat n)
  | .u64, n => .u64 (UInt64.ofNat n)
  | .i32, n => .i32 (UInt32.ofNat n)
  | .i64, n => .i64 (UInt64.ofNat n)
  | .i8, n => .i8 (UInt8.ofNat n)
  | .i16, n => .i16 (UInt16.ofNat n)
  | .u128, n => .u128 (UInt64.ofNat n) (UInt64.ofNat (n / 2 ^ 64))
  | .i128, n => .i128 (UInt64.ofNat n) (UInt64.ofNat (n / 2 ^ 64))

def FloatWidth.ty : FloatWidth → Ty
  | .f32 => .f32 | .f64 => .f64

def FloatWidth.get : FloatWidth → Lit → Option Nat
  | .f32, .f32 v => some v.toNat
  | .f64, .f64 v => some v.toNat
  | _, _ => none

def FloatWidth.lit : FloatWidth → Nat → Lit
  | .f32, n => .f32 (UInt32.ofNat n)
  | .f64, n => .f64 (UInt64.ofNat n)

/-- The unsigned width of a format's bit pattern. -/
def FloatWidth.bitsW : FloatWidth → IntWidth
  | .f32 => .u32 | .f64 => .u64

def MemScalar.ty : MemScalar → Ty
  | .int w => w.ty
  | .float w => w.ty

def MemScalar.get : MemScalar → Lit → Option Nat
  | .int w => w.get
  | .float w => w.get

def MemScalar.lit : MemScalar → Nat → Lit
  | .int w => w.lit
  | .float w => w.lit


theorem word128_lo (lo hi : UInt64) : UInt64.ofNat (lo.toNat + 18446744073709551616 * hi.toNat) = lo := by
  have h1 := lo.toNat_lt_size
  apply UInt64.toNat_inj.mp
  rw [UInt64.toNat_ofNat']
  simp only [UInt64.size] at h1 ⊢
  omega

theorem word128_hi (lo hi : UInt64) :
    UInt64.ofNat ((lo.toNat + 18446744073709551616 * hi.toNat) / 18446744073709551616) = hi := by
  have h1 := lo.toNat_lt_size
  have h2 := hi.toNat_lt_size
  apply UInt64.toNat_inj.mp
  rw [UInt64.toNat_ofNat']
  simp only [UInt64.size] at h1 h2 ⊢
  omega

/-- A literal stores its bit pattern modulo the width: wrapped results are kept exactly. -/
theorem IntWidth.get_lit (w : IntWidth) (n : Nat) : w.get (w.lit n) = some (n % w.modulus) := by
  cases w <;> simp [IntWidth.get, IntWidth.lit, IntWidth.modulus, IntWidth.bits] <;> omega

theorem IntWidth.get_lit_wrap (w : IntWidth) (i : Int) : w.get (w.lit (w.wrap i)) = some (w.wrap i) := by
  rw [IntWidth.get_lit, Nat.mod_eq_of_lt (IntWidth.wrap_lt w i)]

@[simp] theorem IntWidth.ty_isBase (w : IntWidth) : w.ty.isBase = true := by cases w <;> rfl
@[simp] theorem FloatWidth.ty_isBase (w : FloatWidth) : w.ty.isBase = true := by cases w <;> rfl
@[simp] theorem MemScalar.ty_isBase (k : MemScalar) : k.ty.isBase = true := by
  cases k <;> simp [MemScalar.ty]
@[simp] theorem IntWidth.lit_ty (w : IntWidth) (n : Nat) : (w.lit n).ty = w.ty := by cases w <;> rfl
@[simp] theorem FloatWidth.lit_ty (w : FloatWidth) (n : Nat) : (w.lit n).ty = w.ty := by cases w <;> rfl
@[simp] theorem MemScalar.lit_ty (k : MemScalar) (n : Nat) : (k.lit n).ty = k.ty := by
  cases k <;> simp [MemScalar.lit, MemScalar.ty]

/-- Primitive operations on literals.  Their meaning is `Prim.eval`. -/
inductive Prim where
  | intAdd | intSub | intMul | intDiv | intMod | intNeg | intLt | intLe | intEq
  | boolNot | boolAnd | boolOr | boolEq
  | strAppend | strEq | strLen | strOfInt
  /-- String order: the lexicographic order on code points, which is the order of the UTF-8
  bytes (WG-6259; the key order of finite maps). -/
  | strLt
  /-- UTF-8 byte access (WG-6260): `str.byteLen s`, `str.byteAt s i` (fails outside the string),
  `str.ofBytes b` (fails on invalid UTF-8), `str.slice s off len` (fails off a character boundary). -/
  | strByteLen | strByteAt | strOfBytes | strSlice
  | u64Add | u64Sub | u64Mul
  | u64AddChecked | u64SubChecked | u64MulChecked
  | u64Lt | u64Eq | u64OfInt | u64ToInt
  /-- Fixed-width integers (`Noema.Core.Num`, `IntWidth`). -/
  | iBin (op : IntOp) (w : IntWidth)
  | iUn (op : IntUnOp) (w : IntWidth)
  | iCmp (op : NumCmp) (w : IntWidth)
  /-- zext / sext / trunc / reinterpretation from `src` to `dst`. -/
  | iConv (src dst : IntWidth)
  /-- From `int`; fails outside the width's range. -/
  | iOfInt (w : IntWidth)
  | iToInt (w : IntWidth)
  /-- Unicode scalar values (WG-6416): checked from `u32` (a surrogate or a value above
  U+10FFFF is a structured failure), to `u32`, and ordered by code point. -/
  | charOfU32 | charToU32 | charCmp (op : NumCmp)
  /-- IEEE-754 binary32 / binary64, round to nearest even. -/
  | fBin (op : FloatOp) (w : FloatWidth)
  | fUn (op : FloatUnOp) (w : FloatWidth)
  | fFma (w : FloatWidth)
  | fCmp (op : NumCmp) (w : FloatWidth)
  /-- Unordered: either operand is a NaN. -/
  | fUno (w : FloatWidth)
  /-- binary32 → binary64. -/
  | fExt
  /-- binary64 → binary32 (rounded). -/
  | fTrunc
  | fOfInt (w : FloatWidth)
  /-- Truncation toward zero to `int`; fails on NaN / infinity. -/
  | fToInt (w : FloatWidth)
  /-- Truncation toward zero, saturating at `dst`'s bounds; NaN gives 0. -/
  | fToIntSat (w : FloatWidth) (dst : IntWidth)
  | fToBits (w : FloatWidth)
  | fOfBits (w : FloatWidth)
  /-- Byte buffers (immutable; little endian). -/
  | bytesMake | bytesLen | bytesGet (k : MemScalar) | bytesSet (k : MemScalar)
  | bytesSlice | bytesConcat
  /-- Arrays (WG-6253), parameterised by their element type(s); see `ArrOp` and
  `Noema.Core.Arr` for their meaning.  `arrFold`/`arrMap` apply a *pure* function
  to the elements; `arrFoldK`/`arrMapK` are their resumption points (the machine
  continues a fold or map with them; they are ordinary, total primitives). -/
  | arrMake (t : Ty) | arrLen (t : Ty) | arrGet (t : Ty) | arrSet (t : Ty)
  | arrPush (t : Ty) | arrSlice (t : Ty)
  | arrFold (t s : Ty) | arrMap (t s : Ty) | arrFoldK (t s : Ty) | arrMapK (t s : Ty)
  | arrEmpty (t : Ty)
  /-- Call of a trusted pure foreign function (semantic object `foreign`),
  carrying the signature it is typed at.  The reference machine does not
  evaluate foreign code: the call is a structured failure there
  (`foreignCallMsg`); backends that link the trusted symbol may run it. -/
  | callForeign (id : String) (params : List Ty) (res : Ty)
  deriving Repr, Inhabited, DecidableEq

/-- Argument and result types of each primitive. -/
def Prim.sig : Prim → List Ty × Ty
  | .intAdd | .intSub | .intMul | .intDiv | .intMod => ([.int, .int], .int)
  | .intNeg => ([.int], .int)
  | .intLt | .intLe | .intEq => ([.int, .int], .bool)
  | .boolNot => ([.bool], .bool)
  | .boolAnd | .boolOr | .boolEq => ([.bool, .bool], .bool)
  | .strAppend => ([.str, .str], .str)
  | .strEq => ([.str, .str], .bool)
  | .strLen => ([.str], .int)
  | .strOfInt => ([.int], .str)
  | .strLt => ([.str, .str], .bool)
  | .strByteLen => ([.str], .int)
  | .strByteAt => ([.str, .int], .u8)
  | .strOfBytes => ([.bytes], .str)
  | .strSlice => ([.str, .int, .int], .str)
  | .u64Add | .u64Sub | .u64Mul | .u64AddChecked | .u64SubChecked | .u64MulChecked => ([.u64, .u64], .u64)
  | .u64Lt | .u64Eq => ([.u64, .u64], .bool)
  | .u64OfInt => ([.int], .u64)
  | .u64ToInt => ([.u64], .int)
  | .iBin _ w => ([w.ty, w.ty], w.ty)
  | .iUn _ w => ([w.ty], w.ty)
  | .iCmp _ w => ([w.ty, w.ty], .bool)
  | .iConv s d => ([s.ty], d.ty)
  | .iOfInt w => ([.int], w.ty)
  | .iToInt w => ([w.ty], .int)
  | .charOfU32 => ([.u32], .char)
  | .charToU32 => ([.char], .u32)
  | .charCmp _ => ([.char, .char], .bool)
  | .fBin _ w => ([w.ty, w.ty], w.ty)
  | .fUn _ w => ([w.ty], w.ty)
  | .fFma w => ([w.ty, w.ty, w.ty], w.ty)
  | .fCmp _ w | .fUno w => ([w.ty, w.ty], .bool)
  | .fExt => ([.f32], .f64)
  | .fTrunc => ([.f64], .f32)
  | .fOfInt w => ([.int], w.ty)
  | .fToInt w => ([w.ty], .int)
  | .fToIntSat w d => ([w.ty], d.ty)
  | .fToBits w => ([w.ty], w.bitsW.ty)
  | .fOfBits w => ([w.bitsW.ty], w.ty)
  | .bytesMake => ([.int, .u8], .bytes)
  | .bytesLen => ([.bytes], .int)
  | .bytesGet k => ([.bytes, .int], k.ty)
  | .bytesSet k => ([.bytes, .int, k.ty], .bytes)
  | .bytesSlice => ([.bytes, .int, .int], .bytes)
  | .bytesConcat => ([.bytes, .bytes], .bytes)
  | .arrMake t => ([.int, t], .array t)
  | .arrLen t => ([.array t], .int)
  | .arrGet t => ([.array t, .int], t)
  | .arrSet t => ([.array t, .int, t], .array t)
  | .arrPush t => ([.array t, t], .array t)
  | .arrSlice t => ([.array t, .int, .int], .array t)
  | .arrFold t s => ([.array t, s, .arrow s [] (.arrow t [] s)], s)
  | .arrMap t s => ([.array t, .arrow t [] s], .array s)
  | .arrFoldK t s => ([.array t, .arrow s [] (.arrow t [] s), .int, s], s)
  | .arrMapK t s => ([.array t, .arrow t [] s, .int, .array s, s], .array s)
  | .arrEmpty t => ([], .array t)
  | .callForeign _ ps r => if ps.all Ty.isBase && r.isBase then (ps, r) else ([], .unit)

def Lit.getInt : Lit → Option Int | .int v => some v | _ => none
def Lit.getBool : Lit → Option Bool | .bool v => some v | _ => none
def Lit.getStr : Lit → Option String | .str v => some v | _ => none
def Lit.getU64 : Lit → Option UInt64 | .u64 v => some v | _ => none
def Lit.getChar : Lit → Option Char | .char v => some v | _ => none
def Lit.getU8 : Lit → Option UInt8 | .u8 v => some v | _ => none
def Lit.getBytes : Lit → Option ByteArray | .bytes v => some v | _ => none

def illTypedPrim : String := "ill-typed primitive application"

/-- A unary primitive: decode the argument, compute, encode the result. -/
def litUn (inp : Lit → Option α) (out : γ → Lit) (f : α → Except String γ) : List Lit → Except String Lit
  | [a] => match inp a with
    | some x => (f x).map out
    | none => .error illTypedPrim
  | _ => .error illTypedPrim

/-- A binary primitive. -/
def litBin (inp₁ : Lit → Option α) (inp₂ : Lit → Option β) (out : γ → Lit) (f : α → β → Except String γ) :
    List Lit → Except String Lit
  | [a, b] => match inp₁ a, inp₂ b with
    | some x, some y => (f x y).map out
    | _, _ => .error illTypedPrim
  | _ => .error illTypedPrim

/-- A ternary primitive. -/
def litTer (inp₁ : Lit → Option α) (inp₂ : Lit → Option β) (inp₃ : Lit → Option δ) (out : γ → Lit)
    (f : α → β → δ → Except String γ) : List Lit → Except String Lit
  | [a, b, c] => match inp₁ a, inp₂ b, inp₃ c with
    | some x, some y, some z => (f x y z).map out
    | _, _, _ => .error illTypedPrim
  | _ => .error illTypedPrim

/-- The reference machine's answer to a foreign call (see `Prim.callForeign`). -/
def foreignCallMsg (id : String) : String :=
  s!"foreign function '{id}' is trusted host code: the reference machine does not evaluate it"

/-- Meaning of primitives.  `.error` is a *structured failure* of the
authored program (division by zero, checked overflow); an argument list of the
wrong shape is reported as `illTypedPrim`, which the type system rules out
(`Noema.Core.Safety` shows well-typed primitive applications never get stuck). -/
def Prim.eval : Prim → List Lit → Except String Lit
  | .intAdd => litBin Lit.getInt Lit.getInt Lit.int fun a b => .ok (a + b)
  | .intSub => litBin Lit.getInt Lit.getInt Lit.int fun a b => .ok (a - b)
  | .intMul => litBin Lit.getInt Lit.getInt Lit.int fun a b => .ok (a * b)
  | .intDiv => litBin Lit.getInt Lit.getInt Lit.int fun a b =>
      if b = 0 then .error "division by zero" else .ok (a / b)
  | .intMod => litBin Lit.getInt Lit.getInt Lit.int fun a b =>
      if b = 0 then .error "division by zero" else .ok (a % b)
  | .intNeg => litUn Lit.getInt Lit.int fun a => .ok (-a)
  | .intLt => litBin Lit.getInt Lit.getInt Lit.bool fun a b => .ok (decide (a < b))
  | .intLe => litBin Lit.getInt Lit.getInt Lit.bool fun a b => .ok (decide (a ≤ b))
  | .intEq => litBin Lit.getInt Lit.getInt Lit.bool fun a b => .ok (decide (a = b))
  | .boolNot => litUn Lit.getBool Lit.bool fun a => .ok (!a)
  | .boolAnd => litBin Lit.getBool Lit.getBool Lit.bool fun a b => .ok (a && b)
  | .boolOr => litBin Lit.getBool Lit.getBool Lit.bool fun a b => .ok (a || b)
  | .boolEq => litBin Lit.getBool Lit.getBool Lit.bool fun a b => .ok (a == b)
  | .strAppend => litBin Lit.getStr Lit.getStr Lit.str fun a b => .ok (a ++ b)
  | .strEq => litBin Lit.getStr Lit.getStr Lit.bool fun a b => .ok (decide (a = b))
  | .strLen => litUn Lit.getStr Lit.int fun a => .ok a.length
  | .strOfInt => litUn Lit.getInt Lit.str fun a => .ok (toString a)
  | .strLt => litBin Lit.getStr Lit.getStr Lit.bool fun a b => .ok (decide (a < b))
  | .strByteLen => litUn Lit.getStr Lit.int fun s => .ok (s.utf8ByteSize : Int)
  | .strByteAt => litBin Lit.getStr Lit.getInt Lit.u8 strByteAtSpec
  | .strOfBytes => litUn Lit.getBytes Lit.str strOfBytesSpec
  | .strSlice => litTer Lit.getStr Lit.getInt Lit.getInt Lit.str strSliceSpec
  | .u64Add => litBin Lit.getU64 Lit.getU64 Lit.u64 fun a b => .ok (a + b)
  | .u64Sub => litBin Lit.getU64 Lit.getU64 Lit.u64 fun a b => .ok (a - b)
  | .u64Mul => litBin Lit.getU64 Lit.getU64 Lit.u64 fun a b => .ok (a * b)
  | .u64AddChecked => litBin Lit.getU64 Lit.getU64 Lit.u64 fun a b =>
      if a.toNat + b.toNat < UInt64.size then .ok (a + b) else .error "u64 overflow"
  | .u64SubChecked => litBin Lit.getU64 Lit.getU64 Lit.u64 fun a b =>
      if b.toNat ≤ a.toNat then .ok (a - b) else .error "u64 underflow"
  | .u64MulChecked => litBin Lit.getU64 Lit.getU64 Lit.u64 fun a b =>
      if a.toNat * b.toNat < UInt64.size then .ok (a * b) else .error "u64 overflow"
  | .u64Lt => litBin Lit.getU64 Lit.getU64 Lit.bool fun a b => .ok (decide (a < b))
  | .u64Eq => litBin Lit.getU64 Lit.getU64 Lit.bool fun a b => .ok (decide (a = b))
  | .u64OfInt => litUn Lit.getInt Lit.u64 fun a =>
      if 0 ≤ a ∧ a < UInt64.size then .ok (UInt64.ofNat a.toNat) else .error "u64 out of range"
  | .u64ToInt => litUn Lit.getU64 Lit.int fun a => .ok a.toNat
  | .iBin op w => litBin w.get w.get w.lit fun a b => w.binop op a b
  | .iUn op w => litUn w.get w.lit fun a => .ok (w.unop op a)
  | .iCmp c w => litBin w.get w.get Lit.bool fun a b => .ok (w.cmp c a b)
  | .iConv s d => litUn s.get d.lit fun a => .ok (IntWidth.conv s d a)
  | .iOfInt w => litUn Lit.getInt w.lit w.ofIntChecked
  | .iToInt w => litUn w.get Lit.int fun a => .ok (w.toInt a)
  | .charOfU32 => litUn IntWidth.u32.get Lit.char charOfNat
  | .charToU32 => litUn Lit.getChar IntWidth.u32.lit fun c => .ok c.val.toNat
  | .charCmp c => litBin Lit.getChar Lit.getChar Lit.bool fun a b => .ok (IntWidth.u32.cmp c a.val.toNat b.val.toNat)
  | .fBin op w => litBin w.get w.get w.lit fun a b => .ok (w.binop op a b)
  | .fUn op w => litUn w.get w.lit fun a => .ok (w.unop op a)
  | .fFma w => litTer w.get w.get w.get w.lit fun a b c => .ok (w.fmt.fma a b c)
  | .fCmp c w => litBin w.get w.get Lit.bool fun a b => .ok (w.fmt.cmp c a b)
  | .fUno w => litBin w.get w.get Lit.bool fun a b => .ok (w.fmt.unordered a b)
  | .fExt => litUn FloatWidth.f32.get FloatWidth.f64.lit fun a => .ok (FFmt.ext a)
  | .fTrunc => litUn FloatWidth.f64.get FloatWidth.f32.lit fun a => .ok (FFmt.trunc a)
  | .fOfInt w => litUn Lit.getInt w.lit fun i => .ok (w.fmt.ofInt i)
  | .fToInt w => litUn w.get Lit.int w.fmt.toIntTrunc
  | .fToIntSat w d => litUn w.get d.lit fun a => .ok (w.fmt.toIntSat d a)
  | .fToBits w => litUn w.get w.bitsW.lit fun a => .ok a
  | .fOfBits w => litUn w.bitsW.get w.lit fun a => .ok a
  | .bytesMake => litBin Lit.getInt Lit.getU8 Lit.bytes bytesMakeBA
  | .bytesLen => litUn Lit.getBytes Lit.int fun b => .ok b.size
  | .bytesGet k => litBin Lit.getBytes Lit.getInt k.lit fun b o => bytesReadBA b o k.size
  | .bytesSet k => litTer Lit.getBytes Lit.getInt k.get Lit.bytes fun b o v => bytesWriteBA b o k.size v
  | .bytesSlice => litTer Lit.getBytes Lit.getInt Lit.getInt Lit.bytes bytesSliceBA
  | .bytesConcat => litBin Lit.getBytes Lit.getBytes Lit.bytes fun a b => .ok (a ++ b)
  /- Array primitives act on runtime values, not literals: the machine runs them
  (`Noema.arrStep`); applied to literals they are ill typed. -/
  | .arrMake _ | .arrLen _ | .arrGet _ | .arrSet _ | .arrPush _ | .arrSlice _
  | .arrFold _ _ | .arrMap _ _ | .arrFoldK _ _ | .arrMapK _ _ | .arrEmpty _ => fun _ => .error illTypedPrim
  | .callForeign id _ _ => fun _ => .error (foreignCallMsg id)

/-! ### Byte-buffer primitives agree with the list specification (WG-6253)

A buffer literal holds a `ByteArray`; on its bytes (`ByteArray.bytes`) every byte
primitive computes exactly the list functions of `Noema.Core.Num`, so the value
semantics is that of the earlier list representation. -/

theorem Prim.eval_bytesLen (b : ByteArray) :
    Prim.eval .bytesLen [.bytes b] = .ok (.int b.bytes.length) := by
  simp only [Prim.eval, litUn, Lit.getBytes, Except.map]
  rw [ByteArray.size_eq_length]

theorem Prim.eval_bytesGet (k : MemScalar) (b : ByteArray) (o : Int) :
    Prim.eval (.bytesGet k) [.bytes b, .int o] = (bytesRead b.bytes o k.size).map k.lit := by
  simp [Prim.eval, litBin, Lit.getBytes, Lit.getInt, bytesReadBA_spec]

theorem Prim.eval_bytesSet (k : MemScalar) (b : ByteArray) (o : Int) (v : Lit) (x : Nat)
    (hv : k.get v = some x) :
    Prim.eval (.bytesSet k) [.bytes b, .int o, v] =
      (bytesWrite b.bytes o k.size x).map fun l => .bytes (.ofBytes l) := by
  simp only [Prim.eval, litTer, Lit.getBytes, Lit.getInt, hv]
  rw [← bytesWriteBA_spec]
  cases bytesWriteBA b o k.size x <;> simp [Except.map]

theorem Prim.eval_bytesSlice (b : ByteArray) (o n : Int) :
    Prim.eval .bytesSlice [.bytes b, .int o, .int n] =
      (Noema.bytesSlice b.bytes o n).map fun l => .bytes (.ofBytes l) := by
  simp only [Prim.eval, litTer, Lit.getBytes, Lit.getInt]
  rw [← bytesSliceBA_spec]
  cases bytesSliceBA b o n <;> simp [Except.map]

theorem Prim.eval_bytesMake (n : Int) (fill : UInt8) :
    Prim.eval .bytesMake [.int n, .u8 fill] = (Noema.bytesMake n fill).map fun l => .bytes (.ofBytes l) := by
  simp only [Prim.eval, litBin, Lit.getInt, Lit.getU8]
  rw [← bytesMakeBA_spec]
  cases bytesMakeBA n fill <;> simp [Except.map]

theorem Prim.eval_bytesConcat (a b : ByteArray) :
    Prim.eval .bytesConcat [.bytes a, .bytes b] = .ok (.bytes (.ofBytes (a.bytes ++ b.bytes))) := by
  simp only [Prim.eval, litBin, Lit.getBytes, Except.map]
  rw [← ByteArray.bytes_append, ByteArray.ofBytes_bytes]

/-- The reference machine never evaluates foreign code: a foreign call is a
structured failure naming the function (kernel purity is kept). -/
theorem Prim.eval_callForeign (id : String) (ps : List Ty) (r : Ty) (ls : List Lit) :
    Prim.eval (.callForeign id ps r) ls = .error (foreignCallMsg id) := rfl

/-- The array operations, without their element types (the machine never looks at
types). -/
inductive ArrOp where
  | make | len | get | set | push | slice | fold | map | foldK | mapK | empty
  deriving Repr, Inhabited, DecidableEq

/-- The array operation of a primitive, if it is one. -/
def Prim.arrOp? : Prim → Option ArrOp
  | .arrMake _ => some .make | .arrLen _ => some .len | .arrGet _ => some .get
  | .arrSet _ => some .set | .arrPush _ => some .push | .arrSlice _ => some .slice
  | .arrFold _ _ => some .fold | .arrMap _ _ => some .map
  | .arrFoldK _ _ => some .foldK | .arrMapK _ _ => some .mapK
  | .arrEmpty _ => some .empty
  | _ => none

/-- The primitive with which the machine resumes a fold or a map. -/
def Prim.arrK : Prim → Prim
  | .arrFold t s | .arrFoldK t s => .arrFoldK t s
  | .arrMap t s | .arrMapK t s => .arrMapK t s
  | p => p

/-- Instantiate the type parameters a primitive carries (array element types). -/
def Prim.substTy (σ : List Ty) : Prim → Prim
  | .arrMake t => .arrMake (t.subst σ) | .arrLen t => .arrLen (t.subst σ)
  | .arrGet t => .arrGet (t.subst σ) | .arrSet t => .arrSet (t.subst σ)
  | .arrPush t => .arrPush (t.subst σ) | .arrSlice t => .arrSlice (t.subst σ)
  | .arrFold t s => .arrFold (t.subst σ) (s.subst σ) | .arrMap t s => .arrMap (t.subst σ) (s.subst σ)
  | .arrFoldK t s => .arrFoldK (t.subst σ) (s.subst σ) | .arrMapK t s => .arrMapK (t.subst σ) (s.subst σ)
  | .arrEmpty t => .arrEmpty (t.subst σ)
  | p => p

/-- A primitive with its type parameters erased (`unit`): what the type-erased IR keeps. -/
def Prim.erase : Prim → Prim
  | .arrMake _ => .arrMake .unit | .arrLen _ => .arrLen .unit
  | .arrGet _ => .arrGet .unit | .arrSet _ => .arrSet .unit
  | .arrPush _ => .arrPush .unit | .arrSlice _ => .arrSlice .unit
  | .arrFold _ _ => .arrFold .unit .unit | .arrMap _ _ => .arrMap .unit .unit
  | .arrFoldK _ _ => .arrFoldK .unit .unit | .arrMapK _ _ => .arrMapK .unit .unit
  | .arrEmpty _ => .arrEmpty .unit
  | p => p

theorem Prim.erase_substTy (σ : List Ty) (p : Prim) : (p.substTy σ).erase = p.erase := by
  cases p <;> rfl

theorem Prim.arrOp?_erase (p : Prim) : p.erase.arrOp? = p.arrOp? := by
  cases p <;> rfl

theorem Prim.arrK_erase (p : Prim) : p.erase.arrK = p.arrK.erase := by
  cases p <;> rfl

theorem Prim.erase_erase (p : Prim) : p.erase.erase = p.erase := by
  cases p <;> rfl

theorem Prim.arrOp?_substTy (σ : List Ty) (p : Prim) : (p.substTy σ).arrOp? = p.arrOp? := by
  cases p <;> rfl

theorem Prim.substTy_of_arrOp?_none (σ : List Ty) {p : Prim} (h : p.arrOp? = none) : p.substTy σ = p := by
  cases p <;> simp_all [Prim.arrOp?, Prim.substTy]

theorem Prim.erase_of_arrOp?_none {p : Prim} (h : p.arrOp? = none) : p.erase = p := by
  cases p <;> simp_all [Prim.arrOp?, Prim.erase]

theorem Prim.eval_arr {p : Prim} {op : ArrOp} (h : p.arrOp? = some op) (ls : List Lit) :
    p.eval ls = .error illTypedPrim := by
  cases p <;> simp_all [Prim.arrOp?, Prim.eval]

theorem Prim.arrOp?_of_eval_ok {p : Prim} {ls : List Lit} {l : Lit} (h : p.eval ls = .ok l) :
    p.arrOp? = none := by
  cases hp : p.arrOp? with
  | none => rfl
  | some op => rw [Prim.eval_arr hp] at h; cases h

/-- Expressions.

* `fn dom eff cod body` is a (possibly recursive) function: inside `body`,
  index 0 is the argument and index 1 is the function itself.
* `con t targs k args` builds constructor `k` of algebraic type `t`.
* `case s alts`: alternative `k` handles constructor `k`; its fields are bound
  with the *last* field at index 0.
* `perform op arg` requests the effect operation `op`; the request is answered
  by whoever interprets the machine (real host, simulator, test).
* `fail ty msg` is structured failure. -/
inductive Expr where
  | var (i : Nat)
  | lit (l : Lit)
  | fn (dom : Ty) (eff : List EffId) (cod : Ty) (body : Expr)
  | app (f a : Expr)
  | letE (v body : Expr)
  | ref (d : DefId) (targs : List Ty)
  | con (t : TypeId) (targs : List Ty) (ctor : Nat) (args : List Expr)
  | case (scrut : Expr) (alts : List Expr)
  | prim (p : Prim) (args : List Expr)
  | ite (c t e : Expr)
  | perform (op : EffId) (arg : Expr)
  | fail (ty : Ty) (msg : String)
  deriving Inhabited

mutual
/-- Structural rendering in constructor notation. -/
def Expr.fmt : Expr → String
  | .var i => s!"#{i}"
  | .lit l => s!"{reprStr l}"
  | .fn a e c b => s!"(fn {a.fmt} {e} {c.fmt} " ++ Expr.fmt b ++ ")"
  | .app f a => "(app " ++ Expr.fmt f ++ " " ++ Expr.fmt a ++ ")"
  | .letE v b => "(let " ++ Expr.fmt v ++ " " ++ Expr.fmt b ++ ")"
  | .ref d ts => s!"(ref {d} [{Ty.fmtList ts}])"
  | .con t ts k args => s!"(con {t} [{Ty.fmtList ts}] {k} [" ++ Expr.fmtList args ++ "])"
  | .case s alts => "(case " ++ Expr.fmt s ++ " [" ++ Expr.fmtList alts ++ "])"
  | .prim p args => s!"(prim {reprStr p} [" ++ Expr.fmtList args ++ "])"
  | .ite c t e => "(if " ++ Expr.fmt c ++ " " ++ Expr.fmt t ++ " " ++ Expr.fmt e ++ ")"
  | .perform op a => s!"(perform {op} " ++ Expr.fmt a ++ ")"
  | .fail ty m => s!"(fail {ty.fmt} {reprStr m})"
def Expr.fmtList : List Expr → String
  | [] => ""
  | [e] => Expr.fmt e
  | e :: es => Expr.fmt e ++ ", " ++ Expr.fmtList es
end

instance : Repr Expr := ⟨fun e _ => Std.Format.text e.fmt⟩

mutual
/-- Structural equality test on expressions. -/
def Expr.beq : Expr → Expr → Bool
  | .var i, .var j => i == j
  | .lit l, .lit l' => l == l'
  | .fn a e b x, .fn a' e' b' x' => a == a' && e == e' && b == b' && Expr.beq x x'
  | .app f a, .app f' a' => Expr.beq f f' && Expr.beq a a'
  | .letE v b, .letE v' b' => Expr.beq v v' && Expr.beq b b'
  | .ref d ts, .ref d' ts' => d == d' && ts == ts'
  | .con t ts k as, .con t' ts' k' as' => t == t' && ts == ts' && k == k' && Expr.beqList as as'
  | .case s as, .case s' as' => Expr.beq s s' && Expr.beqList as as'
  | .prim p as, .prim p' as' => p == p' && Expr.beqList as as'
  | .ite c t e, .ite c' t' e' => Expr.beq c c' && Expr.beq t t' && Expr.beq e e'
  | .perform o a, .perform o' a' => o == o' && Expr.beq a a'
  | .fail t m, .fail t' m' => t == t' && m == m'
  | _, _ => false
def Expr.beqList : List Expr → List Expr → Bool
  | [], [] => true
  | a :: as, b :: bs => Expr.beq a b && Expr.beqList as bs
  | _, _ => false
end

mutual
theorem Expr.eq_of_beq : (a b : Expr) → Expr.beq a b = true → a = b
  | .var _, b, h | .lit _, b, h | .ref _ _, b, h | .fail _ _, b, h => by
      cases b <;> simp_all [Expr.beq]
  | .fn a e c x, b, h => by
      cases b <;> simp [Expr.beq] at h
      case fn a' e' c' x' => rw [h.1.1.1, h.1.1.2, h.1.2, Expr.eq_of_beq x x' h.2]
  | .app f a, b, h => by
      cases b <;> simp [Expr.beq] at h
      case app f' a' => rw [Expr.eq_of_beq f f' h.1, Expr.eq_of_beq a a' h.2]
  | .letE v x, b, h => by
      cases b <;> simp [Expr.beq] at h
      case letE v' x' => rw [Expr.eq_of_beq v v' h.1, Expr.eq_of_beq x x' h.2]
  | .con t ts k as, b, h => by
      cases b <;> simp [Expr.beq] at h
      case con t' ts' k' as' => rw [h.1.1.1, h.1.1.2, h.1.2, Expr.eq_of_beqList as as' h.2]
  | .case s as, b, h => by
      cases b <;> simp [Expr.beq] at h
      case case s' as' => rw [Expr.eq_of_beq s s' h.1, Expr.eq_of_beqList as as' h.2]
  | .prim p as, b, h => by
      cases b <;> simp [Expr.beq] at h
      case prim p' as' => rw [h.1, Expr.eq_of_beqList as as' h.2]
  | .ite c t e, b, h => by
      cases b <;> simp [Expr.beq] at h
      case ite c' t' e' =>
        rw [Expr.eq_of_beq c c' h.1.1, Expr.eq_of_beq t t' h.1.2, Expr.eq_of_beq e e' h.2]
  | .perform o a, b, h => by
      cases b <;> simp [Expr.beq] at h
      case perform o' a' => rw [h.1, Expr.eq_of_beq a a' h.2]
theorem Expr.eq_of_beqList : (a b : List Expr) → Expr.beqList a b = true → a = b
  | [], b, h => by cases b <;> simp_all [Expr.beqList]
  | x :: xs, b, h => by
      cases b <;> simp [Expr.beqList] at h
      case cons y ys => rw [Expr.eq_of_beq x y h.1, Expr.eq_of_beqList xs ys h.2]
end

mutual
theorem Expr.beq_refl : (a : Expr) → Expr.beq a a = true
  | .var _ | .lit _ | .ref _ _ | .fail _ _ => by simp [Expr.beq]
  | .fn _ _ _ x => by simp [Expr.beq, Expr.beq_refl x]
  | .app f a => by simp [Expr.beq, Expr.beq_refl f, Expr.beq_refl a]
  | .letE v x => by simp [Expr.beq, Expr.beq_refl v, Expr.beq_refl x]
  | .con _ _ _ as => by simp [Expr.beq, Expr.beqList_refl as]
  | .case s as => by simp [Expr.beq, Expr.beq_refl s, Expr.beqList_refl as]
  | .prim _ as => by simp [Expr.beq, Expr.beqList_refl as]
  | .ite c t e => by simp [Expr.beq, Expr.beq_refl c, Expr.beq_refl t, Expr.beq_refl e]
  | .perform _ a => by simp [Expr.beq, Expr.beq_refl a]
theorem Expr.beqList_refl : (a : List Expr) → Expr.beqList a a = true
  | [] => rfl
  | x :: xs => by simp [Expr.beqList, Expr.beq_refl x, Expr.beqList_refl xs]
end

instance : DecidableEq Expr := fun a b =>
  if h : Expr.beq a b = true then isTrue (Expr.eq_of_beq a b h)
  else isFalse (fun e => h (e ▸ Expr.beq_refl a))

mutual
/-- Instantiate the type parameters of an expression. -/
def Expr.substTy (σ : List Ty) : Expr → Expr
  | .var i => .var i
  | .lit l => .lit l
  | .fn a e b body => .fn (a.subst σ) e (b.subst σ) (Expr.substTy σ body)
  | .app f a => .app (Expr.substTy σ f) (Expr.substTy σ a)
  | .letE v b => .letE (Expr.substTy σ v) (Expr.substTy σ b)
  | .ref d ts => .ref d (Ty.substList σ ts)
  | .con t ts k args => .con t (Ty.substList σ ts) k (Expr.substTyList σ args)
  | .case s alts => .case (Expr.substTy σ s) (Expr.substTyList σ alts)
  | .prim p args => .prim (p.substTy σ) (Expr.substTyList σ args)
  | .ite c t e => .ite (Expr.substTy σ c) (Expr.substTy σ t) (Expr.substTy σ e)
  | .perform op a => .perform op (Expr.substTy σ a)
  | .fail ty m => .fail (ty.subst σ) m
def Expr.substTyList (σ : List Ty) : List Expr → List Expr
  | [] => []
  | e :: es => Expr.substTy σ e :: Expr.substTyList σ es
end

/-- One constructor of an algebraic type; field types may mention the type's
parameters `tvar 0 .. tvar (arity-1)`. -/
structure CtorDecl where
  name : String
  fields : List Ty
  deriving Repr, Inhabited, DecidableEq

structure TypeDecl where
  arity : Nat
  ctors : List CtorDecl
  deriving Repr, Inhabited, DecidableEq

/-- Signature of an effect operation (closed types). -/
structure EffDecl where
  arg : Ty
  res : Ty
  deriving Repr, Inhabited, DecidableEq

/-- A top-level definition, generic in `params` type parameters.  Its body is
evaluated (purely) whenever it is referenced. -/
structure DefDecl where
  params : Nat
  ty : Ty
  body : Expr
  deriving Repr, Inhabited, DecidableEq

/-- The kernel's view of a program: lookups of declarations by logical
identity.  Snapshots of the semantic database provide these lookups
(`Noema.Graph.Snapshot.toProgram`); the kernel is agnostic of storage. -/
structure Program where
  type? : TypeId → Option TypeDecl
  eff? : EffId → Option EffDecl
  def? : DefId → Option DefDecl
  /-- Signatures of trusted foreign functions (semantic objects `foreign`), used
  only by diagnostics (`Noema.Core.Check.wfExpr`): a `Prim.callForeign` carries
  its own signature, so typing does not depend on this field. -/
  foreign? : String → Option (List Ty × Ty) := fun _ => none

/-- Instantiated field types of a constructor. -/
def CtorDecl.inst (c : CtorDecl) (targs : List Ty) : List Ty := Ty.substList targs c.fields

end Noema
