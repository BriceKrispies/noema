import Codegen.Rust
/-!
# The corpus the Rust target runs (WG-6501)

A module of the code model (`Codegen.Code`) and, for each of its functions, the observation computed here by
an independent reference: the meaning that `Codegen.Code` states for each operator, written once more over
`Int`, `Float` and `Float32` (never over the Rust operators), and hand-written mirrors of the structural
programs.  The module has one entry, `entry(inp: array(u64)) -> array(u64)`; the driver (`driver`) reads the
operands `inputText` from standard input as hexadecimal words, calls it and prints every result word as a line
of hexadecimal.  The operands arrive at run time, so the Rust compiler cannot fold a sweep away.

* **Sweeps** (`sweepItems`): for every integer type (8 to 64 bits, signed and unsigned, and 128 bits), every
  binary operator, comparison and `bnot` over every pair of the operand pool; the conversion of every integer
  type to every other, to `f32` and `f64`, and back by `sat`; float arithmetic, comparison (including `ord` and
  `uno`), `sqrt`, `f32` and `f64` conversions and bit casts, over a pool with signed zeros, infinities, NaNs,
  subnormals and the saturation boundaries.  NaN results are replaced by one NaN before they are observed (the
  payload of a NaN produced by arithmetic is not specified).
* **Programs** (`programItems`): labelled blocks with goto, branch and switch (the dispatch loop); nested
  structured loops with labelled break and continue, a structured switch and `select`; recursion and function
  values; records, nested and zero-valued; sums (a list, a binary search tree, a sum holding a record, a sum
  holding an array); arrays (build, read, copy on update, update in place, array of arrays).
* **Traps** (`trapModules`): an out-of-range array index, a `trap` statement and `unreachable`: no output, exit
  code 101.
-/
open Codegen

namespace NoemaTests.RustCorpus

/-! ## 1. Helpers -/

def u8 : Ty := .uint 8
def u32 : Ty := .uint 32
def u64 : Ty := .uint 64
def s64 : Ty := .sint 64
def f32 : Ty := .float 32
def f64 : Ty := .float 64
def arrU64 : Ty := .array u64

def v (x : String) : Ex := .var x
def k (t : Ty) (n : Nat) : Ex := .int t n
def k64 (n : Nat) : Ex := .int u64 n
def add64 (a b : Ex) : Ex := .bin .add u64 a b
def mul64 (a b : Ex) : Ex := .bin .mul u64 a b
def sub64 (a b : Ex) : Ex := .bin .sub u64 a b
def cmp64 (op : CmpOp) (a b : Ex) : Ex := .cmp op u64 a b
def inc (x : String) : St := .set x (add64 (v x) (k64 1))
def push (e : Ex) : St := .set "out" (.arrPush u64 (v "out") e)

def hex (n : Nat) : String := String.ofList (Nat.toDigits 16 n)

def twoPow64 : Int := 18446744073709551616

/-- The word a result of type `u64` prints as. -/
def word (x : Int) : String := hex (x % twoPow64).toNat

structure Item where
  /-- the function this item adds (its name) -/
  name : String
  fn : Func
  /-- functions `fn` calls -/
  helpers : List Func := []
  /-- what it appends to the output, in order -/
  lines : List String

def blk (l : String) (b : List St) : Block := .mk l b

/-! ## 2. The operand pool -/

/-- 64-bit patterns: integer boundaries and values, double and single float patterns (signed zeros, one and
three, the infinities, NaNs with payloads, the smallest subnormal, the largest finite value, fractions and the
saturation boundaries 2^31, 2^32, 2^63, 2^64 of both widths). -/
def pool : List Nat :=
  [0, 1, 2, 3, 7, 8, 0x7f, 0x80, 0xff, 0x100, 0x7fff, 0x8000, 0xffff, 0x10000, 0x7fffffff, 0x80000000, 0xffffffff,
   0x100000000, 0x7fffffffffffffff, 0x8000000000000000, 0xfffffffffffffffe, 0xffffffffffffffff, 0x123456789abcdef0,
   0x3ff0000000000000, 0x4008000000000000, 0xbff0000000000000, 0x7ff0000000000000, 0xfff0000000000000,
   0x7ff8000000000001, 0xfff8000000000002, 0x7fefffffffffffff, 0x3fe0000000000000, 0xbfe0000000000000,
   0x4059000000000000, 0xc0c3880000000000, 0x41e0000000000000, 0x43e0000000000000, 0x43f0000000000000,
   0x3f800000, 0xbf800000, 0x40400000, 0x7f800000, 0xff800000, 0x7fc00001, 0xffc00002, 0x7f7fffff, 0x3f000000,
   0x42c80000, 0xcf000000, 0x4f000000, 0x5f000000, 0x5f800000]

def inputText : String := " ".intercalate (pool.map hex)

/-! ## 3. Integer types and their reference arithmetic -/

structure IT where
  bits : Nat
  signed : Bool

def IT.ty (t : IT) : Ty := if t.signed then .sint t.bits else .uint t.bits
def IT.name (t : IT) : String := (if t.signed then "i" else "u") ++ toString t.bits
def IT.modulus (t : IT) : Int := (2 : Int) ^ t.bits
def IT.lo (t : IT) : Int := if t.signed then -((2 : Int) ^ (t.bits - 1)) else 0
def IT.hi (t : IT) : Int := if t.signed then (2 : Int) ^ (t.bits - 1) - 1 else t.modulus - 1
/-- The value of an integer, wrapped into the type's range. -/
def IT.norm (t : IT) (x : Int) : Int :=
  let m := x % t.modulus
  if t.signed && m > t.hi then m - t.modulus else m
def IT.pat (t : IT) (x : Int) : Nat := (x % t.modulus).toNat
def IT.minusOne (t : IT) : Nat := (t.modulus - 1).toNat

def ints : List IT :=
  [⟨8, false⟩, ⟨16, false⟩, ⟨32, false⟩, ⟨64, false⟩, ⟨8, true⟩, ⟨16, true⟩, ⟨32, true⟩, ⟨64, true⟩]
def ints128 : List IT := [⟨128, false⟩, ⟨128, true⟩]

/-- The operand the program reads: pool word `p` converted to `t` (`conv t u64`). -/
def IT.operand (t : IT) (p : Nat) : Int := t.norm (p : Int)

def binOps : List (String × BinOp) :=
  [("add", .add), ("sub", .sub), ("mul", .mul), ("div", .div), ("rem", .rem), ("and", .band), ("or", .bor),
   ("xor", .bxor), ("shl", .shl), ("shr", .shr)]

/-- Each operator's meaning over `Int`; `none` where the model never applies it (a zero divisor, `MIN / -1`, a
shift amount of at least the width). -/
def refBin (t : IT) (op : BinOp) (a b : Int) : Option Int :=
  match op with
  | .add => some (t.norm (a + b))
  | .sub => some (t.norm (a - b))
  | .mul => some (t.norm (a * b))
  | .div => if b == 0 || (t.signed && a == t.lo && b == -1) then none else some (t.norm (Int.tdiv a b))
  | .rem => if b == 0 || (t.signed && a == t.lo && b == -1) then none else some (t.norm (Int.tmod a b))
  | .band => some (t.norm ((Nat.land (t.pat a) (t.pat b) : Nat) : Int))
  | .bor => some (t.norm ((Nat.lor (t.pat a) (t.pat b) : Nat) : Int))
  | .bxor => some (t.norm ((Nat.xor (t.pat a) (t.pat b) : Nat) : Int))
  | .shl => if t.pat b < t.bits then some (t.norm (a * (2 : Int) ^ (t.pat b))) else none
  | .shr => if t.pat b < t.bits then some (t.norm (a >>> (t.pat b))) else none

/-- The condition under which the program applies the operator: the mirror of `refBin`'s `none`. -/
def guardOf (t : IT) (op : BinOp) : Option Ex :=
  let ty := t.ty
  let nz := Ex.cmp .ne ty (v "b") (k ty 0)
  match op with
  | .div | .rem =>
    if t.signed then
      some (.bin .band u8 nz (.bin .bxor u8
        (.bin .band u8 (.cmp .eq ty (v "a") (k ty (2 ^ (t.bits - 1)))) (.cmp .eq ty (v "b") (k ty t.minusOne)))
        (k u8 1)))
    else some nz
  | .shl | .shr =>
    let uty := Ty.uint t.bits
    some (.cmp .lt uty (.conv uty ty (v "b")) (k uty t.bits))
  | _ => none

def refCmp (op : CmpOp) (a b : Int) : Bool :=
  match op with
  | .eq => a == b | .ne => a != b | .lt => a < b | .le => a ≤ b | .gt => a > b | .ge => a ≥ b
  | .ord => true | .uno => false

def cmpOps : List (String × CmpOp) :=
  [("eq", .eq), ("ne", .ne), ("lt", .lt), ("le", .le), ("gt", .gt), ("ge", .ge)]

/-! ## 4. Function skeletons -/

/-- Two nested loops over the pool: `a` and `b` are the operands of the pair (`i`, `j`), the inner statements
run once per pair. -/
def pairFn (name : String) (aTy : Ty) (aOf bOf : Ex → Ex) (extra : List Var) (inner : List St) : Func :=
  .mk name name arrU64 [.mk "inp" arrU64, .mk "out" arrU64]
    ([.mk "n" u64, .mk "i" u64, .mk "j" u64, .mk "a" aTy, .mk "b" aTy] ++ extra) [] "entry"
    [blk "entry"
      [ .set "n" (.arrLen (v "inp")), .set "i" (k64 0),
        .loop "I"
          [ .ite (cmp64 .ge (v "i") (v "n")) [.brk "I"] [], .set "j" (k64 0),
            .loop "J"
              ([ .ite (cmp64 .ge (v "j") (v "n")) [.brk "J"] [],
                 .set "a" (aOf (.arrGet u64 (v "inp") (v "i"))),
                 .set "b" (bOf (.arrGet u64 (v "inp") (v "j"))) ] ++ inner ++ [inc "j"]),
            inc "i" ],
        .ret (v "out") ]]

/-- One loop over the pool: `a` is word `i` converted by `aOf`. -/
def oneFn (name : String) (aTy : Ty) (aOf : Ex → Ex) (extra : List Var) (inner : List St) : Func :=
  .mk name name arrU64 [.mk "inp" arrU64, .mk "out" arrU64]
    ([.mk "n" u64, .mk "i" u64, .mk "a" aTy] ++ extra) [] "entry"
    [blk "entry"
      [ .set "n" (.arrLen (v "inp")), .set "i" (k64 0),
        .loop "I"
          ([ .ite (cmp64 .ge (v "i") (v "n")) [.brk "I"] [],
             .set "a" (aOf (.arrGet u64 (v "inp") (v "i"))) ] ++ inner ++ [inc "i"]),
        .ret (v "out") ]]

def poolPairs {α : Type} (f : Nat → Nat → List α) : List α :=
  (pool.map fun p => pool.map fun q => f p q).flatten.flatten

/-! ## 5. Integer sweeps -/

/-- The words an integer result prints as: one, or the low and high halves of a 128-bit result. -/
def resultWords (t : IT) (r : Int) : List String :=
  if t.bits == 128 then
    [hex (t.pat r % 18446744073709551616), hex (t.pat r / 18446744073709551616)]
  else [word r]

def pushResult (t : IT) (r : Ex) : List St :=
  if t.bits == 128 then
    [push (.conv u64 t.ty r), push (.conv u64 t.ty (.bin .shr t.ty r (k t.ty 64)))]
  else [push (.conv u64 t.ty r)]

def intBinItem (t : IT) (opName : String) (op : BinOp) : Item :=
  let name := s!"sw_{opName}_{t.name}"
  let body : List St := pushResult t (v "r")
  let inner : List St :=
    match guardOf t op with
    | none => .set "r" (.bin op t.ty (v "a") (v "b")) :: body
    | some g => [.ite g (.set "r" (.bin op t.ty (v "a") (v "b")) :: body) []]
  { name := name,
    fn := pairFn name t.ty (fun e => .conv t.ty u64 e) (fun e => .conv t.ty u64 e) [.mk "r" t.ty] inner,
    lines := poolPairs fun p q =>
      match refBin t op (t.operand p) (t.operand q) with
      | none => []
      | some r => resultWords t r }

def intCmpItem (t : IT) (opName : String) (op : CmpOp) : Item :=
  let name := s!"sw_{opName}_{t.name}"
  { name := name,
    fn := pairFn name t.ty (fun e => .conv t.ty u64 e) (fun e => .conv t.ty u64 e) []
      [push (.conv u64 u8 (.cmp op t.ty (v "a") (v "b")))],
    lines := poolPairs fun p q => [if refCmp op (t.operand p) (t.operand q) then "1" else "0"] }

def intNotItem (t : IT) : Item :=
  let name := s!"sw_not_{t.name}"
  { name := name,
    fn := oneFn name t.ty (fun e => .conv t.ty u64 e) [.mk "r" t.ty]
      (.set "r" (.bnot t.ty (v "a")) :: pushResult t (v "r")),
    lines := pool.flatMap fun p => resultWords t (t.norm (-(t.operand p) - 1)) }

def intItems (t : IT) : List Item :=
  (binOps.map fun (n, op) => intBinItem t n op) ++ (if t.bits == 128 then [] else
    (cmpOps.map fun (n, op) => intCmpItem t n op) ++ [intNotItem t])

/-- The conversion of a word, as an integer of type `s`, to every other integer type. -/
def convItem (s : IT) : Item :=
  let name := s!"sw_conv_{s.name}"
  let outs := ints ++ ints128
  { name := name,
    fn := oneFn name s.ty (fun e => .conv s.ty u64 e) []
      (outs.flatMap fun t => pushResult t (.conv t.ty s.ty (v "a"))),
    lines := pool.flatMap fun p => outs.flatMap fun t => resultWords t (t.norm (s.operand p)) }

/-! ## 6. Float sweeps -/

/-- What a sweep needs of a float width: its operations, over a Lean value. -/
structure FRef (α : Type) where
  bits : Nat
  ofPat : Nat → α
  toPat : α → Nat
  add : α → α → α
  sub : α → α → α
  mul : α → α → α
  div : α → α → α
  sqrt : α → α
  eq : α → α → Bool
  lt : α → α → Bool
  le : α → α → Bool
  isNaN : α → Bool
  /-- the pattern a NaN result is replaced by -/
  qnan : Nat

def f64Ref : FRef Float :=
  { bits := 64, ofPat := fun p => Float.ofBits p.toUInt64, toPat := fun x => x.toBits.toNat,
    add := (· + ·), sub := (· - ·), mul := (· * ·), div := (· / ·), sqrt := Float.sqrt,
    eq := fun a b => a == b, lt := fun a b => decide (a < b), le := fun a b => decide (a ≤ b),
    isNaN := Float.isNaN, qnan := 0x7ff8000000000000 }

def f32Ref : FRef Float32 :=
  { bits := 32, ofPat := fun p => Float32.ofBits p.toUInt32, toPat := fun x => x.toBits.toNat,
    add := (· + ·), sub := (· - ·), mul := (· * ·), div := (· / ·), sqrt := Float32.sqrt,
    eq := fun a b => a == b, lt := fun a b => decide (a < b), le := fun a b => decide (a ≤ b),
    isNaN := Float32.isNaN, qnan := 0x7fc00000 }

def FRef.canon {α : Type} (f : FRef α) (x : α) : Nat := if f.isNaN x then f.qnan else f.toPat x

def FRef.ty {α : Type} (f : FRef α) : Ty := .float f.bits

/-- The float operand: the pool word's low `bits` bits as a float. -/
def FRef.operand {α : Type} (f : FRef α) (e : Ex) : Ex :=
  if f.bits == 64 then .bitcast f64 u64 e else .bitcast f32 u32 (.conv u32 u64 e)

/-- A float result `r` (a local) as a word, a NaN replaced by the canonical one. -/
def FRef.canonExpr {α : Type} (f : FRef α) : Ex :=
  if f.bits == 64 then .select (.cmp .uno f64 (v "r") (v "r")) (k u64 0x7ff8000000000000) (.bitcast u64 f64 (v "r"))
  else .conv u64 u32 (.select (.cmp .uno f32 (v "r") (v "r")) (k u32 0x7fc00000) (.bitcast u32 f32 (v "r")))

def FRef.plainExpr {α : Type} (f : FRef α) (e : Ex) : Ex :=
  if f.bits == 64 then .bitcast u64 f64 e else .conv u64 u32 (.bitcast u32 f32 e)

def floatBinOps {α : Type} (f : FRef α) : List (String × BinOp × (α → α → α)) :=
  [("add", .add, f.add), ("sub", .sub, f.sub), ("mul", .mul, f.mul), ("div", .div, f.div)]

def floatBinItem {α : Type} (f : FRef α) (n : String) (op : BinOp) (fn : α → α → α) : Item :=
  let name := s!"sw_{n}_f{f.bits}"
  { name := name,
    fn := pairFn name f.ty f.operand f.operand [.mk "r" f.ty]
      [.set "r" (.bin op f.ty (v "a") (v "b")), push f.canonExpr],
    lines := poolPairs fun p q => [hex (f.canon (fn (f.ofPat p) (f.ofPat q)))] }

def refFCmp {α : Type} (f : FRef α) (op : CmpOp) (a b : α) : Bool :=
  match op with
  | .eq => f.eq a b
  | .ne => !(f.eq a b)
  | .lt => f.lt a b
  | .le => f.le a b
  | .gt => f.lt b a
  | .ge => f.le b a
  | .ord => !(f.isNaN a) && !(f.isNaN b)
  | .uno => f.isNaN a || f.isNaN b

def floatCmpItem {α : Type} (f : FRef α) (n : String) (op : CmpOp) : Item :=
  let name := s!"sw_{n}_f{f.bits}"
  { name := name,
    fn := pairFn name f.ty f.operand f.operand [] [push (.conv u64 u8 (.cmp op f.ty (v "a") (v "b")))],
    lines := poolPairs fun p q => [if refFCmp f op (f.ofPat p) (f.ofPat q) then "1" else "0"] }

def allCmpOps : List (String × CmpOp) := cmpOps ++ [("ord", .ord), ("uno", .uno)]

def floatSqrtItem {α : Type} (f : FRef α) : Item :=
  let name := s!"sw_sqrt_f{f.bits}"
  { name := name,
    fn := oneFn name f.ty f.operand [.mk "r" f.ty] [.set "r" (.sqrt f.ty (v "a")), push f.canonExpr],
    lines := pool.map fun p => hex (f.canon (f.sqrt (f.ofPat p))) }

/-- The saturating conversion of a float to an integer type, over `Int` (truncate toward zero, clamp, NaN to 0). -/
def refSat (t : IT) (x : Float) : Int :=
  if x.isNaN then 0
  else
    let m : Int := Int.ofNat (Float.abs x).toUInt64.toNat
    let i : Int := if x < 0.0 then -m else m
    max t.lo (min t.hi i)

def satItem {α : Type} (f : FRef α) (toD : α → Float) : Item :=
  let name := s!"sw_sat_f{f.bits}"
  { name := name,
    fn := oneFn name f.ty f.operand []
      (ints.flatMap fun t => pushResult t (.sat t.ty f.ty (v "a"))),
    lines := pool.flatMap fun p => ints.flatMap fun t => resultWords t (refSat t (toD (f.ofPat p))) }

/-- `from` any integer to a float: rounded to nearest even, one rounding. -/
def intToF64 (s : IT) (x : Int) : Float :=
  if s.signed then (Int64.ofInt x).toFloat else (UInt64.ofNat x.toNat).toFloat

def intToF32 (s : IT) (x : Int) : Float32 :=
  if s.signed then (Int64.ofInt x).toFloat32 else (UInt64.ofNat x.toNat).toFloat32

def toFloatItem (s : IT) : Item :=
  let name := s!"sw_tofloat_{s.name}"
  { name := name,
    fn := oneFn name s.ty (fun e => .conv s.ty u64 e) []
      [push (f64Ref.plainExpr (.conv f64 s.ty (v "a"))), push (f32Ref.plainExpr (.conv f32 s.ty (v "a")))],
    lines := pool.flatMap fun p =>
      [hex (f64Ref.toPat (intToF64 s (s.operand p))), hex (f32Ref.toPat (intToF32 s (s.operand p)))] }

def floatConvItem : Item :=
  let name := "sw_floatconv"
  { name := name,
    fn := oneFn name f64 f64Ref.operand [.mk "r" f32, .mk "q" f64, .mk "c" f32, .mk "d" f64]
      [ .set "r" (.conv f32 f64 (v "a")), .set "q" (.conv f64 f32 (v "r")),
        .set "c" (f32Ref.operand (.bitcast u64 f64 (v "a"))), .set "d" (.conv f64 f32 (v "c")),
        push (.conv u64 u32 (.select (.cmp .uno f32 (v "r") (v "r")) (k u32 0x7fc00000) (.bitcast u32 f32 (v "r")))),
        push (.select (.cmp .uno f64 (v "d") (v "d")) (k u64 0x7ff8000000000000) (.bitcast u64 f64 (v "d"))) ],
    lines := pool.flatMap fun p =>
      let a := f64Ref.ofPat p
      let r := a.toFloat32
      let c := f32Ref.ofPat p
      [hex (f32Ref.canon r), hex (f64Ref.canon c.toFloat)] }

/-- Bit casts of every pool word through floats and integers keep the bits (including a NaN's payload). -/
def bitcastItem : Item :=
  let name := "sw_bitcast"
  { name := name,
    fn := oneFn name u64 (fun e => e) []
      [ push (.bitcast u64 f64 (.bitcast f64 u64 (v "a"))),
        push (.conv u64 u32 (.bitcast u32 f32 (.bitcast f32 u32 (.conv u32 u64 (v "a"))))),
        push (.conv u64 s64 (.bitcast s64 u64 (v "a"))),
        push (.conv u64 (.sint 32) (.bitcast (.sint 32) f32 (.bitcast f32 (.sint 32) (.conv (.sint 32) u64 (v "a"))))) ],
    lines := pool.flatMap fun p => [hex p, hex (p % 4294967296), hex p, word ((IT.mk 32 true).norm p)] }

/-- Float literals (`floatBits`) keep their patterns. -/
def literalItem : Item :=
  let pats64 : List Nat := [0, 0x8000000000000000, 0x3ff0000000000000, 0x7ff0000000000000, 0x7ff8000000000001, 1]
  let pats32 : List Nat := [0, 0x80000000, 0x3f800000, 0x7f800000, 0x7fc00001, 1]
  let name := "sw_literal"
  { name := name,
    fn := .mk name name arrU64 [.mk "inp" arrU64, .mk "out" arrU64] [] [] "entry"
      [blk "entry"
        ((pats64.map fun p => push (.bitcast u64 f64 (.floatBits 64 p))) ++
         (pats32.map fun p => push (.conv u64 u32 (.bitcast u32 f32 (.floatBits 32 p)))) ++ [.ret (v "out")])],
    lines := (pats64.map hex) ++ (pats32.map hex) }

def sweepItems : List Item :=
  (ints.flatMap intItems) ++ (ints128.flatMap intItems) ++ ints.map convItem ++ ints.map toFloatItem ++
  [convItem ⟨128, false⟩, convItem ⟨128, true⟩] ++
  (floatBinOps f64Ref).map (fun (n, op, fn) => floatBinItem f64Ref n op fn) ++
  (floatBinOps f32Ref).map (fun (n, op, fn) => floatBinItem f32Ref n op fn) ++
  allCmpOps.map (fun (n, op) => floatCmpItem f64Ref n op) ++ allCmpOps.map (fun (n, op) => floatCmpItem f32Ref n op) ++
  [floatSqrtItem f64Ref, floatSqrtItem f32Ref, satItem f64Ref id, satItem f32Ref Float32.toFloat, floatConvItem,
   bitcastItem, literalItem]

/-! ## 7. Programs -/

/-- Mirror of `collatz`: the number of steps from `n` to 1. -/
def collatzRef (n : Nat) : Nat := Id.run do
  let mut x := n
  let mut steps := 0
  for _ in [0:100000] do
    if x == 1 then break
    if x % 2 == 1 then x := (3 * x + 1) % 18446744073709551616 else x := x / 2
    steps := steps + 1
  return steps

def sw4Ref (x : Nat) : Nat :=
  (match x % 4 with
   | 0 => 100 + x
   | 1 => 200 + x
   | 2 => 300 + x
   | _ => 400 + x) % 18446744073709551616

def primesRef (limit : Nat) : Nat := (List.range limit).filter (fun i => i ≥ 2 && (List.range i).all fun j => j < 2 || i % j != 0) |>.length

def skipRef (n : Nat) : Nat := Id.run do
  let mut s := 0
  for i in [1:n+1] do
    if i % 3 != 0 then
      s := s + (match i % 4 with | 0 => 1 | 1 => 10 | 2 => 100 | _ => 1000)
  return s

/-- Control flow of labelled blocks (the dispatch loop) and of structured loops. -/
def controlItem : Item :=
  let collatz : Func := .mk "collatz" "collatz" u64 [.mk "n" u64] [.mk "steps" u64] [] "entry"
    [ blk "entry" [.set "steps" (k64 0), .goto "head"],
      blk "head" [.branch (cmp64 .eq (v "n") (k64 1)) "done" "step"],
      blk "step" [.branch (.bin .band u64 (v "n") (k64 1)) "odd" "even"],
      blk "even" [.set "n" (.bin .shr u64 (v "n") (k64 1)), inc "steps", .goto "head"],
      blk "odd" [.set "n" (add64 (mul64 (k64 3) (v "n")) (k64 1)), inc "steps", .goto "head"],
      blk "done" [.ret (v "steps")] ]
  let sw4 : Func := .mk "sw4" "sw4" u64 [.mk "x" u64] [] [] "entry"
    [ blk "entry" [.switch u64 (.bin .band u64 (v "x") (k64 3)) [.mk 0 "l0", .mk 1 "l1", .mk 2 "l2"] "l3"],
      blk "l0" [.ret (add64 (k64 100) (v "x"))], blk "l1" [.ret (add64 (k64 200) (v "x"))],
      blk "l2" [.ret (add64 (k64 300) (v "x"))], blk "l3" [.ret (add64 (k64 400) (v "x"))] ]
  let primes : Func := .mk "primes" "primes" u64 [.mk "limit" u64] [.mk "c" u64, .mk "i" u64, .mk "j" u64, .mk "ok" u64] [] "entry"
    [blk "entry"
      [ .set "c" (k64 0), .set "i" (k64 2),
        .loop "O"
          [ .ite (cmp64 .ge (v "i") (v "limit")) [.brk "O"] [], .set "j" (k64 2), .set "ok" (k64 1),
            .loop "P"
              [ .ite (cmp64 .gt (mul64 (v "j") (v "j")) (v "i")) [.brk "P"] [],
                .ite (cmp64 .eq (.bin .rem u64 (v "i") (v "j")) (k64 0)) [.set "ok" (k64 0), .brk "P"] [],
                inc "j" ],
            .ite (v "ok") [inc "c"] [], inc "i" ],
        .ret (v "c") ]]
  let skip : Func := .mk "skip" "skip" u64 [.mk "n" u64] [.mk "i" u64, .mk "s" u64] [] "entry"
    [blk "entry"
      [ .set "i" (k64 0), .set "s" (k64 0),
        .loop "L"
          [ inc "i", .ite (cmp64 .gt (v "i") (v "n")) [.brk "L"] [],
            .ite (cmp64 .eq (.bin .rem u64 (v "i") (k64 3)) (k64 0)) [.cont "L"] [],
            .sw u64 (.bin .rem u64 (v "i") (k64 4))
              [(0, [.set "s" (add64 (v "s") (k64 1))]), (1, [.set "s" (add64 (v "s") (k64 10))]),
               (2, [.set "s" (add64 (v "s") (k64 100))])]
              [.set "s" (add64 (v "s") (k64 1000))] ],
        .ret (v "s") ]]
  let absdiff : Func := .mk "absdiff" "absdiff" u64 [.mk "a" u64, .mk "b" u64] [] [] "entry"
    [blk "entry" [.ret (.select (cmp64 .lt (v "a") (v "b")) (sub64 (v "b") (v "a")) (sub64 (v "a") (v "b")))]]
  let body : Func := .mk "prog_control" "prog_control" arrU64 [.mk "inp" arrU64, .mk "out" arrU64]
    [.mk "n" u64, .mk "i" u64, .mk "p" u64] [] "entry"
    [blk "entry"
      [ .set "n" (.arrLen (v "inp")), .set "i" (k64 0),
        .loop "I"
          [ .ite (cmp64 .ge (v "i") (v "n")) [.brk "I"] [],
            .set "p" (.arrGet u64 (v "inp") (v "i")),
            push (.call "collatz" [add64 (.bin .rem u64 (v "p") (k64 1000)) (k64 1)]),
            push (.call "sw4" [v "p"]),
            push (.call "primes" [.bin .rem u64 (v "p") (k64 200)]),
            push (.call "skip" [.bin .rem u64 (v "p") (k64 50)]),
            push (.call "absdiff" [v "p", k64 0x8000000000000000]),
            inc "i" ],
        .ret (v "out") ]]
  { name := "prog_control", fn := body, helpers := [collatz, sw4, primes, skip, absdiff],
    lines := pool.flatMap fun p =>
      [hex (collatzRef (p % 1000 + 1)), hex (sw4Ref p), hex (primesRef (p % 200)), hex (skipRef (p % 50)),
       hex (if p < 0x8000000000000000 then 0x8000000000000000 - p else p - 0x8000000000000000)] }


/-! ### Recursion and function values -/

def fnTy : Ty := .fn [u64] u64

def fibRef : Nat → Nat
  | 0 => 0
  | 1 => 1
  | n + 2 => fibRef n + fibRef (n + 1)

def funcsItem : Item :=
  let fib : Func := .mk "fib" "fib" u64 [.mk "n" u64] [] [] "entry"
    [ blk "entry" [.branch (cmp64 .lt (v "n") (k64 2)) "base" "rec"],
      blk "base" [.ret (v "n")],
      blk "rec" [.ret (add64 (.call "fib" [sub64 (v "n") (k64 1)]) (.call "fib" [sub64 (v "n") (k64 2)]))] ]
  let incF : Func := .mk "incf" "incf" u64 [.mk "x" u64] [] [] "entry" [blk "entry" [.ret (add64 (v "x") (k64 1))]]
  let dblF : Func := .mk "dblf" "dblf" u64 [.mk "x" u64] [] [] "entry" [blk "entry" [.ret (mul64 (v "x") (k64 2))]]
  let pick : Func := .mk "pick" "pick" fnTy [.mk "k" u64] [] [] "entry"
    [blk "entry" [.ite (.bin .band u64 (v "k") (k64 1)) [.ret (.funcRef "incf")] [.ret (.funcRef "dblf")], .unreachable]]
  let apply : Func := .mk "apply" "apply" u64 [.mk "f" fnTy, .mk "x" u64] [] [] "entry"
    [blk "entry" [.ret (.callInd fnTy (v "f") [v "x"])]]
  let twice : Func := .mk "twice" "twice" u64 [.mk "f" fnTy, .mk "x" u64] [] [] "entry"
    [blk "entry" [.ret (.call "apply" [v "f", .call "apply" [v "f", v "x"]])]]
  let body : Func := .mk "prog_funcs" "prog_funcs" arrU64 [.mk "inp" arrU64, .mk "out" arrU64]
    [.mk "n" u64, .mk "i" u64, .mk "p" u64, .mk "x" u64, .mk "fp" fnTy, .mk "zf" fnTy] [] "entry"
    [blk "entry"
      [ .set "n" (.arrLen (v "inp")), .set "i" (k64 0),
        .loop "I"
          [ .ite (cmp64 .ge (v "i") (v "n")) [.brk "I"] [],
            .set "p" (.arrGet u64 (v "inp") (v "i")), .set "x" (.bin .rem u64 (v "p") (k64 1000)),
            .set "fp" (.call "pick" [v "p"]),
            push (.call "fib" [.bin .rem u64 (v "x") (k64 20)]),
            push (.callInd fnTy (v "fp") [v "x"]),
            push (.call "twice" [v "fp", v "x"]),
            inc "i" ],
        .ret (v "out") ]]
  { name := "prog_funcs", fn := body, helpers := [fib, incF, dblF, pick, apply, twice],
    lines := pool.flatMap fun p =>
      let x := p % 1000
      let f : Nat → Nat := if p % 2 == 1 then (· + 1) else (· * 2)
      [hex (fibRef (x % 20)), hex (f x), hex (f (f x))] }

/-! ### Records and sums -/

def pointTy : Ty := .agg "point"
def segTy : Ty := .agg "seg"
def listTy : Ty := .sum "list"
def treeTy : Ty := .sum "tree"
def maybeTy : Ty := .sum "maybe"
def blobTy : Ty := .sum "blob"
def s32 : Ty := .sint 32

def typeDecls : List Decl :=
  [ .aggregate "point" [("x", s32), ("y", f64), ("tag", u8)],
    .aggregate "seg" [("a", pointTy), ("b", pointTy), ("w", u64)],
    .sum "list" [("Nil", []), ("Cons", [u64, listTy])],
    .sum "tree" [("Leaf", []), ("Node", [treeTy, u64, treeTy])],
    .sum "maybe" [("Nothing", []), ("Just", [pointTy])],
    .sum "blob" [("Empty", []), ("Blob", [arrU64])] ]

def recordsItem : Item :=
  let mkp : Func := .mk "mkp" "mkp" pointTy [.mk "x" s32, .mk "y" f64, .mk "tag" u8] [] [] "entry"
    [blk "entry" [.ret (.mkAgg "point" [v "x", v "y", v "tag"])]]
  let shift : Func := .mk "shift" "shift" pointTy [.mk "p" pointTy, .mk "d" s32] [] [] "entry"
    [blk "entry" [.ret (.mkAgg "point" [.bin .add s32 (.field (v "p") "x") (v "d"), .field (v "p") "y", .field (v "p") "tag"])]]
  let mkseg : Func := .mk "mkseg" "mkseg" segTy [.mk "a" pointTy, .mk "b" pointTy, .mk "w" u64] [] [] "entry"
    [blk "entry" [.ret (.mkAgg "seg" [v "a", v "b", v "w"])]]
  let body : Func := .mk "prog_records" "prog_records" arrU64 [.mk "inp" arrU64, .mk "out" arrU64]
    [.mk "n" u64, .mk "i" u64, .mk "p" u64, .mk "a" pointTy, .mk "b" pointTy, .mk "s" segTy, .mk "z" segTy] [] "entry"
    [blk "entry"
      [ .set "n" (.arrLen (v "inp")), .set "i" (k64 0), .set "z" (.mkAgg "seg" []),
        .loop "I"
          [ .ite (cmp64 .ge (v "i") (v "n")) [.brk "I"] [],
            .set "p" (.arrGet u64 (v "inp") (v "i")),
            .set "a" (.call "mkp" [.conv s32 u64 (v "p"), .bitcast f64 u64 (v "p"), .conv u8 u64 (v "p")]),
            .set "b" (.call "shift" [v "a", .int s32 5]),
            .set "s" (.call "mkseg" [v "a", v "b", v "p"]),
            push (.conv u64 s32 (.field (.field (v "s") "a") "x")),
            push (.conv u64 s32 (.field (.field (v "s") "b") "x")),
            push (.bitcast u64 f64 (.field (.field (v "s") "b") "y")),
            push (.conv u64 u8 (.field (.field (v "s") "b") "tag")),
            push (.field (v "s") "w"),
            push (.conv u64 s32 (.field (.field (v "z") "a") "x")),
            push (.conv u64 u8 (.field (.field (v "z") "b") "tag")),
            push (.field (v "z") "w"),
            inc "i" ],
        .ret (v "out") ]]
  { name := "prog_records", fn := body, helpers := [mkp, shift, mkseg],
    lines := pool.flatMap fun (p : Nat) =>
      let x := (IT.mk 32 true).norm (p : Int)
      [word x, word ((IT.mk 32 true).norm (x + 5)), hex p, hex (p % 256), hex p, "0", "0", "0"] }

/-- Mirror of the sort-and-deduplicate a binary search tree gives. -/
def sortedUnique (xs : List Nat) : List Nat :=
  (xs.foldl (fun acc x => if acc.contains x then acc else acc ++ [x]) []).toArray.qsort (· < ·) |>.toList

def wsum (xs : List Nat) : Nat :=
  ((xs.zipIdx.map fun (h, i) => (i + 1) * h).foldl (· + ·) 0) % 18446744073709551616

def sumsItem : Item :=
  let build : Func := .mk "build" "build" listTy [.mk "inp" arrU64] [.mk "i" u64, .mk "l" listTy] [] "entry"
    [blk "entry"
      [ .set "l" (.mkSum "list" "Nil" []), .set "i" (.arrLen (v "inp")),
        .loop "L"
          [ .ite (cmp64 .eq (v "i") (k64 0)) [.brk "L"] [], .set "i" (sub64 (v "i") (k64 1)),
            .set "l" (.mkSum "list" "Cons" [.arrGet u64 (v "inp") (v "i"), v "l"]) ],
        .ret (v "l") ]]
  let lsum : Func := .mk "lsum" "lsum" u64 [.mk "l" listTy] [.mk "s" u64, .mk "h" u64, .mk "t" listTy] [] "entry"
    [blk "entry"
      [ .set "s" (k64 0),
        .loop "L"
          [ .cases "list" (v "l")
              [("Nil", [], [.brk "L"]), ("Cons", ["h", "t"], [.set "s" (add64 (v "s") (v "h")), .set "l" (v "t")])] [] ],
        .ret (v "s") ]]
  let lweighted : Func := .mk "lweighted" "lweighted" u64 [.mk "l" listTy]
    [.mk "s" u64, .mk "idx" u64, .mk "h" u64, .mk "t" listTy] [] "entry"
    [blk "entry"
      [ .set "s" (k64 0), .set "idx" (k64 0),
        .loop "L"
          [ .cases "list" (v "l")
              [("Nil", [], [.brk "L"]),
               ("Cons", ["h", "t"], [inc "idx", .set "s" (add64 (v "s") (mul64 (v "idx") (v "h"))), .set "l" (v "t")])] [] ],
        .ret (v "s") ]]
  let lrev : Func := .mk "lrev" "lrev" listTy [.mk "l" listTy] [.mk "acc" listTy, .mk "h" u64, .mk "t" listTy] [] "entry"
    [blk "entry"
      [ .set "acc" (.mkSum "list" "Nil" []),
        .loop "L"
          [ .cases "list" (v "l")
              [("Nil", [], [.brk "L"]),
               ("Cons", ["h", "t"], [.set "acc" (.mkSum "list" "Cons" [v "h", v "acc"]), .set "l" (v "t")])] [] ],
        .ret (v "acc") ]]
  let ins : Func := .mk "ins" "ins" treeTy [.mk "t" treeTy, .mk "x" u64]
    [.mk "l" treeTy, .mk "y" u64, .mk "r" treeTy] [] "entry"
    [blk "entry"
      [ .cases "tree" (v "t")
          [ ("Leaf", [], [.ret (.mkSum "tree" "Node" [.mkSum "tree" "Leaf" [], v "x", .mkSum "tree" "Leaf" []])]),
            ("Node", ["l", "y", "r"],
              [ .ite (cmp64 .lt (v "x") (v "y"))
                  [.ret (.mkSum "tree" "Node" [.call "ins" [v "l", v "x"], v "y", v "r"])]
                  [.ite (cmp64 .gt (v "x") (v "y"))
                    [.ret (.mkSum "tree" "Node" [v "l", v "y", .call "ins" [v "r", v "x"]])]
                    [.ret (v "t")]] ]) ] [],
        .unreachable ]]
  let inorder : Func := .mk "inorder" "inorder" arrU64 [.mk "t" treeTy, .mk "o" arrU64]
    [.mk "l" treeTy, .mk "y" u64, .mk "r" treeTy] [] "entry"
    [blk "entry"
      [ .cases "tree" (v "t")
          [ ("Leaf", [], [.ret (v "o")]),
            ("Node", ["l", "y", "r"],
              [ .set "o" (.call "inorder" [v "l", v "o"]), .set "o" (.arrPush u64 (v "o") (v "y")),
                .ret (.call "inorder" [v "r", v "o"]) ]) ] [],
        .unreachable ]]
  let wrapm : Func := .mk "wrapm" "wrapm" maybeTy [.mk "p" pointTy] [] [] "entry"
    [blk "entry" [.ret (.mkSum "maybe" "Just" [v "p"])]]
  let unwrapx : Func := .mk "unwrapx" "unwrapx" u64 [.mk "m" maybeTy] [.mk "p" pointTy] [] "entry"
    [blk "entry"
      [ .cases "maybe" (v "m")
          [("Nothing", [], [.ret (k64 7777)]), ("Just", ["p"], [.ret (.conv u64 s32 (.field (v "p") "x"))])] [],
        .unreachable ]]
  let blobsum : Func := .mk "blobsum" "blobsum" u64 [.mk "b" blobTy] [.mk "xs" arrU64, .mk "i" u64, .mk "s" u64] [] "entry"
    [blk "entry"
      [ .cases "blob" (v "b")
          [ ("Empty", [], [.ret (k64 0)]),
            ("Blob", ["xs"],
              [ .set "i" (k64 0), .set "s" (k64 0),
                .loop "L"
                  [ .ite (cmp64 .ge (v "i") (.arrLen (v "xs"))) [.brk "L"] [],
                    .set "s" (add64 (v "s") (.arrGet u64 (v "xs") (v "i"))), inc "i" ],
                .ret (v "s") ]) ] [],
        .unreachable ]]
  let body : Func := .mk "prog_sums" "prog_sums" arrU64 [.mk "inp" arrU64, .mk "out" arrU64]
    [.mk "n" u64, .mk "i" u64, .mk "l" listTy, .mk "t" treeTy, .mk "r" arrU64, .mk "pt" pointTy, .mk "m" maybeTy,
     .mk "zl" listTy, .mk "zb" blobTy]
    [] "entry"
    [blk "entry"
      [ .set "n" (.arrLen (v "inp")),
        .set "l" (.call "build" [v "inp"]),
        push (.call "lsum" [v "l"]), push (.call "lweighted" [v "l"]),
        push (.call "lweighted" [.call "lrev" [v "l"]]),
        .set "t" (.mkSum "tree" "Leaf" []), .set "i" (k64 0),
        .loop "I"
          [ .ite (cmp64 .ge (v "i") (v "n")) [.brk "I"] [],
            .set "t" (.call "ins" [v "t", .arrGet u64 (v "inp") (v "i")]), inc "i" ],
        .set "r" (.call "inorder" [v "t", .mkArr u64 []]),
        push (.arrLen (v "r")), .set "i" (k64 0),
        .loop "J"
          [ .ite (cmp64 .ge (v "i") (.arrLen (v "r"))) [.brk "J"] [],
            push (.arrGet u64 (v "r") (v "i")), inc "i" ],
        .set "pt" (.mkAgg "point" [.int s32 4294967291, .floatBits 64 0x3ff0000000000000, .int u8 9]),
        .set "m" (.call "wrapm" [v "pt"]),
        push (.call "unwrapx" [v "m"]), push (.call "unwrapx" [.mkSum "maybe" "Nothing" []]),
        push (.call "blobsum" [.mkSum "blob" "Blob" [v "inp"]]), push (.call "blobsum" [.mkSum "blob" "Empty" []]),
        .set "zl" (.mkSum "list" "" []), .set "zb" (.mkSum "blob" "" []),
        push (.call "lsum" [v "zl"]), push (.call "blobsum" [v "zb"]),
        .ret (v "out") ]]
  let sorted := sortedUnique pool
  { name := "prog_sums", fn := body, helpers := [build, lsum, lweighted, lrev, ins, inorder, wrapm, unwrapx, blobsum],
    lines :=
      [hex ((pool.foldl (· + ·) 0) % 18446744073709551616), hex (wsum pool), hex (wsum pool.reverse), hex sorted.length] ++
      sorted.map hex ++
      [word (-5), hex 7777, hex ((pool.foldl (· + ·) 0) % 18446744073709551616), "0", "0", "0"] }

/-! ### Arrays -/

def arraysItem : Item :=
  let body : Func := .mk "prog_arrays" "prog_arrays" arrU64 [.mk "inp" arrU64, .mk "out" arrU64]
    [.mk "n" u64, .mk "i" u64, .mk "a" arrU64, .mk "b" arrU64, .mk "c" arrU64, .mk "r" arrU64,
     .mk "aa" (.array arrU64)] [] "entry"
    [blk "entry"
      [ .set "a" (.mkArr u64 [k64 1, k64 2, k64 3]),
        push (.arrLen (v "a")),
        .set "b" (.arrSet u64 (v "a") (k64 0) (k64 99)),
        push (.arrGet u64 (v "a") (k64 0)), push (.arrGet u64 (v "b") (k64 0)),
        .set "c" (v "a"), .set "a" (.arrSet u64 (v "a") (k64 1) (k64 7)),
        push (.arrGet u64 (v "c") (k64 1)), push (.arrGet u64 (v "a") (k64 1)),
        .set "i" (k64 0),
        .loop "L" [ .ite (cmp64 .ge (v "i") (k64 5)) [.brk "L"] [], .set "a" (.arrPush u64 (v "a") (mul64 (v "i") (v "i"))), inc "i" ],
        push (.arrLen (v "a")), push (.arrGet u64 (v "a") (k64 7)),
        .set "aa" (.mkArr arrU64 [v "a", v "b"]), .set "aa" (.arrPush arrU64 (v "aa") (v "c")),
        .set "a" (.arrSet u64 (v "a") (k64 7) (k64 1000)),
        push (.arrLen (v "aa")), push (.arrLen (.arrGet arrU64 (v "aa") (k64 1))),
        push (.arrGet u64 (.arrGet arrU64 (v "aa") (k64 0)) (k64 7)), push (.arrGet u64 (v "a") (k64 7)),
        .set "r" (.arrMake u64 (k64 9) (k64 42)),
        .set "b" (.arrSlice u64 (v "a") (k64 6) (k64 2)),
        .set "c" (.arrConcat u64 (v "r") (v "b")),
        push (.arrLen (v "r")), push (.arrLen (v "c")), push (.arrGet u64 (v "c") (k64 8)),
        push (.arrGet u64 (v "c") (k64 9)), push (.arrGet u64 (v "c") (k64 10)),
        .set "n" (.arrLen (v "inp")), .set "r" (.mkArr u64 []), .set "i" (v "n"),
        .loop "R"
          [ .ite (cmp64 .eq (v "i") (k64 0)) [.brk "R"] [], .set "i" (sub64 (v "i") (k64 1)),
            .set "r" (.arrPush u64 (v "r") (.arrGet u64 (v "inp") (v "i"))) ],
        .set "i" (k64 0),
        .loop "W" [ .ite (cmp64 .ge (v "i") (.arrLen (v "r"))) [.brk "W"] [], push (.arrGet u64 (v "r") (v "i")), inc "i" ],
        .ret (v "out") ]]
  { name := "prog_arrays", fn := body,
    lines := ["3", "1", "63", "2", "7", "8", "10", "3", "3", "10", "3e8", "9", "b", "2a", "9", "3e8"] ++ pool.reverse.map hex }

def programItems : List Item := [controlItem, funcsItem, recordsItem, sumsItem, arraysItem]

/-! ## 8. The module -/

def entryFn (items : List Item) : Func :=
  .mk "entry" "entry" arrU64 [.mk "inp" arrU64] [.mk "out" arrU64] [] "entry"
    [blk "entry"
      ([.set "out" (.mkArr u64 [])] ++
       (items.map fun it => .set "out" (.call it.name [v "inp", v "out"])) ++ [.ret (v "out")])]

def moduleOf (items : List Item) : Module :=
  .mk (typeDecls ++ items.flatMap (fun it => it.helpers.map Decl.func ++ [Decl.func it.fn]) ++ [.func (entryFn items)])

def corpusItems : List Item := sweepItems ++ programItems

def corpusModule : Module := moduleOf corpusItems

/-- The lines the program prints: the observation of the corpus. -/
def corpusExpected : String := String.join (corpusItems.flatMap (·.lines) |>.map (· ++ "\n"))

/-- The Rust `main` appended to the printed unit (the printer prints no entry point): operands from standard
input as hexadecimal words, one result word per line. -/
def driverWith (before : String) : String :=
  "fn main() {\n" ++ before ++
  "    use std::io::Read;\n" ++
  "    let mut text = String::new();\n" ++
  "    std::io::stdin().read_to_string(&mut text).unwrap();\n" ++
  "    let inp: Vec<u64> = text.split_whitespace().map(|t| u64::from_str_radix(t, 16).unwrap()).collect();\n" ++
  "    let out = entry(Arc::new(inp));\n" ++
  "    let mut o = String::with_capacity(out.len() * 17);\n" ++
  "    for x in out.iter() { o.push_str(&format!(\"{:x}\\n\", x)); }\n" ++
  "    print!(\"{}\", o);\n" ++
  "}\n"

def driver : String := driverWith ""

/-! ## 9. Traps -/

def trapEntry (body : List St) (helpers : List Decl := []) : Module :=
  .mk (helpers ++ [.func (.mk "entry" "entry" arrU64 [.mk "inp" arrU64] [] [] "entry" [blk "entry" body])])

/-- Each of these exits with 101 and prints nothing. -/
def trapModules : List (String × Module) :=
  [ ("index", trapEntry [.ret (.mkArr u64 [.arrGet u64 (v "inp") (k64 1000000)])]),
    ("trap", trapEntry [.trap (k u8 1) (.call "boom" []), .ret (.mkArr u64 [])]
      [.func (.mk "boom" "boom" u64 [] [] [] "entry" [blk "entry" [.ret (k64 0)]])]),
    ("unreachable", trapEntry [.unreachable]) ]

end NoemaTests.RustCorpus
