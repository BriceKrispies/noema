import Noema.Core.Syntax
/-!
# Bit-exact test vectors for `Noema.Core.Num` (checked at build time)

Every `#guard` below is evaluated when the library is built.  Sources of the
expected values:

* well-known IEEE-754 identities (`0.1 + 0.2`, `1/3`, `sqrt 2`, subnormal
  boundaries, overflow, signed zeros) — hand-derived from the encodings;
* NaN results measured on x86-64 with SSE2 scalar instructions (`addsd`,
  `sqrtsd`, `minsd`, `cvtsd2ss`, `cvtss2sd`), which is the hardware behaviour
  the NaN policy is designed to agree with.

No hardware floating point (`Float`) is used here: the expected values are
literal bit patterns.  The softfloat was additionally cross-checked against the
hardware on random operands outside the repository (all non-NaN results agreed);
Lean's own `Float.toBits` canonicalises NaNs, so it is not usable as a NaN oracle.
-/
namespace Noema.NumVectors
open Noema FFmt

def okEq (e : Except String Nat) (n : Nat) : Bool :=
  match e with
  | .ok m => m == n
  | .error _ => false

/-! ## binary64 -/

-- 0.1 + 0.2 = 0.30000000000000004
#guard f64.add 0x3FB999999999999A 0x3FC999999999999A == 0x3FD3333333333334
-- 1 / 3
#guard f64.div 0x3FF0000000000000 0x4008000000000000 == 0x3FD5555555555555
-- sqrt 9 = 3 (exact square), sqrt 2
#guard f64.sqrt 0x4022000000000000 == 0x4008000000000000
#guard f64.sqrt 0x4000000000000000 == 0x3FF6A09E667F3BCD
-- sqrt of the smallest subnormal 2^-1074 = 2^-537
#guard f64.sqrt 0x0000000000000001 == 0x1E60000000000000
-- overflow to +inf: max finite * 2
#guard f64.mul 0x7FEFFFFFFFFFFFFF 0x4000000000000000 == 0x7FF0000000000000
-- max finite + ulp/4 stays max; + ulp/2 is a tie whose even neighbour overflows; + max overflows
#guard f64.add 0x7FEFFFFFFFFFFFFF 0x7C80000000000000 == 0x7FEFFFFFFFFFFFFF
#guard f64.add 0x7FEFFFFFFFFFFFFF 0x7C90000000000000 == 0x7FF0000000000000
#guard f64.add 0x7FEFFFFFFFFFFFFF 0x7FEFFFFFFFFFFFFF == 0x7FF0000000000000
-- subnormal boundary: smallest normal / 2 is the largest-exponent subnormal
#guard f64.mul 0x0010000000000000 0x3FE0000000000000 == 0x0008000000000000
-- smallest subnormal / 2 is a tie: rounds to even (0); 3 * 2^-1075 rounds to 2 * 2^-1074
#guard f64.mul 0x0000000000000001 0x3FE0000000000000 == 0x0000000000000000
#guard f64.mul 0x0000000000000003 0x3FE0000000000000 == 0x0000000000000002
-- smallest normal - smallest subnormal = largest subnormal (exact)
#guard f64.sub 0x0010000000000000 0x0000000000000001 == 0x000FFFFFFFFFFFFF
-- signed zeros: x - x = +0, (-0) + (-0) = -0, (-0) + (+0) = +0, -0 * 5 = -0, sqrt(-0) = -0
#guard f64.sub 0x3FF0000000000000 0x3FF0000000000000 == 0x0000000000000000
#guard f64.add 0x8000000000000000 0x8000000000000000 == 0x8000000000000000
#guard f64.add 0x8000000000000000 0x0000000000000000 == 0x0000000000000000
#guard f64.mul 0x8000000000000000 0x4014000000000000 == 0x8000000000000000
#guard f64.sqrt 0x8000000000000000 == 0x8000000000000000
-- division by zero gives a signed infinity
#guard f64.div 0xBFF0000000000000 0x0000000000000000 == 0xFFF0000000000000
-- fma single rounding: (1 + 2^-27)^2 - (1 + 2^-26) = 2^-54 exactly,
-- while mul then add (two roundings) gives 0
#guard f64.fma 0x3FF0000002000000 0x3FF0000002000000 0xBFF0000004000000 == 0x3C90000000000000
#guard f64.add (f64.mul 0x3FF0000002000000 0x3FF0000002000000) 0xBFF0000004000000 == 0
-- integer conversion: 2^53 + 1 rounds to 2^53 (tie to even)
#guard f64.ofInt 9007199254740993 == 0x4340000000000000
#guard f64.ofInt (-1) == 0xBFF0000000000000

/-! ## NaN policy (x86-64 SSE2, measured) -/

-- addsd: first NaN operand, quieted
#guard f64.add 0x7FF4000000000001 0xFFF8000000000123 == 0x7FFC000000000001
#guard f64.add 0xFFF8000000000123 0x7FF4000000000001 == 0xFFF8000000000123
#guard f64.add 0x3FF0000000000000 0x7FF4000000000001 == 0x7FFC000000000001
-- invalid operations: default NaN 0xFFF8000000000000
#guard f64.sqrt 0xBFF0000000000000 == 0xFFF8000000000000
#guard f64.sub 0x7FF0000000000000 0x7FF0000000000000 == 0xFFF8000000000000
#guard f64.mul 0x0000000000000000 0x7FF0000000000000 == 0xFFF8000000000000
#guard f32.mul 0x7F800000 0x00000000 == 0xFFC00000
-- cvtsd2ss / cvtss2sd keep sign and payload, quieted
#guard FFmt.trunc 0x7FF4000000000001 == 0x7FE00000
#guard FFmt.trunc 0xFFF8000000000123 == 0xFFC00000
#guard FFmt.ext 0x7FA00001 == 0x7FFC000020000000
-- minsd: second operand when either is a NaN or both are zeros
#guard f64.min 0x3FF0000000000000 0xFFF8000000000123 == 0xFFF8000000000123
#guard f64.min 0xFFF8000000000123 0x3FF0000000000000 == 0x3FF0000000000000
#guard f64.min 0x8000000000000000 0x0000000000000000 == 0x0000000000000000
#guard f64.max 0x3FF0000000000000 0x4000000000000000 == 0x4000000000000000

/-! ## binary32 and conversions -/

-- 0.1f + 0.2f = 0x3E99999A; 1f/3f; sqrt 2f
#guard f32.add 0x3DCCCCCD 0x3E4CCCCD == 0x3E99999A
#guard f32.div 0x3F800000 0x40400000 == 0x3EAAAAAB
#guard f32.sqrt 0x40000000 == 0x3FB504F3
-- f64 → f32: 0.1 rounds to 0x3DCCCCCD; ties to even: 1 + 2^-24 → 1, 1 + 3·2^-24 → 1 + 2^-22
#guard FFmt.trunc 0x3FB999999999999A == 0x3DCCCCCD
#guard FFmt.trunc 0x3FF0000010000000 == 0x3F800000
#guard FFmt.trunc 0x3FF0000030000000 == 0x3F800002
-- f64 → f32 subnormal boundary: 2^-149 is the smallest subnormal, 2^-150 ties to 0,
-- overflow to infinity
#guard FFmt.trunc 0x36A0000000000000 == 0x00000001
#guard FFmt.trunc 0x3690000000000000 == 0x00000000
#guard FFmt.trunc 0x47F0000000000000 == 0x7F800000
-- f32 → f64 is exact
#guard FFmt.ext 0x3DCCCCCD == 0x3FB99999A0000000
#guard FFmt.ext 0x00000001 == 0x36A0000000000000

/-! ## Float → integer (saturating, NaN → 0) and comparisons -/

#guard f64.toIntSat .i32 0x41E0000000000000 == 0x7FFFFFFF        -- 2^31 saturates
#guard f64.toIntSat .i32 0xC1E0000000000000 == 0x80000000        -- -2^31 is exact
#guard f64.toIntSat .i32 0x7FF8000000000000 == 0                 -- NaN
#guard f64.toIntSat .u8 0xC000000000000000 == 0                  -- -2 saturates at 0
#guard f64.toIntSat .i64 0xFFF0000000000000 == 0x8000000000000000 -- -inf
#guard f64.toIntSat .i32 0xC00C000000000000 == 0xFFFFFFFD        -- -3.5 → -3
#guard (match f64.toIntTrunc 0x7FF0000000000000 with | .error _ => true | .ok _ => false)
#guard f64.cmp .eq 0x8000000000000000 0x0000000000000000
#guard !f64.cmp .lt 0x8000000000000000 0x0000000000000000
#guard f64.cmp .ne 0x7FF8000000000000 0x7FF8000000000000
#guard !f64.cmp .eq 0x7FF8000000000000 0x7FF8000000000000
#guard f64.cmp .lt 0xFFF0000000000000 0x8000000000000001
#guard f64.unordered 0x7FF8000000000000 0

/-! ## Fixed-width integers -/

#guard okEq (IntWidth.u8.binop .add 200 100) 44
#guard (match IntWidth.u8.binop .addChecked 200 100 with | .error _ => true | .ok _ => false)
#guard (match IntWidth.i32.binop .div 0x80000000 0xFFFFFFFF with
  | .error m => m == "signed division overflow" | .ok _ => false)
#guard (match IntWidth.i32.binop .rem 5 0 with | .error m => m == "division by zero" | .ok _ => false)
#guard okEq (IntWidth.i32.binop .div 0xFFFFFFF9 2) 0xFFFFFFFD      -- -7 / 2 = -3 (truncation)
#guard okEq (IntWidth.i32.binop .rem 0xFFFFFFF9 2) 0xFFFFFFFF      -- -7 % 2 = -1
#guard okEq (IntWidth.i32.binop .shr 0xFFFFFFF9 1) 0xFFFFFFFC      -- arithmetic shift
#guard okEq (IntWidth.u32.binop .shr 0xFFFFFFF9 1) 0x7FFFFFFC      -- logical shift
#guard okEq (IntWidth.u8.binop .shl 0x81 1) 0x02
#guard (match IntWidth.u8.binop .shl 0x81 8 with | .error _ => true | .ok _ => false)
#guard IntWidth.conv .i32 .i64 0xFFFFFFFF == 0xFFFFFFFFFFFFFFFF   -- sext
#guard IntWidth.conv .u32 .i64 0xFFFFFFFF == 0xFFFFFFFF           -- zext
#guard IntWidth.conv .i64 .u8 0x1234 == 0x34                      -- trunc
#guard IntWidth.u8.unop .not 0x0F == 0xF0
#guard IntWidth.i32.unop .neg 0x80000000 == 0x80000000           -- wraps
#guard IntWidth.i32.cmp .lt 0xFFFFFFFF 0 && !IntWidth.u32.cmp .lt 0xFFFFFFFF 0

/-! ## Byte buffers and the kernel interface -/

#guard leRead [0x78, 0x56, 0x34, 0x12] == 0x12345678
#guard leWrite 4 0x12345678 == [0x78, 0x56, 0x34, 0x12]
#guard (match Prim.eval (.bytesGet (.int .u32)) [.bytes (.ofBytes [1, 0x78, 0x56, 0x34, 0x12]), .int 1] with
  | .ok (.u32 v) => v == 0x12345678 | _ => false)
#guard (match Prim.eval (.bytesGet (.int .u32)) [.bytes (.ofBytes [1, 2, 3]), .int 0] with
  | .error m => m == bytesOob | _ => false)
#guard (match Prim.eval (.bytesSet (.float .f32)) [.bytes (.ofBytes [0, 0, 0, 0, 0]), .int 1, .f32 0x3F800000] with
  | .ok (.bytes b) => b.bytes == [0, 0, 0, 0x80, 0x3F] | _ => false)
#guard (match Prim.eval .bytesSlice [.bytes (.ofBytes [1, 2, 3, 4]), .int 1, .int 2] with
  | .ok (.bytes b) => b.bytes == [2, 3] | _ => false)
#guard (match Prim.eval (.fBin .add .f64) [.f64 0x3FB999999999999A, .f64 0x3FC999999999999A] with
  | .ok (.f64 v) => v == 0x3FD3333333333334 | _ => false)
#guard (match Prim.eval (.iBin .mul .i64) [.i64 0x7FFFFFFFFFFFFFFF, .i64 2] with
  | .ok (.i64 v) => v == 0xFFFFFFFFFFFFFFFE | _ => false)
#guard (match Prim.eval (.callForeign "libm.sinf" [.f32] .f32) [.f32 0] with
  | .error m => m == foreignCallMsg "libm.sinf" | _ => false)

end Noema.NumVectors
