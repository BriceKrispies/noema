/-!
# Fixed-width integers, IEEE-754 binary floating point and byte buffers

Pure Lean models of the machine numbers the kernel's primitives compute with
(`Noema.Core.Syntax`, `Prim.eval`).  Everything here works on *bit patterns*
held as natural numbers; the kernel stores them in `UInt8` … `UInt64`.  No
hardware floating point (`Float`) is used: the semantics is defined bit by bit.

## Fixed-width integers (`IntWidth`)

`u8 u16 u32 u64 u128` are unsigned, `i8 i16 i32 i64 i128` two's complement (WG-6416).  A value is its bit
pattern `n < 2^bits`; its integer meaning is `IntWidth.toInt`.

* `add sub mul` wrap modulo `2^bits`; `addChecked subChecked mulChecked` fail
  (structured failure) when the exact result leaves the width's range.
* `div rem` truncate toward zero (LLVM `udiv/sdiv/urem/srem`); a zero
  divisor fails with `division by zero`, and the signed minimum divided by `-1`
  fails with `signed division overflow` (for both `div` and `rem`).
* shifts: the amount is read in its own type (here:
  the same width as the shifted value); an amount that is negative or at least
  the bit width is a structured failure (`shift amount out of range`), never
  masked.  `shr` is logical on unsigned and arithmetic on signed widths.
* conversions `conv src dst`: the source's integer meaning reduced modulo
  `2^dst` — sign extension from signed sources, zero extension from unsigned
  ones, truncation to narrower widths, reinterpretation at equal width.

## IEEE-754 binary32 / binary64 (`FloatWidth`)

Rounding is round-to-nearest, ties-to-even only.  Results are correctly
rounded (exact rational arithmetic on naturals, then one rounding).  Subnormals
are fully supported (no flush-to-zero).

NaN policy — chosen to agree with x86-64 SSE/AVX scalar instructions, since
bit-exact agreement with natively compiled code is a goal:
* an operation with NaN operands returns the *first* NaN operand in argument
  order, quieted (quiet bit set, sign and remaining payload kept) — SSE's
  "first source operand" rule (Intel SDM Vol. 1, Table 4-7);
* an invalid operation without NaN operands (`inf - inf`, `0 * inf`, `0/0`,
  `inf/inf`, `sqrt` of a negative, `fma` with an invalid product or
  `inf + -inf`) returns the x86 *default NaN*: `0xFFC00000` / `0xFFF8000000000000`
  (negative, quiet, zero payload);
* `neg`, `abs`, bit casts never touch NaNs except for the sign bit;
* `f32 → f64` keeps sign and payload (shifted up 29 bits), quieted
  (`cvtss2sd`); `f64 → f32` keeps sign and the top 22 payload bits, quieted
  (`cvtsd2ss`).
* `min a b = if a < b then a else b`, `max a b = if a > b then a else b` with
  ordered comparison: exactly x86 `minss/maxss` (second operand when either is a
  NaN or both are zeros).  This is *not*
  IEEE-2008 `minNum` nor IEEE-2019 `minimum`.
* `fma` computes `a*b + c` with a single rounding; NaN operands are scanned in
  the order `a, b, c`.  (Compiled code may reorder `vfmadd` operands; agreement
  on NaN payloads through `fma` is therefore not claimed.)

Comparisons: `eq lt le gt ge` are ordered (false when either operand is a NaN);
`ne` is unordered-or-unequal (C `!=`, LLVM `une`); `uno` tests for a NaN.
`-0 = +0`.

Conversions to integers: `toIntSat` truncates toward zero and saturates at the
destination width's bounds, a NaN converts to `0` (LLVM
`fptosi.sat`/`fptoui.sat`, documented saturation).  `toInt` (to the unbounded
`int`) truncates toward zero and fails on a NaN or an infinity.  Integers to
floats round to nearest even (values beyond the format's range overflow to
infinity, as IEEE prescribes).
-/
namespace Noema

/-- Fixed integer widths. -/
inductive IntWidth where
  | u8 | u16 | u32 | u64 | i32 | i64
  /-- WG-6416: the family is complete at 8, 16, 32, 64 and 128 bits, signed and unsigned. -/
  | u128 | i8 | i16 | i128
  deriving Repr, Inhabited, DecidableEq

/-- Floating-point formats. -/
inductive FloatWidth where
  | f32 | f64
  deriving Repr, Inhabited, DecidableEq

/-- Binary integer operations. -/
inductive IntOp where
  | add | sub | mul | addChecked | subChecked | mulChecked | div | rem
  | and | or | xor | shl | shr
  deriving Repr, Inhabited, DecidableEq

/-- Unary integer operations (`neg` wraps). -/
inductive IntUnOp where
  | not | neg
  deriving Repr, Inhabited, DecidableEq

/-- Comparisons (for floats: ordered, except `ne`, which is unordered-or-unequal). -/
inductive NumCmp where
  | eq | ne | lt | le | gt | ge
  deriving Repr, Inhabited, DecidableEq

/-- Binary floating-point operations. -/
inductive FloatOp where
  | add | sub | mul | div | min | max
  deriving Repr, Inhabited, DecidableEq

/-- Unary floating-point operations. -/
inductive FloatUnOp where
  | neg | abs | sqrt
  deriving Repr, Inhabited, DecidableEq

/-- A scalar stored in a byte buffer (little endian). -/
inductive MemScalar where
  | int (w : IntWidth)
  | float (w : FloatWidth)
  deriving Repr, Inhabited, DecidableEq

namespace IntWidth

def bits : IntWidth → Nat
  | u8 => 8 | u16 => 16 | u32 => 32 | u64 => 64 | i32 => 32 | i64 => 64
  | u128 => 128 | i8 => 8 | i16 => 16 | i128 => 128

def signed : IntWidth → Bool
  | i8 | i16 | i32 | i64 | i128 => true
  | _ => false

def name : IntWidth → String
  | u8 => "u8" | u16 => "u16" | u32 => "u32" | u64 => "u64" | i32 => "i32" | i64 => "i64"
  | u128 => "u128" | i8 => "i8" | i16 => "i16" | i128 => "i128"

def modulus (w : IntWidth) : Nat := 2 ^ w.bits

/-- Integer meaning of a bit pattern. -/
def toInt (w : IntWidth) (n : Nat) : Int :=
  if w.signed && decide (2 ^ (w.bits - 1) ≤ n) then (n : Int) - (w.modulus : Int) else n

def minInt (w : IntWidth) : Int := if w.signed then -((2 ^ (w.bits - 1) : Nat) : Int) else 0
def maxInt (w : IntWidth) : Int :=
  if w.signed then ((2 ^ (w.bits - 1) : Nat) : Int) - 1 else (w.modulus : Int) - 1

def inRange (w : IntWidth) (i : Int) : Bool := decide (w.minInt ≤ i) && decide (i ≤ w.maxInt)

/-- Reduce an integer modulo `2^bits` to a bit pattern. -/
def wrap (w : IntWidth) (i : Int) : Nat := (i % (w.modulus : Int)).toNat

theorem modulus_pos (w : IntWidth) : 0 < w.modulus := Nat.two_pow_pos _

/-- Wrapping always yields a bit pattern of the width. -/
theorem wrap_lt (w : IntWidth) (i : Int) : w.wrap i < w.modulus := by
  have hm : (0 : Int) < (w.modulus : Int) := by have := w.modulus_pos; omega
  have h1 := Int.emod_nonneg i (Int.ne_of_gt hm)
  have h2 := Int.emod_lt_of_pos i hm
  unfold wrap; omega

def checked (w : IntWidth) (what : String) (i : Int) : Except String Nat :=
  if w.inRange i then .ok (w.wrap i) else .error s!"{w.name} {what}"

/-- Binary operations on bit patterns. -/
def binop (w : IntWidth) : IntOp → Nat → Nat → Except String Nat
  | .add, a, b => .ok (w.wrap (w.toInt a + w.toInt b))
  | .sub, a, b => .ok (w.wrap (w.toInt a - w.toInt b))
  | .mul, a, b => .ok (w.wrap (w.toInt a * w.toInt b))
  | .addChecked, a, b => w.checked "overflow" (w.toInt a + w.toInt b)
  | .subChecked, a, b => w.checked "overflow" (w.toInt a - w.toInt b)
  | .mulChecked, a, b => w.checked "overflow" (w.toInt a * w.toInt b)
  | .div, a, b =>
    if w.toInt b = 0 then .error "division by zero"
    else if w.signed && decide (w.toInt a = w.minInt) && decide (w.toInt b = -1) then
      .error "signed division overflow"
    else .ok (w.wrap (Int.tdiv (w.toInt a) (w.toInt b)))
  | .rem, a, b =>
    if w.toInt b = 0 then .error "division by zero"
    else if w.signed && decide (w.toInt a = w.minInt) && decide (w.toInt b = -1) then
      .error "signed division overflow"
    else .ok (w.wrap (Int.tmod (w.toInt a) (w.toInt b)))
  | .and, a, b => .ok (w.wrap ((a &&& b : Nat) : Int))
  | .or, a, b => .ok (w.wrap ((a ||| b : Nat) : Int))
  | .xor, a, b => .ok (w.wrap ((a ^^^ b : Nat) : Int))
  | .shl, a, b =>
    if 0 ≤ w.toInt b ∧ w.toInt b < w.bits then .ok (w.wrap ((a <<< (w.toInt b).toNat : Nat) : Int))
    else .error "shift amount out of range"
  | .shr, a, b =>
    if 0 ≤ w.toInt b ∧ w.toInt b < w.bits then
      .ok (w.wrap (w.toInt a / ((2 ^ (w.toInt b).toNat : Nat) : Int)))
    else .error "shift amount out of range"

def unop (w : IntWidth) : IntUnOp → Nat → Nat
  | .not, a => w.wrap (-(w.toInt a) - 1)
  | .neg, a => w.wrap (-(w.toInt a))

def cmp (w : IntWidth) : NumCmp → Nat → Nat → Bool
  | .eq, a, b => decide (w.toInt a = w.toInt b)
  | .ne, a, b => !decide (w.toInt a = w.toInt b)
  | .lt, a, b => decide (w.toInt a < w.toInt b)
  | .le, a, b => decide (w.toInt a ≤ w.toInt b)
  | .gt, a, b => decide (w.toInt b < w.toInt a)
  | .ge, a, b => decide (w.toInt b ≤ w.toInt a)

/-- Width conversion: zext / sext / trunc / reinterpretation. -/
def conv (src dst : IntWidth) (a : Nat) : Nat := dst.wrap (src.toInt a)

/-- From the unbounded `int`: fails outside the width's range. -/
def ofIntChecked (w : IntWidth) (i : Int) : Except String Nat := w.checked "out of range" i

end IntWidth

/-! ## Unicode scalar values (WG-6416)

A `char` is a Unicode scalar value: a code point outside the surrogate range
`U+D800 .. U+DFFF` and not above `U+10FFFF`.  `charOfNat` is the checked conversion from a
`u32` bit pattern. -/

def charNotScalar : String := "char: not a Unicode scalar value"

def charOfNat (n : Nat) : Except String Char :=
  if h : n.isValidChar then .ok (Char.ofNatAux n h) else .error charNotScalar

/-- Valid code points convert, and the conversion is the identity on the code point. -/
theorem charOfNat_ok (c : Char) : charOfNat c.val.toNat = .ok c := by
  have h : c.val.toNat.isValidChar := c.valid
  unfold charOfNat
  simp only [h, ↓reduceDIte]
  congr 1

theorem charOfNat_val {n : Nat} {c : Char} (h : charOfNat n = .ok c) : c.val.toNat = n := by
  unfold charOfNat at h
  split at h
  · cases h; rfl
  · cases h

/-- A surrogate or a value above `U+10FFFF` is refused. -/
theorem charOfNat_error {n : Nat} (h : ¬ n.isValidChar) : charOfNat n = .error charNotScalar := by
  simp [charOfNat, h]

/-! ## IEEE-754 binary formats -/

/-- A binary interchange format: `eb` exponent bits, `mb` fraction bits. -/
structure FFmt where
  eb : Nat
  mb : Nat

namespace FFmt

def bias (f : FFmt) : Nat := 2 ^ (f.eb - 1) - 1
def expMax (f : FFmt) : Nat := 2 ^ f.eb - 1
def signBit (f : FFmt) : Nat := 2 ^ (f.eb + f.mb)
def quietBit (f : FFmt) : Nat := 2 ^ (f.mb - 1)
def hidden (f : FFmt) : Nat := 2 ^ f.mb
def emin (f : FFmt) : Int := 1 - (f.bias : Int)

/-- x86 default NaN: negative, quiet, zero payload. -/
def defaultNaN (f : FFmt) : Nat := f.signBit + f.expMax * f.hidden + f.quietBit

def sgn (f : FFmt) (s : Bool) : Nat := if s then f.signBit else 0
def mkInf (f : FFmt) (s : Bool) : Nat := f.sgn s + f.expMax * f.hidden
def mkZero (f : FFmt) (s : Bool) : Nat := f.sgn s

/-- Unpacked value: finite nonzero values are `(-1)^s * m * 2^e`. -/
inductive Cls where
  | nan
  | inf (s : Bool)
  | zero (s : Bool)
  | fin (s : Bool) (m : Nat) (e : Int)

def signOf (f : FFmt) (x : Nat) : Bool := decide ((x / f.signBit) % 2 = 1)
def bexp (f : FFmt) (x : Nat) : Nat := (x / f.hidden) % 2 ^ f.eb
def frac (f : FFmt) (x : Nat) : Nat := x % f.hidden

def classify (f : FFmt) (x : Nat) : Cls :=
  let s := f.signOf x
  let be := f.bexp x
  let fr := f.frac x
  if be = f.expMax then (if fr = 0 then .inf s else .nan)
  else if be = 0 then (if fr = 0 then .zero s else .fin s fr (f.emin - f.mb))
  else .fin s (fr + f.hidden) ((be : Int) - f.bias - f.mb)

def isNaN (f : FFmt) (x : Nat) : Bool := decide (f.bexp x = f.expMax) && decide (f.frac x ≠ 0)

/-- Set the quiet bit. -/
def quiet (f : FFmt) (x : Nat) : Nat := x ||| f.quietBit

/-- Round `(-1)^s * m * 2^e` (exactly) to the format, nearest-even. -/
def round (f : FFmt) (s : Bool) (m : Nat) (e : Int) : Nat :=
  if m = 0 then f.mkZero s else
  let n : Int := (Nat.log2 m : Int) + 1
  let top : Int := e + n - 1
  let q : Int := max (top - f.mb) (f.emin - f.mb)
  let sh : Int := q - e
  let M : Nat :=
    if sh ≤ 0 then m * 2 ^ (-sh).toNat
    else
      let k := sh.toNat
      let M0 := m / 2 ^ k
      let r := m % 2 ^ k
      let half := 2 ^ (k - 1)
      if r > half ∨ (r = half ∧ M0 % 2 = 1) then M0 + 1 else M0
  let (M, q) := if M = 2 ^ (f.mb + 1) then (f.hidden, q + 1) else (M, q)
  if M < f.hidden then f.sgn s + M
  else
    let be : Int := q + f.mb + f.bias
    if be ≥ (f.expMax : Int) then f.mkInf s
    else f.sgn s + be.toNat * f.hidden + (M - f.hidden)

/-- Exact sum of two finite nonzero values, rounded once. -/
def addFin (f : FFmt) (s : Bool) (m : Nat) (e : Int) (t : Bool) (n : Nat) (g : Int) : Nat :=
  let e0 := min e g
  let A : Int := ((m * 2 ^ (e - e0).toNat : Nat) : Int)
  let B : Int := ((n * 2 ^ (g - e0).toNat : Nat) : Int)
  let S := (if s then -A else A) + (if t then -B else B)
  if S = 0 then f.mkZero false else f.round (decide (S < 0)) S.natAbs e0

def add (f : FFmt) (x y : Nat) : Nat :=
  match f.classify x, f.classify y with
  | .nan, _ => f.quiet x
  | _, .nan => f.quiet y
  | .inf s, .inf t => if s = t then x else f.defaultNaN
  | .inf _, _ => x
  | _, .inf _ => y
  | .zero s, .zero t => f.mkZero (s && t)
  | .zero _, _ => y
  | _, .zero _ => x
  | .fin s m e, .fin t n g => f.addFin s m e t n g

def neg (f : FFmt) (x : Nat) : Nat := x ^^^ f.signBit
def abs (f : FFmt) (x : Nat) : Nat := x % f.signBit

def sub (f : FFmt) (x y : Nat) : Nat :=
  if f.isNaN x then f.quiet x else if f.isNaN y then f.quiet y else f.add x (f.neg y)

def mul (f : FFmt) (x y : Nat) : Nat :=
  match f.classify x, f.classify y with
  | .nan, _ => f.quiet x
  | _, .nan => f.quiet y
  | .inf _, .zero _ | .zero _, .inf _ => f.defaultNaN
  | .inf s, .inf t | .inf s, .fin t _ _ | .fin s _ _, .inf t => f.mkInf (s != t)
  | .zero s, .zero t | .zero s, .fin t _ _ | .fin s _ _, .zero t => f.mkZero (s != t)
  | .fin s m e, .fin t n g => f.round (s != t) (m * n) (e + g)

def div (f : FFmt) (x y : Nat) : Nat :=
  match f.classify x, f.classify y with
  | .nan, _ => f.quiet x
  | _, .nan => f.quiet y
  | .inf _, .inf _ | .zero _, .zero _ => f.defaultNaN
  | .inf s, .zero t | .inf s, .fin t _ _ | .fin s _ _, .zero t => f.mkInf (s != t)
  | .zero s, .inf t | .zero s, .fin t _ _ | .fin s _ _, .inf t => f.mkZero (s != t)
  | .fin s m e, .fin t n g =>
    let k := 2 * (f.mb + 1) + 3
    let num := m * 2 ^ k
    let qt := num / n
    let sticky := if num % n = 0 then 0 else 1
    f.round (s != t) (2 * qt + sticky) (e - g - k - 1)

def sqrt (f : FFmt) (x : Nat) : Nat :=
  match f.classify x with
  | .nan => f.quiet x
  | .zero _ => x
  | .inf s => if s then f.defaultNaN else x
  | .fin true _ _ => f.defaultNaN
  | .fin false m e =>
    let (m', e') := if e % 2 = 0 then (m, e) else (2 * m, e - 1)
    let k := f.mb + 4
    let big := m' * 4 ^ k
    let r := Nat.sqrt big
    let sticky := if r * r = big then 0 else 1
    f.round false (2 * r + sticky) (e' / 2 - k - 1)

/-- Fused multiply-add `x*y + z`, one rounding. -/
def fma (f : FFmt) (x y z : Nat) : Nat :=
  if f.isNaN x then f.quiet x else if f.isNaN y then f.quiet y else if f.isNaN z then f.quiet z else
  match f.classify x, f.classify y, f.classify z with
  | .inf _, .zero _, _ | .zero _, .inf _, _ => f.defaultNaN
  | .inf s, .inf t, .inf u | .inf s, .fin t _ _, .inf u | .fin s _ _, .inf t, .inf u =>
    if (s != t) = u then f.mkInf u else f.defaultNaN
  | .inf s, .inf t, _ | .inf s, .fin t _ _, _ | .fin s _ _, .inf t, _ => f.mkInf (s != t)
  | _, _, .inf _ => z
  | .zero s, .zero t, .zero u | .zero s, .fin t _ _, .zero u | .fin s _ _, .zero t, .zero u =>
    f.mkZero ((s != t) && u)
  | .zero _, _, _ | _, .zero _, _ => z
  | .fin s m e, .fin t n g, .zero _ => f.round (s != t) (m * n) (e + g)
  | .fin s m e, .fin t n g, .fin u c h => f.addFin (s != t) (m * n) (e + g) u c h
  | _, _, _ => f.defaultNaN

/-- Order key of a non-NaN value (`-0` and `+0` share key 0). -/
def key (f : FFmt) (x : Nat) : Int :=
  if f.signOf x then -((x % f.signBit : Nat) : Int) else ((x % f.signBit : Nat) : Int)

def cmp (f : FFmt) : NumCmp → Nat → Nat → Bool
  | .ne, x, y => f.isNaN x || f.isNaN y || !decide (f.key x = f.key y)
  | c, x, y =>
    if f.isNaN x || f.isNaN y then false else
    match c with
    | .eq => decide (f.key x = f.key y)
    | .lt => decide (f.key x < f.key y)
    | .le => decide (f.key x ≤ f.key y)
    | .gt => decide (f.key y < f.key x)
    | .ge => decide (f.key y ≤ f.key x)
    | .ne => false

def unordered (f : FFmt) (x y : Nat) : Bool := f.isNaN x || f.isNaN y

def min (f : FFmt) (x y : Nat) : Nat := if f.cmp .lt x y then x else y
def max (f : FFmt) (x y : Nat) : Nat := if f.cmp .gt x y then x else y

/-- Round an integer to the format. -/
def ofInt (f : FFmt) (i : Int) : Nat :=
  if i = 0 then f.mkZero false else f.round (decide (i < 0)) i.natAbs 0

/-- Truncate toward zero; fails on NaN and infinities. -/
def toIntTrunc (f : FFmt) (x : Nat) : Except String Int :=
  match f.classify x with
  | .nan => .error "float to int: NaN"
  | .inf _ => .error "float to int: infinity"
  | .zero _ => .ok 0
  | .fin s m e =>
    let v : Nat := if 0 ≤ e then m * 2 ^ e.toNat else m / 2 ^ (-e).toNat
    .ok (if s then -(v : Int) else v)

/-- Truncate toward zero and saturate at the width's bounds; NaN gives 0. -/
def toIntSat (f : FFmt) (w : IntWidth) (x : Nat) : Nat :=
  match f.classify x with
  | .nan => 0
  | .inf s => w.wrap (if s then w.minInt else w.maxInt)
  | _ =>
    match f.toIntTrunc x with
    | .ok v => w.wrap (Max.max w.minInt (Min.min w.maxInt v))
    | .error _ => 0

def f32 : FFmt := ⟨8, 23⟩
def f64 : FFmt := ⟨11, 52⟩

/-- binary32 → binary64 (exact; NaNs keep sign and payload, quieted). -/
def ext (x : Nat) : Nat :=
  match f32.classify x with
  | .nan => f64.quiet (f64.sgn (f32.signOf x) + f64.expMax * f64.hidden + f32.frac x * 2 ^ 29)
  | .inf s => f64.mkInf s
  | .zero s => f64.mkZero s
  | .fin s m e => f64.round s m e

/-- binary64 → binary32 (rounded; NaNs keep sign and top payload bits, quieted). -/
def trunc (x : Nat) : Nat :=
  match f64.classify x with
  | .nan => f32.quiet (f32.sgn (f64.signOf x) + f32.expMax * f32.hidden + f64.frac x / 2 ^ 29)
  | .inf s => f32.mkInf s
  | .zero s => f32.mkZero s
  | .fin s m e => f32.round s m e

end FFmt

def FloatWidth.fmt : FloatWidth → FFmt
  | .f32 => FFmt.f32
  | .f64 => FFmt.f64

def FloatWidth.name : FloatWidth → String
  | .f32 => "f32"
  | .f64 => "f64"

def FloatWidth.binop (w : FloatWidth) : FloatOp → Nat → Nat → Nat
  | .add => w.fmt.add
  | .sub => w.fmt.sub
  | .mul => w.fmt.mul
  | .div => w.fmt.div
  | .min => w.fmt.min
  | .max => w.fmt.max

def FloatWidth.unop (w : FloatWidth) : FloatUnOp → Nat → Nat
  | .neg => w.fmt.neg
  | .abs => w.fmt.abs
  | .sqrt => w.fmt.sqrt

/-! ## Byte buffers (little endian) -/

def MemScalar.size : MemScalar → Nat
  | .int w => w.bits / 8
  | .float .f32 => 4
  | .float .f64 => 8

def MemScalar.name : MemScalar → String
  | .int w => w.name
  | .float w => w.name

/-- Little-endian natural number of a byte list. -/
def leRead : List UInt8 → Nat
  | [] => 0
  | b :: bs => b.toNat + 256 * leRead bs

/-- The `k` low bytes of `n`, little endian. -/
def leWrite : Nat → Nat → List UInt8
  | 0, _ => []
  | k + 1, n => (n % 256).toUInt8 :: leWrite k (n / 256)

def bytesOob : String := "bytes: out of bounds"

def bytesRead (buf : List UInt8) (off : Int) (k : Nat) : Except String Nat :=
  if 0 ≤ off ∧ off.toNat + k ≤ buf.length then .ok (leRead ((buf.drop off.toNat).take k))
  else .error bytesOob

def bytesWrite (buf : List UInt8) (off : Int) (k : Nat) (v : Nat) : Except String (List UInt8) :=
  if 0 ≤ off ∧ off.toNat + k ≤ buf.length then
    .ok (buf.take off.toNat ++ leWrite k v ++ buf.drop (off.toNat + k))
  else .error bytesOob

def bytesSlice (buf : List UInt8) (off len : Int) : Except String (List UInt8) :=
  if 0 ≤ off ∧ 0 ≤ len ∧ off.toNat + len.toNat ≤ buf.length then
    .ok ((buf.drop off.toNat).take len.toNat)
  else .error bytesOob

def bytesMake (len : Int) (fill : UInt8) : Except String (List UInt8) :=
  if 0 ≤ len then .ok (List.replicate len.toNat fill) else .error "bytes: negative length"

/-! ## Byte buffers as `ByteArray` (WG-6253)

The functions above on `List UInt8` are the *specification*.  The kernel stores a
buffer as a `ByteArray` and computes with the functions below: reading, writing
and the length are `O(1)` per byte, and `ByteArray.set` updates the buffer in
place when it is not shared (Lean's reference-counted runtime).  Their *values*
are those of the specification (`bytesReadBA_spec`, `bytesWriteBA_spec`,
`bytesSliceBA_spec`, `bytesMakeBA_spec`), so the semantics did not change. -/

instance : Repr ByteArray := ⟨fun b _ => Std.Format.text ("ByteArray " ++ reprStr b.data.toList)⟩

/-- The bytes of a buffer, in order. -/
abbrev _root_.ByteArray.bytes (b : ByteArray) : List UInt8 := b.data.toList

/-- The buffer holding a list of bytes. -/
def _root_.ByteArray.ofBytes (l : List UInt8) : ByteArray := ⟨l.toArray⟩

@[simp] theorem _root_.ByteArray.bytes_ofBytes (l : List UInt8) : (ByteArray.ofBytes l).bytes = l := by
  simp [ByteArray.ofBytes, ByteArray.bytes]

@[simp] theorem _root_.ByteArray.ofBytes_bytes (b : ByteArray) : ByteArray.ofBytes b.bytes = b := by
  cases b; simp [ByteArray.ofBytes, ByteArray.bytes]

theorem _root_.ByteArray.bytes_inj {a b : ByteArray} (h : a.bytes = b.bytes) : a = b := by
  rw [← ByteArray.ofBytes_bytes a, h, ByteArray.ofBytes_bytes]

theorem _root_.ByteArray.size_eq_length (b : ByteArray) : b.size = b.bytes.length := by
  show b.data.size = b.data.toList.length; simp

theorem _root_.ByteArray.size_set' (b : ByteArray) (o : Nat) (x : UInt8) (h : o < b.size) :
    (b.set o x h).size = b.size := by
  show (b.set o x h).data.size = b.data.size
  simp [ByteArray.data_set]

/-- Byte `o` of `b`, `0` past the end. -/
def _root_.ByteArray.byteAt (b : ByteArray) (o : Nat) : UInt8 :=
  if h : o < b.size then b.get o h else 0

/-- Little-endian natural number of the `k` bytes of `b` from offset `o`. -/
def leReadAt (b : ByteArray) : Nat → Nat → Nat
  | _, 0 => 0
  | o, k + 1 => (b.byteAt o).toNat + 256 * leReadAt b (o + 1) k

/-- Write the `k` low bytes of `n` (little endian) at offset `o`, in place when `b`
is not shared. -/
def leWriteAt : ByteArray → Nat → Nat → Nat → ByteArray
  | b, _, 0, _ => b
  | b, o, k + 1, n =>
    let b' := if h : o < b.size then b.set o (n % 256).toUInt8 h else b
    leWriteAt b' (o + 1) k (n / 256)

def bytesReadBA (buf : ByteArray) (off : Int) (k : Nat) : Except String Nat :=
  if 0 ≤ off ∧ off.toNat + k ≤ buf.size then .ok (leReadAt buf off.toNat k)
  else .error bytesOob

def bytesWriteBA (buf : ByteArray) (off : Int) (k : Nat) (v : Nat) : Except String ByteArray :=
  if 0 ≤ off ∧ off.toNat + k ≤ buf.size then .ok (leWriteAt buf off.toNat k v)
  else .error bytesOob

def bytesSliceBA (buf : ByteArray) (off len : Int) : Except String ByteArray :=
  if 0 ≤ off ∧ 0 ≤ len ∧ off.toNat + len.toNat ≤ buf.size then
    .ok (buf.extract off.toNat (off.toNat + len.toNat))
  else .error bytesOob

def bytesMakeBA (len : Int) (fill : UInt8) : Except String ByteArray :=
  if 0 ≤ len then .ok ⟨Array.replicate len.toNat fill⟩ else .error "bytes: negative length"

/-! ### The `ByteArray` functions compute the specification -/

theorem _root_.ByteArray.byteAt_eq (b : ByteArray) (o : Nat) : b.byteAt o = b.bytes.getD o 0 := by
  unfold ByteArray.byteAt
  split
  · next h =>
    have h' : o < b.bytes.length := by rw [← ByteArray.size_eq_length]; exact h
    simp [ByteArray.get, ByteArray.bytes, List.getD_eq_getElem?_getD, List.getElem?_eq_getElem h']
  · next h =>
    have h' : b.bytes.length ≤ o := by rw [← ByteArray.size_eq_length]; omega
    simp [List.getD_eq_getElem?_getD, List.getElem?_eq_none h']

theorem leRead_take_drop (l : List UInt8) : ∀ (o k : Nat),
    leRead ((l.drop o).take (k + 1)) = (l.getD o 0).toNat + 256 * leRead ((l.drop (o + 1)).take k) := by
  intro o k
  by_cases h : o < l.length
  · rw [List.drop_eq_getElem_cons h, List.take_succ_cons, leRead]
    simp [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem h]
  · have h' : l.length ≤ o := by omega
    simp [List.drop_eq_nil_of_le h', List.drop_eq_nil_of_le (Nat.le_succ_of_le h'),
      List.getD_eq_getElem?_getD, List.getElem?_eq_none h', leRead]

theorem leReadAt_spec (b : ByteArray) : ∀ (o k : Nat), leReadAt b o k = leRead ((b.bytes.drop o).take k)
  | o, 0 => by simp [leReadAt, leRead]
  | o, k + 1 => by
    rw [leReadAt, leReadAt_spec b (o + 1) k, leRead_take_drop, ByteArray.byteAt_eq]

theorem leWrite_length : ∀ (k n : Nat), (leWrite k n).length = k
  | 0, _ => rfl
  | k + 1, n => by simp [leWrite, leWrite_length k]

theorem leWriteAt_spec : ∀ (k : Nat) (b : ByteArray) (o n : Nat), o + k ≤ b.size →
    (leWriteAt b o k n).bytes = b.bytes.take o ++ leWrite k n ++ b.bytes.drop (o + k)
  | 0, b, o, n, _ => by simp [leWriteAt, leWrite]
  | k + 1, b, o, n, h => by
    have ho : o < b.size := by omega
    simp only [leWriteAt, ho, ↓reduceDIte]
    have hs := ByteArray.size_set' b o (n % 256).toUInt8 ho
    rw [leWriteAt_spec k _ (o + 1) (n / 256) (by omega)]
    have hl : o < b.bytes.length := by rw [← ByteArray.size_eq_length]; exact ho
    have hset : (b.set o (n % 256).toUInt8 ho).bytes = b.bytes.set o (n % 256).toUInt8 := by
      simp [ByteArray.bytes, ByteArray.data_set, Array.toList_set]
    rw [hset, List.set_eq_take_append_cons_drop]; simp only [hl, ↓reduceIte]
    have hlen : (List.take o b.bytes).length = o := List.length_take_of_le (by omega)
    have h1 : List.take (o + 1) (List.take o b.bytes ++ (n % 256).toUInt8 :: List.drop (o + 1) b.bytes)
        = List.take o b.bytes ++ [(n % 256).toUInt8] := by
      rw [List.take_append, List.take_of_length_le (by rw [hlen]; omega), hlen,
        show o + 1 - o = 1 by omega]
      simp
    have h2 : List.drop (o + 1 + k) (List.take o b.bytes ++ (n % 256).toUInt8 :: List.drop (o + 1) b.bytes)
        = List.drop (o + (k + 1)) b.bytes := by
      have hle : (List.take o b.bytes).length ≤ o + 1 + k := by rw [hlen]; omega
      rw [List.drop_append, List.drop_eq_nil_of_le hle, hlen, List.nil_append,
        show o + 1 + k - o = k + 1 by omega, List.drop_succ_cons, List.drop_drop]
      congr 1; omega
    rw [h1, h2]
    simp [leWrite]

theorem leWriteAt_size : ∀ (k : Nat) (b : ByteArray) (o n : Nat), (leWriteAt b o k n).size = b.size
  | 0, b, o, n => rfl
  | k + 1, b, o, n => by
    simp only [leWriteAt]
    rw [leWriteAt_size k]
    split
    · exact ByteArray.size_set' _ _ _ _
    · rfl

/-- **Reading** a `ByteArray` computes the list specification. -/
theorem bytesReadBA_spec (b : ByteArray) (off : Int) (k : Nat) :
    bytesReadBA b off k = bytesRead b.bytes off k := by
  simp [bytesReadBA, bytesRead, leReadAt_spec]

/-- **Writing** a `ByteArray` (in place when unshared) computes the list specification. -/
theorem bytesWriteBA_spec (b : ByteArray) (off : Int) (k v : Nat) :
    (bytesWriteBA b off k v).map ByteArray.bytes = bytesWrite b.bytes off k v := by
  unfold bytesWriteBA bytesWrite
  rw [← ByteArray.size_eq_length]
  split
  · next h => simp [Except.map, leWriteAt_spec k b off.toNat v h.2]
  · rfl

theorem bytesSliceBA_spec (b : ByteArray) (off len : Int) :
    (bytesSliceBA b off len).map ByteArray.bytes = bytesSlice b.bytes off len := by
  unfold bytesSliceBA bytesSlice
  rw [← ByteArray.size_eq_length]
  split
  · simp [Except.map, ByteArray.bytes, ByteArray.data_extract, Array.toList_extract, List.extract]
  · rfl

theorem bytesMakeBA_spec (len : Int) (fill : UInt8) :
    (bytesMakeBA len fill).map ByteArray.bytes = bytesMake len fill := by
  unfold bytesMakeBA bytesMake
  split
  · simp [Except.map, ByteArray.bytes]
  · rfl

theorem _root_.ByteArray.bytes_append (a b : ByteArray) : (a ++ b).bytes = a.bytes ++ b.bytes := by
  simp [ByteArray.bytes, ByteArray.data_append]

end Noema
