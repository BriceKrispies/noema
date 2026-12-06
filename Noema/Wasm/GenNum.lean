import Noema.Wasm.GenBase
/-!
# Wasm code generation: fixed-width integers, IEEE floats and byte buffers

The runtime function of each numeric primitive (`Noema.Prim.iBin`, `fBin`, `bytesGet`, …).
Every function takes boxed arguments (pointers) and returns a box (see `Noema.Wasm.Gen`
for the layouts).  The meaning to reproduce is `Noema.Prim.eval`; the generated code is
tested against it (`Noema.Wasm.NumDiff`), not proved.

## Integers

Scalar boxes hold the bit pattern zero-extended to 64 bits at offset 8; widths up to 32
bits are processed in `i32` (the invariant "bits above the width are zero" is restored by
`normW` after every operation that can set them), 64-bit widths in `i64`.  Signedness
selects the Wasm operation (`divS`/`divU`, `ltS`/`ltU`, `shrS`/`shrU`).  Checked
operations, division by zero, the signed minimum divided by `-1` and out-of-range shift
amounts end in a structured failure with the kernel's message; shift amounts are never
masked (the check is `amount ≥u bits`, which also catches negative signed amounts).

## Floats

Arithmetic reinterprets the stored bits as `f32`/`f64`, applies the Wasm instruction and
reinterprets back.  **The Wasm specification does not fix the payload and sign of NaN
results** (they are an engine's choice, and engines differ: x86 hardware returns the
negative default NaN, other targets the positive canonical NaN).  The kernel's NaN policy
(x86-SSE, `Noema.Core.Num`) is therefore reproduced *explicitly*, in integer code that does
not depend on the engine, after each operation that can produce a NaN:

| operation | Wasm result for NaN | what the code does |
|---|---|---|
| `add sub mul div` | engine's choice | if the result is a NaN: first NaN operand, quieted; none: negative default NaN (`0xFFC00000`/`0xFFF8000000000000`) |
| `sqrt` | engine's choice | NaN operand quieted; invalid (negative): default NaN |
| `fExt` (promote) | engine's choice | rebuilt from the bits: sign kept, payload shifted up 29, quieted |
| `fTrunc` (demote) | engine's choice | rebuilt from the bits: sign kept, top 22 payload bits, quieted |
| `min max` | propagate NaN, order `-0 < +0` | not used: `select` on an ordered `lt`/`gt` (second operand when either is NaN or both are zeros) |
| `neg abs` | sign bit only (deterministic) | Wasm `neg`/`abs` |
| `fToBits fOfBits` | bits preserved | no instruction (same stored pattern) |
| comparisons | `ne` true on NaN, others false | Wasm comparisons (deterministic) |
| `fUno` | – | bit test of the exponent/fraction |

Integer conversions: `fOfInt` is `convert_i64_s` (one rounding, nearest even), `fToIntSat`
is the non-trapping `trunc_sat` (NaN gives 0, saturating, truncation toward zero; narrow
widths clamp afterwards), `fToInt` fails on NaN/infinity like the kernel and stops with the
backend range trap beyond the `i64` range.  `fFma` has no Wasm 1.0 instruction and is
refused structurally.
-/
namespace Noema.Wasm.Gen

open Noema Noema.Compile

/-! ## Width helpers -/

/-- The widths this backend generates code for (WG-6416): the six it had.  `i8`, `i16`, `u128`, `i128`
and `char` have no box layout here, and a program using them is refused with a structured error
(`genWasmChecked`: `unsupported in the wasm backend: ...`). -/
def wasmWidth : IntWidth → Bool
  | .u8 | .u16 | .u32 | .u64 | .i32 | .i64 => true
  | .i8 | .i16 | .u128 | .i128 => false

def wasmScalar : MemScalar → Bool
  | .int w => wasmWidth w
  | .float _ => true

def is64 (w : IntWidth) : Bool := w.bits == 64
def vtW (w : IntWidth) : ValType := if is64 w then .i64 else .i32

def kindW : IntWidth → Nat
  | .u8 => kU8 | .u16 => kU16 | .u32 => kU32 | .u64 => kU64 | .i32 => kI32 | .i64 => kI64
  -- never generated: `wasmWidth` is false, so `numPrimSupported` and `litSupported` refuse them
  | .i8 | .i16 | .u128 | .i128 => kU64

/-- Box an `i32`/`i64` bit pattern of width `w` (on the stack). -/
def Cx.boxW (cx : Cx) (w : IntWidth) : Instr :=
  if w == .u64 then cx.c .boxU64
  else if is64 w then cx.c (.box64 (kindW w))
  else cx.c (.box32 (kindW w))

/-- The bit pattern of the scalar box in local `k` (`i32` for widths up to 32, else `i64`). -/
def ldW (w : IntWidth) (k : Nat) : List Instr :=
  if is64 w then [lg k, .i64Load 8] else [lg k, ld 8]

def cT (w : IntWidth) (x : Int) : Instr := if is64 w then i64c x else i32ci x
def binI (w : IntWidth) (op : IBinOp) : Instr := if is64 w then .i64Bin op else .i32Bin op
def relI (w : IntWidth) (op : IRelOp) : Instr := if is64 w then .i64Rel op else .i32Rel op
def eqzI (w : IntWidth) : Instr := if is64 w then .i64Eqz else .i32Eqz

/-- Restore "bits above the width are zero" after an operation in `i32`. -/
def normW : IntWidth → List Instr
  | .u8 => [i32c 0xFF, .i32Bin .and]
  | .u16 => [i32c 0xFFFF, .i32Bin .and]
  | _ => []

def cmpRel (w : IntWidth) : NumCmp → IRelOp
  | .eq => .eq
  | .ne => .ne
  | .lt => if w.signed then .ltS else .ltU
  | .le => if w.signed then .leS else .leU
  | .gt => if w.signed then .gtS else .gtU
  | .ge => if w.signed then .geS else .geU

/-! ## Integer primitives -/

/-- Locals of the binary integer functions: `a = 2`, `b = 3`, `r = 4` (width type), and the
64-bit temporaries `5`, `6`. -/
def binLocals (w : IntWidth) : List ValType := [vtW w, vtW w, vtW w, .i64, .i64]

def iBinFunc (cx : Cx) (w : IntWidth) (op : IntOp) : Func :=
  let pre : List Instr := ldW w 0 ++ [ls 2] ++ ldW w 1 ++ [ls 3]
  let ovf : List Instr := guardTrap (cx.failMsg (w.name ++ " overflow"))
  let fin : List Instr := [cx.boxW w]
  let zero : Instr := cT w 0
  let body : List Instr :=
    match op with
    | .add => ldW w 0 ++ ldW w 1 ++ [binI w .add] ++ normW w ++ fin
    | .sub => ldW w 0 ++ ldW w 1 ++ [binI w .sub] ++ normW w ++ fin
    | .mul => ldW w 0 ++ ldW w 1 ++ [binI w .mul] ++ normW w ++ fin
    | .and => ldW w 0 ++ ldW w 1 ++ [binI w .and] ++ fin
    | .or => ldW w 0 ++ ldW w 1 ++ [binI w .or] ++ fin
    | .xor => ldW w 0 ++ ldW w 1 ++ [binI w .xor] ++ fin
    | .addChecked =>
      let cond : List Instr :=
        match w with
        | .u8 | .u16 => [lg 4, cT w w.maxInt, relI w .gtU]
        | .u32 | .u64 => [lg 4, lg 2, relI w .ltU]
        | .i32 | .i64 =>
          [lg 2, lg 4, binI w .xor, lg 3, lg 4, binI w .xor, binI w .and, zero, relI w .ltS]
        | .i8 | .i16 | .u128 | .i128 => []
      pre ++ [lg 2, lg 3, binI w .add, ls 4] ++ cond ++ ovf ++ [lg 4] ++ fin
    | .subChecked =>
      if w.signed then
        pre ++ [lg 2, lg 3, binI w .sub, ls 4,
                lg 2, lg 3, binI w .xor, lg 2, lg 4, binI w .xor, binI w .and, zero, relI w .ltS] ++
          ovf ++ [lg 4] ++ fin
      else
        pre ++ [lg 2, lg 3, relI w .ltU] ++ ovf ++ [lg 2, lg 3, binI w .sub] ++ fin
    | .mulChecked =>
      match w with
      | .u8 | .u16 =>
        pre ++ [lg 2, lg 3, binI w .mul, ls 4, lg 4, cT w w.maxInt, relI w .gtU] ++ ovf ++ [lg 4] ++ fin
      | .u32 =>
        pre ++ [lg 2, .i64ExtendI32u, lg 3, .i64ExtendI32u, .i64Bin .mul, ls 5,
                lg 5, i64c 0xFFFFFFFF, .i64Rel .gtU] ++ ovf ++ [lg 5, .i32WrapI64] ++ fin
      | .i32 =>
        pre ++ [lg 2, .i64ExtendI32s, lg 3, .i64ExtendI32s, .i64Bin .mul, ls 5,
                lg 5, lg 5, .i32WrapI64, .i64ExtendI32s, .i64Rel .ne] ++ ovf ++
          [lg 5, .i32WrapI64] ++ fin
      | .u64 =>
        pre ++ [lg 2, .i64Eqz, .if_ (.val .i64), i64c 0, .else_,
                lg 2, lg 3, .i64Bin .mul, lt 4, lg 2, .i64Bin .divU, lg 3, .i64Rel .ne] ++
          ovf ++ [lg 4, .end_] ++ fin
      | .i64 =>
        pre ++ [lg 2, i64c (-1), .i64Rel .eq, lg 3, i64c minI64, .i64Rel .eq, .i32Bin .and,
                lg 3, i64c (-1), .i64Rel .eq, lg 2, i64c minI64, .i64Rel .eq, .i32Bin .and, .i32Bin .or] ++
          ovf ++
          [lg 2, .i64Eqz, .if_ (.val .i64), i64c 0, .else_,
           lg 2, lg 3, .i64Bin .mul, lt 4, lg 2, .i64Bin .divS, lg 3, .i64Rel .ne] ++
          ovf ++ [lg 4, .end_] ++ fin
      | .i8 | .i16 | .u128 | .i128 => pre ++ fin
    | .div | .rem =>
      let o : IBinOp :=
        match op with
        | .div => if w.signed then .divS else .divU
        | _ => if w.signed then .remS else .remU
      pre ++ [lg 3, eqzI w] ++ guardTrap (cx.failMsg msgDiv0) ++
      (if w.signed then
        [lg 2, cT w w.minInt, relI w .eq, lg 3, cT w (-1), relI w .eq, .i32Bin .and] ++
          guardTrap (cx.failMsg msgSignedDivOvf)
       else []) ++
      [lg 2, lg 3, binI w o] ++ fin
    | .shl =>
      pre ++ [lg 3, cT w w.bits, relI w .geU] ++ guardTrap (cx.failMsg msgShift) ++
        [lg 2, lg 3, binI w .shl] ++ normW w ++ fin
    | .shr =>
      pre ++ [lg 3, cT w w.bits, relI w .geU] ++ guardTrap (cx.failMsg msgShift) ++
        [lg 2, lg 3, binI w (if w.signed then .shrS else .shrU)] ++ fin
  ⟨tIII, binLocals w, body⟩

def iUnFunc (cx : Cx) (w : IntWidth) (op : IntUnOp) : Func :=
  match op with
  | .not => ⟨tII, [], ldW w 0 ++ [cT w (-1), binI w .xor] ++ normW w ++ [cx.boxW w]⟩
  | .neg => ⟨tII, [], [cT w 0] ++ ldW w 0 ++ [binI w .sub] ++ normW w ++ [cx.boxW w]⟩

def iCmpFunc (cx : Cx) (w : IntWidth) (c : NumCmp) : Func :=
  ⟨tIII, [], ldW w 0 ++ ldW w 1 ++ [relI w (cmpRel w c), cx.c .boxBool]⟩

def iConvFunc (cx : Cx) (s d : IntWidth) : Func :=
  let conv : List Instr :=
    if is64 d then (if is64 s then [] else if s.signed then [.i64ExtendI32s] else [.i64ExtendI32u])
    else (if is64 s then [.i32WrapI64] else [])
  ⟨tII, [], ldW s 0 ++ conv ++ normW d ++ [cx.boxW d]⟩

def iOfIntFunc (cx : Cx) (w : IntWidth) : Func :=
  let bad : List Instr :=
    match w with
    | .u8 | .u16 | .u32 => [lg 1, i64c w.maxInt, .i64Rel .gtU] ++ guardTrap (cx.failMsg (w.name ++ " out of range"))
    | .u64 => [lg 1, i64c 0, .i64Rel .ltS] ++ guardTrap (cx.failMsg (w.name ++ " out of range"))
    | .i32 => [lg 1, i64c (2 ^ 31), .i64Bin .add, i64c (2 ^ 32), .i64Rel .geU] ++
        guardTrap (cx.failMsg (w.name ++ " out of range"))
    | .i64 | .i8 | .i16 | .u128 | .i128 => []
  ⟨tII, [.i64], un64 0 ++ [ls 1] ++ bad ++ [lg 1] ++ (if is64 w then [] else [.i32WrapI64]) ++ [cx.boxW w]⟩

def iToIntFunc (cx : Cx) (w : IntWidth) : Func :=
  match w with
  | .u64 => ⟨tII, [.i64], un64 0 ++ [lt 1, i64c 0, .i64Rel .ltS] ++ guardTrap cx.range ++ [lg 1, cx.c .boxInt]⟩
  | .i64 => ⟨tII, [], un64 0 ++ [cx.c .boxInt]⟩
  | .i32 => ⟨tII, [], ldW w 0 ++ [.i64ExtendI32s, cx.c .boxInt]⟩
  | _ => ⟨tII, [], ldW w 0 ++ [.i64ExtendI32u, cx.c .boxInt]⟩

/-! ## Float helpers -/

def isF64 (fw : FloatWidth) : Bool := fw == .f64
def vtF (fw : FloatWidth) : ValType := if isF64 fw then .i64 else .i32
def ldF (fw : FloatWidth) (k : Nat) : List Instr :=
  if isF64 fw then [lg k, .i64Load 8] else [lg k, ld 8]
def Cx.boxF (cx : Cx) (fw : FloatWidth) : Instr :=
  if isF64 fw then cx.c (.box64 kF64) else cx.c (.box32 kF32)
def toFl (fw : FloatWidth) : Instr := if isF64 fw then .f64ReinterpretI64 else .f32ReinterpretI32
def fromFl (fw : FloatWidth) : Instr := if isF64 fw then .i64ReinterpretF64 else .i32ReinterpretF32
def cB (fw : FloatWidth) (n : Nat) : Instr := if isF64 fw then i64c (n : Int) else i32c n
def bI (fw : FloatWidth) (op : IBinOp) : Instr := if isF64 fw then .i64Bin op else .i32Bin op
def rI (fw : FloatWidth) (op : IRelOp) : Instr := if isF64 fw then .i64Rel op else .i32Rel op
def absMaskF (fw : FloatWidth) : Nat := if isF64 fw then 2 ^ 63 - 1 else 2 ^ 31 - 1
def expMaskF (fw : FloatWidth) : Nat := if isF64 fw then 0x7FF0000000000000 else 0x7F800000
def quietF (fw : FloatWidth) : Nat := if isF64 fw then 0x0008000000000000 else 0x00400000
def defNaNF (fw : FloatWidth) : Nat := if isF64 fw then 0xFFF8000000000000 else 0xFFC00000

/-- `i32` flag: the bit pattern in local `k` is a NaN. -/
def isNaNBits (fw : FloatWidth) (k : Nat) : List Instr :=
  [lg k, cB fw (absMaskF fw), bI fw .and, cB fw (expMaskF fw), rI fw .gtU]

def fRel (fw : FloatWidth) (op : FRelOp) : Instr := if isF64 fw then .f64Rel op else .f32Rel op
def fUnI (fw : FloatWidth) (op : FUnOp) : Instr := if isF64 fw then .f64Un op else .f32Un op
def fBinI (fw : FloatWidth) (op : FBinOp) : Instr := if isF64 fw then .f64Bin op else .f32Bin op

def fRelOf : NumCmp → FRelOp
  | .eq => .eq | .ne => .ne | .lt => .lt | .le => .le | .gt => .gt | .ge => .ge

/-- The NaN case of a float result held in local `r`, operands in locals `a` (and `b`):
the first NaN operand quieted, else the default NaN; otherwise the result itself. -/
def canonNaN (fw : FloatWidth) (r a : Nat) (b : Option Nat) : List Instr :=
  let t := vtF fw
  let tailCase : List Instr :=
    match b with
    | some b' => isNaNBits fw b' ++ [.if_ (.val t), lg b', cB fw (quietF fw), bI fw .or, .else_,
                                      cB fw (defNaNF fw), .end_]
    | none => [cB fw (defNaNF fw)]
  isNaNBits fw r ++ [.if_ (.val t)] ++ isNaNBits fw a ++
    [.if_ (.val t), lg a, cB fw (quietF fw), bI fw .or, .else_] ++ tailCase ++ [.end_, .else_, lg r, .end_]

/-! ## Float primitives -/

def fBinFunc (cx : Cx) (fw : FloatWidth) (op : FloatOp) : Func :=
  let t := vtF fw
  let pre : List Instr := ldF fw 0 ++ [ls 2] ++ ldF fw 1 ++ [ls 3]
  let arith (o : FBinOp) : List Instr :=
    pre ++ [lg 2, toFl fw, lg 3, toFl fw, fBinI fw o, fromFl fw, ls 4] ++ canonNaN fw 4 2 (some 3) ++ [cx.boxF fw]
  let sel (r : FRelOp) : List Instr :=
    pre ++ [lg 2, lg 3, lg 2, toFl fw, lg 3, toFl fw, fRel fw r, .select, cx.boxF fw]
  let body : List Instr :=
    match op with
    | .add => arith .add
    | .sub => arith .sub
    | .mul => arith .mul
    | .div => arith .div
    | .min => sel .lt
    | .max => sel .gt
  ⟨tIII, [t, t, t], body⟩

def fUnFunc (cx : Cx) (fw : FloatWidth) (op : FloatUnOp) : Func :=
  let t := vtF fw
  match op with
  | .neg => ⟨tII, [], ldF fw 0 ++ [toFl fw, fUnI fw .neg, fromFl fw, cx.boxF fw]⟩
  | .abs => ⟨tII, [], ldF fw 0 ++ [toFl fw, fUnI fw .abs, fromFl fw, cx.boxF fw]⟩
  | .sqrt =>
    ⟨tII, [t, t],
      ldF fw 0 ++ [ls 1, lg 1, toFl fw, fUnI fw .sqrt, fromFl fw, ls 2] ++ canonNaN fw 2 1 none ++ [cx.boxF fw]⟩

def fCmpFunc (cx : Cx) (fw : FloatWidth) (c : NumCmp) : Func :=
  ⟨tIII, [], ldF fw 0 ++ [toFl fw] ++ ldF fw 1 ++ [toFl fw, fRel fw (fRelOf c), cx.c .boxBool]⟩

def fUnoFunc (cx : Cx) (fw : FloatWidth) : Func :=
  let t := vtF fw
  ⟨tIII, [t, t],
    ldF fw 0 ++ [ls 2] ++ ldF fw 1 ++ [ls 3] ++ isNaNBits fw 2 ++ isNaNBits fw 3 ++ [.i32Bin .or, cx.c .boxBool]⟩

/-- binary32 → binary64: a NaN keeps sign and payload (shifted up 29 bits), quieted. -/
def fExtFunc (cx : Cx) : Func :=
  ⟨tII, [.i32],
    ldF .f32 0 ++ [ls 1] ++ isNaNBits .f32 1 ++
    [.if_ (.val .i64),
     lg 1, i32c 0x80000000, .i32Bin .and, .i64ExtendI32u, i64c 32, .i64Bin .shl,
     i64c 0x7FF8000000000000, .i64Bin .or,
     lg 1, i32c 0x7FFFFF, .i32Bin .and, .i64ExtendI32u, i64c 29, .i64Bin .shl, .i64Bin .or,
     .else_,
     lg 1, .f32ReinterpretI32, .f64PromoteF32, .i64ReinterpretF64,
     .end_, cx.boxF .f64]⟩

/-- binary64 → binary32: a NaN keeps the sign and the top 22 payload bits, quieted. -/
def fTruncFunc (cx : Cx) : Func :=
  ⟨tII, [.i64],
    ldF .f64 0 ++ [ls 1] ++ isNaNBits .f64 1 ++
    [.if_ (.val .i32),
     lg 1, i64c 32, .i64Bin .shrU, .i32WrapI64, i32c 0x80000000, .i32Bin .and,
     i32c 0x7FC00000, .i32Bin .or,
     lg 1, i64c 29, .i64Bin .shrU, .i32WrapI64, i32c 0x7FFFFF, .i32Bin .and, .i32Bin .or,
     .else_,
     lg 1, .f64ReinterpretI64, .f32DemoteF64, .i32ReinterpretF32,
     .end_, cx.boxF .f32]⟩

def fOfIntFunc (cx : Cx) (fw : FloatWidth) : Func :=
  ⟨tII, [], un64 0 ++ [if isF64 fw then .f64ConvertI64s else .f32ConvertI64s, fromFl fw, cx.boxF fw]⟩

/-- The operand of a conversion as `f64` bits (exact promotion of a binary32). -/
def asF64Bits (fw : FloatWidth) : List Instr :=
  ldF fw 0 ++ (if isF64 fw then [] else [.f32ReinterpretI32, .f64PromoteF32, .i64ReinterpretF64])

def fToIntFunc (cx : Cx) (fw : FloatWidth) : Func :=
  ⟨tII, [.i64],
    asF64Bits fw ++ [ls 1,
      lg 1, i64c (2 ^ 63 - 1), .i64Bin .and, i64c 0x7FF0000000000000, .i64Rel .gtU] ++
      guardTrap (cx.failMsg msgFloatNaN) ++
    [lg 1, i64c (2 ^ 63 - 1), .i64Bin .and, i64c 0x7FF0000000000000, .i64Rel .eq] ++
      guardTrap (cx.failMsg msgFloatInf) ++
    [lg 1, i64c (2 ^ 63 - 1), .i64Bin .and, i64c 0x43E0000000000000, .i64Rel .geU,
     lg 1, i64c 0xC3E0000000000000, .i64Rel .ne, .i32Bin .and] ++ guardTrap cx.range ++
    [lg 1, .f64ReinterpretI64, .i64TruncSatF64 true, cx.c .boxInt]⟩

def fToIntSatFunc (cx : Cx) (fw : FloatWidth) (d : IntWidth) : Func :=
  let clamp (hi : Nat) : List Instr :=
    [ls 1, lg 1, i32c hi, lg 1, i32c hi, .i32Rel .ltS, .select,
     ls 1, lg 1, i32c 0, lg 1, i32c 0, .i32Rel .gtS, .select]
  let conv : List Instr :=
    match d with
    | .u8 => [.i32TruncSatF64 true] ++ clamp 0xFF
    | .u16 => [.i32TruncSatF64 true] ++ clamp 0xFFFF
    | .u32 => [.i32TruncSatF64 false]
    | .i32 => [.i32TruncSatF64 true]
    | .i64 => [.i64TruncSatF64 true]
    | .u64 => [.i64TruncSatF64 false]
    | .i8 | .i16 | .u128 | .i128 => []
  ⟨tII, [.i32], asF64Bits fw ++ [.f64ReinterpretI64] ++ conv ++ [cx.boxW d]⟩

def fToBitsFunc (cx : Cx) (fw : FloatWidth) : Func :=
  ⟨tII, [], ldF fw 0 ++ [if isF64 fw then cx.c .boxU64 else cx.c (.box32 kU32)]⟩

def fOfBitsFunc (cx : Cx) (fw : FloatWidth) : Func :=
  ⟨tII, [], ldF fw 0 ++ [cx.boxF fw]⟩

/-! ## Byte buffers -/

def scalarBox (cx : Cx) : MemScalar → Instr
  | .int w => cx.boxW w
  | .float fw => cx.boxF fw

/-- Failure unless `off + size ≤ len`; `lB` is the `i64` length local, `lO` the `i64` offset
local (a negative offset is a huge unsigned number). -/
def oobCheck (cx : Cx) (lB lO size : Nat) : List Instr :=
  [lg lB, i64c size, .i64Rel .ltU, lg lO, lg lB, i64c size, .i64Bin .sub, .i64Rel .gtU, .i32Bin .or] ++
    guardTrap (cx.failMsg bytesOob)

def bytesHeader (b len : Nat) : List Instr :=
  [lg b, i32c kBytes, st 0, lg b, lg len, st 4]

def bytesMakeFunc (cx : Cx) : Func :=
  -- locals: 2 = length (i64), 3 = box, 4 = length (i32), 5 = index
  ⟨tIII, [.i64, .i32, .i32, .i32],
    un64 0 ++ [ls 2, lg 2, i64c 0, .i64Rel .ltS] ++ guardTrap (cx.failMsg msgBytesNeg) ++
    [lg 2, i64c 0x3FFFFFFF, .i64Rel .gtU] ++ guardTrap [cx.c .oom] ++
    [lg 2, .i32WrapI64, ls 4, i32c 8, lg 4, .i32Bin .add, cx.c .alloc, ls 3] ++ bytesHeader 3 4 ++
    [.block .empty, .loop .empty, lg 5, lg 4, .i32Rel .geU, .brIf 1,
     lg 3, i32c 8, .i32Bin .add, lg 5, .i32Bin .add, lg 1, ld 8, .i32Store8 0,
     lg 5, i32c 1, .i32Bin .add, ls 5, .br 0, .end_, .end_, lg 3]⟩

def bytesLenFunc (cx : Cx) : Func :=
  ⟨tII, [], [lg 0, ld 4, .i64ExtendI32u, cx.c .boxInt]⟩

def bytesGetFunc (cx : Cx) (k : MemScalar) : Func :=
  -- locals: 2 = length (i64), 3 = offset (i64), 4 = address
  let load : List Instr :=
    match k.size with
    | 1 => [lg 4, .i32Load8u 0]
    | 2 => [lg 4, .i32Load16u 0]
    | 4 => [lg 4, ld 0]
    | _ => [lg 4, .i64Load 0]
  ⟨tIII, [.i64, .i64, .i32],
    [lg 0, ld 4, .i64ExtendI32u, ls 2] ++ un64 1 ++ [ls 3] ++ oobCheck cx 2 3 k.size ++
    [lg 0, i32c 8, .i32Bin .add, lg 3, .i32WrapI64, .i32Bin .add, ls 4] ++ load ++ [scalarBox cx k]⟩

def bytesSetFunc (cx : Cx) (k : MemScalar) : Func :=
  -- locals: 3 = length (i64), 4 = offset (i64), 5 = new box, 6 = length (i32)
  let value : List Instr := if k.size = 8 then [lg 2, .i64Load 8] else [lg 2, ld 8]
  let store : Instr :=
    match k.size with
    | 1 => .i32Store8 0
    | 2 => .i32Store16 0
    | 4 => .i32Store 0
    | _ => .i64Store 0
  ⟨tIIII, [.i64, .i64, .i32, .i32],
    [lg 0, ld 4, ls 6, lg 6, .i64ExtendI32u, ls 3] ++ un64 1 ++ [ls 4] ++ oobCheck cx 3 4 k.size ++
    [i32c 8, lg 6, .i32Bin .add, cx.c .alloc, ls 5] ++ bytesHeader 5 6 ++
    [lg 0, i32c 8, .i32Bin .add, lg 5, i32c 8, .i32Bin .add, lg 6, cx.c .memcpy,
     lg 5, i32c 8, .i32Bin .add, lg 4, .i32WrapI64, .i32Bin .add] ++ value ++ [store, lg 5]⟩

def bytesSliceFunc (cx : Cx) : Func :=
  -- locals: 3 = length (i64), 4 = offset (i64), 5 = slice length (i64), 6 = new box
  ⟨tIIII, [.i64, .i64, .i64, .i32],
    [lg 0, ld 4, .i64ExtendI32u, ls 3] ++ un64 1 ++ [ls 4] ++ un64 2 ++ [ls 5,
     lg 4, lg 3, .i64Rel .gtU, lg 5, lg 3, lg 4, .i64Bin .sub, .i64Rel .gtU, .i32Bin .or] ++
    guardTrap (cx.failMsg bytesOob) ++
    [i32c 8, lg 5, .i32WrapI64, .i32Bin .add, cx.c .alloc, ls 6,
     lg 6, i32c kBytes, st 0, lg 6, lg 5, .i32WrapI64, st 4,
     lg 0, i32c 8, .i32Bin .add, lg 4, .i32WrapI64, .i32Bin .add, lg 6, i32c 8, .i32Bin .add,
     lg 5, .i32WrapI64, cx.c .memcpy, lg 6]⟩

def bytesConcatFunc (cx : Cx) : Func :=
  -- locals: 2 = length a, 3 = length b, 4 = new box
  ⟨tIII, [.i32, .i32, .i32],
    [lg 0, ld 4, ls 2, lg 1, ld 4, ls 3, i32c 8, lg 2, .i32Bin .add, lg 3, .i32Bin .add, cx.c .alloc, ls 4,
     lg 4, i32c kBytes, st 0, lg 4, lg 2, lg 3, .i32Bin .add, st 4,
     lg 0, i32c 8, .i32Bin .add, lg 4, i32c 8, .i32Bin .add, lg 2, cx.c .memcpy,
     lg 1, i32c 8, .i32Bin .add, lg 4, i32c 8, .i32Bin .add, lg 2, .i32Bin .add, lg 3, cx.c .memcpy,
     lg 4]⟩

/-! ## Dispatch -/

/-- The runtime function of a numeric or byte-buffer primitive. -/
def numPrimFunc (cx : Cx) : Prim → Func
  | .iBin op w => iBinFunc cx w op
  | .iUn op w => iUnFunc cx w op
  | .iCmp c w => iCmpFunc cx w c
  | .iConv s d => iConvFunc cx s d
  | .iOfInt w => iOfIntFunc cx w
  | .iToInt w => iToIntFunc cx w
  | .fBin op w => fBinFunc cx w op
  | .fUn op w => fUnFunc cx w op
  | .fCmp c w => fCmpFunc cx w c
  | .fUno w => fUnoFunc cx w
  | .fExt => fExtFunc cx
  | .fTrunc => fTruncFunc cx
  | .fOfInt w => fOfIntFunc cx w
  | .fToInt w => fToIntFunc cx w
  | .fToIntSat w d => fToIntSatFunc cx w d
  | .fToBits w => fToBitsFunc cx w
  | .fOfBits w => fOfBitsFunc cx w
  | .bytesMake => bytesMakeFunc cx
  | .bytesLen => bytesLenFunc cx
  | .bytesGet k => bytesGetFunc cx k
  | .bytesSet k => bytesSetFunc cx k
  | .bytesSlice => bytesSliceFunc cx
  | .bytesConcat => bytesConcatFunc cx
  -- Not generated (`numPrimSupported` is false): `fFma` has no Wasm 1.0 instruction and
  -- `callForeign` needs a linked symbol.
  | _ => ⟨tI, [], [.unreachable]⟩

/-- The numeric and byte-buffer primitives this backend generates code for. -/
def numPrimSupported : Prim → Bool
  | .iBin _ w | .iUn _ w | .iCmp _ w | .iOfInt w | .iToInt w => wasmWidth w
  | .iConv s d => wasmWidth s && wasmWidth d
  | .fToIntSat _ d => wasmWidth d
  | .fBin .. | .fUn .. | .fCmp .. | .fUno _ | .fExt | .fTrunc | .fOfInt _ | .fToInt _
  | .fToBits _ | .fOfBits _ => true
  | .bytesGet k | .bytesSet k => wasmScalar k
  | .bytesMake | .bytesLen | .bytesSlice | .bytesConcat => true
  | _ => false

end Noema.Wasm.Gen
