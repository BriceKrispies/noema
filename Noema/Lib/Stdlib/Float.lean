import Noema.Lib.Stdlib.Core
/-!
# The standard library: `f64` functions (WG-6706)

The kernel's `f64` operations are the correctly rounded IEEE 754 binary64 operations (`+ - * /`, `sqrt`, comparisons,
conversions, bit casts): every target computes them bit-identically. Functions that IEEE 754 does not require to be
correctly rounded (`sin`, `exp`, `pow`, ...) differ between platform math libraries, so the library does not call a
platform function for them: each is a Noema definition built only from those correctly rounded operations, with no
fused multiply-add, so its result is fixed by the definition and every target that runs the definition gets the same
bits (ADR-1160's float rule: one IEEE operation per step).

The definitions are a transcription, operation for operation and in the same order, of the pure-Rust `libm` crate
(0.2.16, itself a port of FreeBSD/musl `fdlibm`): Eidovra's numerics contract (contracts §10 rule 3) names that crate
as the source of its transcendental functions, so these definitions return the bits that crate returns.

* exact functions: `std.f64.floor`, `ceil`, `trunc`, `round` (half away from zero), `round_half_even`, `fract`,
  `copysign`, `is_finite`, `scalbn` (`x * 2^n`, `n : int`), `pow2` (`2^n`);
* `std.f64.powi x n` (`f64 -> int -> f64`, the `f64.pow` of `mechanical-forms.md` section 2): the left-to-right product
  of `n` IEEE multiplies, `((1.0 * x) * x) ... * x`, each rounded once, `1.0` for `n = 0`; a negative `n` fails with
  `std.f64.powi: negative exponent` rather than return a value (the specification defines no negative power);
* `std.f64.exp`, `ln`, `sin`, `cos`, `tan`, `atan`, `atan2`, `acos`, `asin`, `pow`, `hypot` is not provided;
* `sin`, `cos` and `tan` reduce their argument with `libm`'s `rem_pio2` for `|x| < 2^20 * pi/2`; a larger finite
  argument takes the Payne-Hanek reduction (`std.f64.rem_pio2_large`), done in exact integer arithmetic on a 1280-bit
  `2/pi`: the quadrant is `n mod 8` and `y0 + y1` is the remainder rounded to a float pair.

The definitions are written with a small typed layer over the builder (`FE` floats, `IE` integers, `PE` booleans), so
that each line reads like the `libm` source it transcribes. Bit fields are read through the unbounded `int`: the high
and low 32-bit words of a float are `bits div 2^32` and `bits mod 2^32`, and `x >> s` on a word is a floor division by
`2^s`.
-/
namespace Noema.Stdlib

open Noema Noema.Regex.Dsl

/-! ## A typed layer for transcription -/

structure FE where b : B
structure IE where b : B
structure PE where b : B
/-- Any other value (a tuple). -/
structure XE where b : B

class Wr (α : Type) where
  toB : α → B
  ofB : B → α

instance : Wr FE := ⟨FE.b, FE.mk⟩
instance : Wr IE := ⟨IE.b, IE.mk⟩
instance : Wr PE := ⟨PE.b, PE.mk⟩
instance : Wr XE := ⟨XE.b, XE.mk⟩

instance : Add FE := ⟨fun x y => ⟨fadd x.b y.b⟩⟩
instance : Sub FE := ⟨fun x y => ⟨fsub x.b y.b⟩⟩
instance : Mul FE := ⟨fun x y => ⟨fmul x.b y.b⟩⟩
instance : Div FE := ⟨fun x y => ⟨fdiv x.b y.b⟩⟩
instance : Neg FE := ⟨fun x => ⟨fneg x.b⟩⟩

instance : Add IE := ⟨fun x y => ⟨addB x.b y.b⟩⟩
instance : Sub IE := ⟨fun x y => ⟨subB x.b y.b⟩⟩
instance : Mul IE := ⟨fun x y => ⟨mulB x.b y.b⟩⟩
instance : Neg IE := ⟨fun x => ⟨negB x.b⟩⟩
instance : OfNat IE n := ⟨⟨intB n⟩⟩

/-- A float constant by its bit pattern. -/
def kf (bits : UInt64) : FE := ⟨fB bits⟩
def f0 : FE := kf 0
def f1 : FE := kf 0x3FF0000000000000
def f2 : FE := kf 0x4000000000000000
def fhalf : FE := kf 0x3FE0000000000000

def FE.lt (x y : FE) : PE := ⟨flt x.b y.b⟩
def FE.le (x y : FE) : PE := ⟨fle x.b y.b⟩
def FE.gt (x y : FE) : PE := ⟨flt y.b x.b⟩
def FE.ge (x y : FE) : PE := ⟨fle y.b x.b⟩
def FE.eq (x y : FE) : PE := ⟨feq x.b y.b⟩
def FE.isNan (x : FE) : PE := ⟨fnan x.b⟩
def FE.abs (x : FE) : FE := ⟨fabs x.b⟩
def FE.sqrt (x : FE) : FE := ⟨fsqrt x.b⟩

def IE.lt (x y : IE) : PE := ⟨ltB x.b y.b⟩
def IE.le (x y : IE) : PE := ⟨leB x.b y.b⟩
def IE.gt (x y : IE) : PE := ⟨ltB y.b x.b⟩
def IE.ge (x y : IE) : PE := ⟨leB y.b x.b⟩
def IE.eq (x y : IE) : PE := ⟨eqB x.b y.b⟩
def IE.ne (x y : IE) : PE := ⟨neB x.b y.b⟩
/-- Floor division by a positive constant (the kernel's division is Euclidean). -/
def IE.dv (x : IE) (n : Int) : IE := ⟨divB x.b (intB n)⟩
/-- The non-negative remainder by a positive constant: the low bits of the two's-complement form. -/
def IE.md (x : IE) (n : Int) : IE := ⟨modB x.b (intB n)⟩
/-- `2^n` for a run-time `n >= 0`. -/
def ipow2 (n : IE) : IE := ⟨callT "std.int.pow2" [] [n.b]⟩

def PE.and (p q : PE) : PE := ⟨andB p.b q.b⟩
def PE.or (p q : PE) : PE := ⟨orB p.b q.b⟩
def PE.not (p : PE) : PE := ⟨notB p.b⟩

/-- `if c then t else e`. -/
def sel {α : Type} [Wr α] (c : PE) (t e : α) : α := Wr.ofB (iteB c.b (Wr.toB t) (Wr.toB e))
/-- Bind a value once (`let`). -/
def lv {α β : Type} [Wr α] [Wr β] (v : α) (k : α → β) : β := Wr.ofB (letB (Wr.toB v) fun x => Wr.toB (k (Wr.ofB x)))

def two32 : Int := 4294967296

/-- The bit pattern as an `int` in `[0, 2^64)`. -/
def fbitsI (x : FE) : IE := ⟨toIntB .u64 (fbits x.b)⟩
/-- The float of a bit pattern in `[0, 2^64)`. -/
def ofBitsI (i : IE) : FE := ⟨fofbits (ofIntB .u64 i.b)⟩
/-- High word, unsigned. -/
def hiU (x : FE) : IE := (fbitsI x).dv two32
/-- High word, read as a signed 32-bit integer. -/
def hiS (x : FE) : IE := lv (hiU x) fun h => sel (h.ge 2147483648) (h - ⟨intB two32⟩) h
/-- Low word, unsigned. -/
def loU (x : FE) : IE := (fbitsI x).md two32
/-- The float with high word `h` (taken mod `2^32`) and low word `l`. -/
def words (h l : IE) : FE := ofBitsI (h.md two32 * ⟨intB two32⟩ + l)
/-- `x` with its low word cleared. -/
def zeroLow (x : FE) : FE := words (hiU x) 0
/-- `x` with its high word replaced. -/
def setHigh (x : FE) (h : IE) : FE := words h (loU x)
/-- The exact float of a small integer. -/
def toF (i : IE) : FE := ⟨fofInt i.b⟩
/-- Truncation toward zero (the operand is finite). -/
def truncI (x : FE) : IE := ⟨ftoInt x.b⟩

def callF (d : DefId) (args : List B) : FE := ⟨callT d [] args⟩

def f1def (body : FE → FE) : DefDecl := gdef 0 [.f64] .f64 (a1 fun x => (body ⟨x⟩).b)
def f2def (body : FE → FE → FE) : DefDecl := gdef 0 [.f64, .f64] .f64 (a2 fun x y => (body ⟨x⟩ ⟨y⟩).b)

/-! ## Exact functions -/

/-- `x` has its sign bit set. -/
def signBit (x : FE) : PE := (fbitsI x).ge 9223372036854775808

/-- The float of the integer `r` produced from `x`, keeping the sign of `x` for a zero result (IEEE `floor`,
`ceil`, `trunc` and `roundToIntegral` return `-0` for a negative argument that rounds to zero). -/
def intLike (x : FE) (r : IE) : FE := sel (r.eq 0) (sel (signBit x) (-f0) f0) (toF r)

/-- `|x| < 2^52` and `x` is not NaN: the only floats that may have a fractional part. -/
def hasFrac (x : FE) : PE := x.abs.lt (kf 0x4330000000000000)

def truncDef : DefDecl := f1def fun x => sel (hasFrac x) (intLike x (truncI x)) x
def floorDef : DefDecl := f1def fun x =>
  sel (hasFrac x) (lv (truncI x) fun t => intLike x (sel (x.lt (toF t)) (t - 1) t)) x
def ceilDef : DefDecl := f1def fun x =>
  sel (hasFrac x) (lv (truncI x) fun t => intLike x (sel (x.gt (toF t)) (t + 1) t)) x
/-- Round to nearest, ties away from zero. -/
def roundDef : DefDecl := f1def fun x =>
  sel (hasFrac x) (lv (truncI x) fun t => lv ((x - toF t).abs) fun fr =>
    intLike x (sel (fr.ge fhalf) (sel (signBit x) (t - 1) (t + 1)) t)) x
/-- Round to nearest, ties to even (IEEE `roundToIntegralTiesToEven`). -/
def roundEvenDef : DefDecl := f1def fun x =>
  sel (hasFrac x) (lv (truncI x) fun t => lv ((x - toF t).abs) fun fr =>
    lv (sel (signBit x) (t - 1) (t + 1)) fun away =>
    intLike x (sel (fr.gt fhalf) away (sel (fr.eq fhalf) (sel ((t.md 2).eq 0) t away) t))) x
/-- `x - floor(x)` (exact). -/
def fractDef : DefDecl := f1def fun x => x - callF "std.f64.floor" [x.b]
def copysignDef : DefDecl := f2def fun x y => sel (signBit y) (-(x.abs)) x.abs
def isFiniteDef : DefDecl := gdef 0 [.f64] .bool (a1 fun x => (FE.abs ⟨x⟩).le (kf 0x7FEFFFFFFFFFFFFF) |>.b)

/-- `libm`'s `scalbn(x, n)`: `x * 2^n` with the result rounded once (prescaling keeps the scale representable). -/
def scalbnDef : DefDecl :=
  gdef 0 [.f64, .int] .f64 (a2 fun x0 n0 =>
    let fin (x : FE) (n : IE) : FE := x * words ((n + 1023) * ⟨intB 1048576⟩) 0
    let x : FE := ⟨x0⟩
    let n : IE := ⟨n0⟩
    let big := kf 0x7FE0000000000000   -- 2^1023
    let small := kf 0x0360000000000000  -- 2^-1022 * 2^53 = 2^-969
    (sel (n.gt 1023)
      (lv (x * big) fun x1 => lv (n - 1023) fun n1 =>
        sel (n1.gt 1023) (lv (x1 * big) fun x2 => lv (n1 - 1023) fun n2 => fin x2 (sel (n2.gt 1023) 1023 n2))
          (fin x1 n1))
      (sel (n.lt (-1022))
        (lv (x * small) fun x1 => lv (n + 969) fun n1 =>
          sel (n1.lt (-1022)) (lv (x1 * small) fun x2 => lv (n1 + 969) fun n2 => fin x2 (sel (n2.lt (-1022)) (-1022) n2))
            (fin x1 n1))
        (fin x n))).b)

def pow2Fdef : DefDecl := gdef 0 [.int] .f64 (a1 fun n => callT "std.f64.scalbn" [] [(f1).b, n])

/-! ## exp, ln -/

def expDef : DefDecl := f1def fun x =>
  lv (hiU x) fun hx0 => lv (hx0.dv 2147483648) fun sign => lv (hx0.md 2147483648) fun hx =>
  sel x.isNan x <| sel (x.gt (kf 0x40862E42FEFA39EF)) (x * kf 0x7FE0000000000000) <|
  sel (x.lt (kf 0xC0874910D52D3051)) f0 <|
  let tail (k : IE) (hi lo x : FE) : FE :=
    lv (x * x) fun xx =>
    lv (x - xx * (kf 0x3FC555555555553E + xx * (kf 0xBF66C16C16BEBD93 + xx * (kf 0x3F11566AAF25DE2C
        + xx * (kf 0xBEBBBD41C5D26BF1 + xx * kf 0x3E66376972BEA4D0))))) fun c =>
    lv (f1 + (x * c / (f2 - c) - lo + hi)) fun y =>
    sel (k.eq 0) y (callF "std.f64.scalbn" [y.b, k.b])
  sel (hx.gt 0x3fd62e42)
    (lv (sel (hx.ge 0x3ff0a2b2)
          (truncI (kf 0x3FF71547652B82FE * x + sel (sign.eq 0) fhalf (-fhalf)))
          (1 - sign - sign)) fun k =>
      lv (x - toF k * kf 0x3FE62E42FEE00000) fun hi => lv (toF k * kf 0x3DEA39EF35793C76) fun lo =>
      tail k hi lo (hi - lo))
    (sel (hx.gt 0x3e300000) (tail 0 x f0 x) (f1 + x))

/-- `ln` on a positive normal `x`, with `k` the exponent already removed. -/
def lnCoreDef : DefDecl :=
  gdef 0 [.f64, .int] .f64 (a2 fun x0 k0 =>
    let x : FE := ⟨x0⟩
    let k0 : IE := ⟨k0⟩
    (lv (fbitsI x) fun ui => lv (ui.dv two32 + (0x3ff00000 - 0x3fe6a09e)) fun hx =>
    lv (k0 + (hx.dv 1048576 - 0x3ff)) fun k =>
    lv ((hx.md 1048576) + 0x3fe6a09e) fun hx2 =>
    lv (words hx2 (ui.md two32)) fun x =>
    lv (x - f1) fun f => lv (fhalf * f * f) fun hfsq => lv (f / (f2 + f)) fun s => lv (s * s) fun z => lv (z * z) fun w =>
    lv (w * (kf 0x3FD999999997FA04 + w * (kf 0x3FCC71C51D8E78AF + w * kf 0x3FC39A09D078C69F))) fun t1 =>
    lv (z * (kf 0x3FE5555555555593 + w * (kf 0x3FD2492494229359 + w * (kf 0x3FC7466496CB03DE + w * kf 0x3FC2F112DF3E5244)))) fun t2 =>
    lv (t2 + t1) fun r => lv (toF k) fun dk =>
    s * (hfsq + r) + dk * kf 0x3DEA39EF35793C76 - hfsq + f + dk * kf 0x3FE62E42FEE00000).b)

def lnDef : DefDecl := f1def fun x =>
  lv (fbitsI x) fun ui => lv (ui.dv two32) fun hx =>
  sel ((hx.lt 0x00100000).or (hx.ge 2147483648))
    (sel ((ui.md 9223372036854775808).eq 0) ((-f1) / (x * x))
      (sel (hx.ge 2147483648) ((x - x) / f0)
        (callF "std.f64.ln_core" [(x * kf 0x4350000000000000).b, (intB (-54))])))
    (sel (hx.ge 0x7ff00000) x
      (sel ((hx.eq 0x3ff00000).and ((ui.md two32).eq 0)) f0
        (callF "std.f64.ln_core" [x.b, intB 0])))

/-! ## Trigonometric functions -/

def kSinDef : DefDecl :=
  gdef 0 [.f64, .f64, .int] .f64 (a3 fun x y iy =>
    let x : FE := ⟨x⟩
    let y : FE := ⟨y⟩
    (lv (x * x) fun z => lv (z * z) fun w =>
    lv (kf 0x3F8111111110F8A6 + z * (kf 0xBF2A01A019C161D5 + z * kf 0x3EC71DE357B1FE7D)
        + z * w * (kf 0xBE5AE5E68A2B9CEB + z * kf 0x3DE5D93A5ACFD57C)) fun r =>
    lv (z * x) fun v =>
    sel (IE.eq ⟨iy⟩ 0) (x + v * (kf 0xBFC5555555555549 + z * r))
      (x - ((z * (fhalf * y - v * r) - y) - v * kf 0xBFC5555555555549))).b)

def kCosDef : DefDecl := f2def fun x y =>
  lv (x * x) fun z => lv (z * z) fun w =>
  lv (z * (kf 0x3FA555555555554C + z * (kf 0xBF56C16C16C15177 + z * kf 0x3EFA01A019CB1590))
      + w * w * (kf 0xBE927E4F809C52AD + z * (kf 0x3E21EE9EBDB4B1C4 + z * kf 0xBDA8FAE9BE8838D4))) fun r =>
  lv (fhalf * z) fun hz => lv (f1 - hz) fun w =>
  w + (((f1 - w) - hz) + (z * r - x * y))

def kTanT (i : Nat) : FE := kf (#[0x3FD5555555555563, 0x3FC111111110FE7A, 0x3FABA1BA1BB341FE, 0x3F9664F48406D637,
  0x3F8226E3E96E8493, 0x3F6D6D22C9560328, 0x3F57DBC8FEE08315, 0x3F4344D8F2F26501, 0x3F3026F71A8D1068,
  0x3F147E88A03792A6, 0x3F12B80F32F0A7E9, 0xBEF375CBDB605373, 0x3EFB2A7074BF7AD4].getD i 0)

def kTanDef : DefDecl :=
  gdef 0 [.f64, .f64, .int] .f64 (a3 fun x0 y0 odd =>
    let odd : IE := ⟨odd⟩
    let pio4 := kf 0x3FE921FB54442D18
    let pio4lo := kf 0x3C81A62633145C07
    let xi : FE := ⟨x0⟩
    let yi : FE := ⟨y0⟩
    (lv (hiU xi) fun hx => lv (hx.md 2147483648 |>.ge 0x3FE59428) fun big => lv (hx.ge 2147483648) fun sign =>
    lv (sel big (sel sign ((pio4 - (-xi)) + (pio4lo - (-yi))) ((pio4 - xi) + (pio4lo - yi))) xi) fun x =>
    lv (sel big f0 yi) fun y =>
    lv (x * x) fun z => lv (z * z) fun w =>
    lv (kTanT 1 + w * (kTanT 3 + w * (kTanT 5 + w * (kTanT 7 + w * (kTanT 9 + w * kTanT 11))))) fun r =>
    lv (z * (kTanT 2 + w * (kTanT 4 + w * (kTanT 6 + w * (kTanT 8 + w * (kTanT 10 + w * kTanT 12)))))) fun v =>
    lv (z * x) fun s =>
    lv (y + z * (s * (r + v) + y) + s * kTanT 0) fun r =>
    lv (x + r) fun w =>
    sel big
      (lv (f1 - f2 * toF odd) fun s => lv (s - f2 * (x + (r - w * w / (w + s)))) fun v => sel sign (-v) v)
      (sel (odd.eq 0) w
        (lv (zeroLow w) fun w0 => lv (r - (w0 - x)) fun v => lv ((-f1) / w) fun a => lv (zeroLow a) fun a0 =>
          a0 + a * (f1 + a0 * w0 + a0 * v)))).b)

def tri (n : IE) (y0 y1 : FE) : B := conT (tupId 3) [.int, .f64, .f64] 0 [n.b, y0.b, y1.b]
def triT : Ty := .adt (tupId 3) [.int, .f64, .f64]

def pio2_1 : FE := kf 0x3FF921FB54400000
def pio2_1t : FE := kf 0x3DD0B4611A626331

/-- `libm`'s `rem_pio2` medium case: `x - n*pi/2` in up to three rounds. -/
def remMediumDef : DefDecl :=
  gdef 0 [.f64, .int] triT (a2 fun x0 ix0 =>
    let x : FE := ⟨x0⟩
    let ix : IE := ⟨ix0⟩
    let expOf (y : FE) : IE := ((fbitsI y).dv 4503599627370496).md 2048
    let toInt := kf 0x4338000000000000
    (lv (x * kf 0x3FE45F306DC9C883 + toInt) fun tmp => lv (tmp - toInt) fun fn => lv (truncI fn) fun n =>
    let fin (r w y0 : FE) : XE := ⟨tri n y0 ((r - y0) - w)⟩
    lv (x - fn * pio2_1) fun r => lv (fn * pio2_1t) fun w => lv (r - w) fun y0 =>
    lv (ix.dv 1048576) fun ex =>
    sel ((ex - expOf y0).gt 16)
      (lv r fun t => lv (fn * kf 0x3DD0B4611A600000) fun w => lv (t - w) fun r =>
       lv (fn * kf 0x3BA3198A2E037073 - ((t - r) - w)) fun w => lv (r - w) fun y0 =>
       sel ((ex - expOf y0).gt 49)
         (lv r fun t => lv (fn * kf 0x3BA3198A2E000000) fun w => lv (t - w) fun r =>
          lv (fn * kf 0x397B839A252049C1 - ((t - r) - w)) fun w => lv (r - w) fun y0 => fin r w y0)
         (fin r w y0))
      (fin r w y0)).b)

/-- `2/pi` as a fixed-point integer with 1280 fractional bits (`floor(2^1280 * 2 / pi)`). -/
def twoOverPiBits : Int := 13251790849168942109612193564237285510574518571617059678496723384145870806859859435686276441620781402849332694742024761255273538807538682593506644434241105882616071464297529494277474383182443908304918445910366742700125653237641914110187843538649843155020586987044906594964439354304862046326799620084390378707649808410401539323558882109796595731766708511136152951336230699275587719280157
/-- `pi/2` as a fixed-point integer with 160 fractional bits (`floor(2^160 * pi / 2)`). -/
def piOver2Bits : Int := 2295721403524109460692402599871655564227077512209

def ie (n : Int) : IE := ⟨intB n⟩
def idiv (a b : IE) : IE := ⟨divB a.b b.b⟩
def imod (a b : IE) : IE := ⟨modB a.b b.b⟩
def iabs (a : IE) : IE := sel (a.lt 0) (-a) a
def bitLen (a : IE) : IE := ⟨callT "std.int.bit_length" [] [a.b]⟩
/-- `2^p` as a float, for `p` in the normal range. -/
def pow2F (p : IE) : FE := ofBitsI ((p + ie 1023) * ie 4503599627370496)

/-- `v >= 0` as `m * 2^s` with `m` at most 53 bits, rounded to nearest, ties to even (`s = 0`, `m = v` when `v` is short). -/
def rne53 {α : Type} [Wr α] (v : IE) (k : IE → IE → α) : α :=
  lv (bitLen v) fun l => lv (sel (l.gt 53) (l - 53) 0) fun s => lv (ipow2 s) fun p =>
  lv (idiv v p) fun q => lv (imod v p) fun r => lv (idiv p 2) fun h =>
  lv (sel ((s.gt 0).and ((r.gt h).or ((r.eq h).and ((imod q 2).eq 1)))) (q + 1) q) fun m => k m s

/-- The Payne-Hanek reduction of a finite `|x| >= 2^20 * pi/2`: `x * 2/pi` is formed exactly from the 1280-bit `2/pi`,
which gives the quadrant and the remainder to `2^-250` of a turn; the remainder times `pi/2` (160 bits) is rounded to the
pair `y0 + y1` (`y0` the nearest float, `y1` the nearest float to what is left), and `n` is kept modulo 8 as `libm` does. -/
def remLargeDef : DefDecl :=
  gdef 0 [.f64] triT (a1 fun x0 =>
    let x : FE := ⟨x0⟩
    (lv (fbitsI x.abs) fun bits => lv (bits.dv 4503599627370496) fun e =>
    lv (bits.md 4503599627370496 + ie 4503599627370496) fun mant =>
    lv (ie 1280 - (e - ie 1075)) fun shift => lv (mant * ie twoOverPiBits) fun t =>
    lv (ipow2 shift) fun pw => lv (idiv t pw) fun q => lv (imod t pw) fun f =>
    lv (sel ((f * ie 2).ge pw) (ie 1) (ie 0)) fun up => lv (q + up) fun n =>
    lv (sel (up.eq 1) (f - pw) f) fun d => lv (d * ie piOver2Bits) fun r =>
    lv (shift + ie 160) fun tot =>
    rne53 (iabs r) fun m s => lv (iabs r - m * ipow2 s) fun r2 =>
    rne53 (iabs r2) fun m2 s2 =>
    lv (sel (m.eq 0) f0 (toF m * pow2F (s - tot))) fun y0a =>
    lv (sel (m2.eq 0) f0 (toF m2 * pow2F (s2 - tot))) fun y1a =>
    lv (sel (r2.lt 0) (-y1a) y1a) fun y1b =>
    lv ((r.lt 0).or (signBit x)) fun flip0 => lv ((r.lt 0).and (signBit x)) fun both =>
    lv (sel (flip0.and (PE.not both)) (ie 1) (ie 0)) fun flip =>
    lv (sel (signBit x) (-(n.md 8)) (n.md 8)) fun nn =>
    sel (flip.eq 1) (⟨tri nn (-y0a) (-y1b)⟩ : XE) (⟨tri nn y0a y1b⟩ : XE) : XE).b)

def remPio2Def : DefDecl :=
  gdef 0 [.f64] triT (a1 fun x0 =>
    let x : FE := ⟨x0⟩
    (lv (hiU x) fun h => lv (h.md 2147483648) fun ix => lv (h.ge 2147483648) fun neg =>
    let medium : XE := ⟨callT "std.f64.rem_pio2_medium" [] [x.b, ix.b]⟩
    let step (m : Nat) : XE :=
      let c1 : FE := if m = 1 then pio2_1 else toF (IE.mk (intB m)) * pio2_1
      let ct : FE := if m = 1 then pio2_1t else toF (IE.mk (intB m)) * pio2_1t
      sel neg
        (lv (x + c1) fun z => lv (z + ct) fun y0 => (⟨tri (IE.mk (intB (-(m : Int)))) y0 ((z - y0) + ct)⟩ : XE))
        (lv (x - c1) fun z => lv (z - ct) fun y0 => (⟨tri (IE.mk (intB m)) y0 ((z - y0) - ct)⟩ : XE))
    (sel (ix.le 0x400f6a7a)
      (sel ((ix.md 1048576).eq 0x921fb) medium (sel (ix.le 0x4002d97c) (step 1) (step 2)))
      (sel (ix.le 0x401c463b)
        (sel (ix.le 0x4015fdbc) (sel (ix.eq 0x4012d97c) medium (step 3)) (sel (ix.eq 0x401921fb) medium (step 4)))
        (sel (ix.lt 0x413921fb) medium
          (sel (ix.ge 0x7ff00000) (lv (x - x) fun y => (⟨tri 0 y y⟩ : XE))
            (⟨callT "std.f64.rem_pio2_large" [] [x.b]⟩ : XE))))) : XE).b)

/-- Case on the reduced argument `(n, y0, y1)`. -/
def withRem (x : FE) (k : IE → FE → FE → FE) : FE :=
  ⟨caseB (callT "std.f64.rem_pio2" [] [x.b]) [(3, fun fs => match fs with
    | [n, y0, y1] => (k ⟨n⟩ ⟨y0⟩ ⟨y1⟩).b | _ => failB .f64 "std.arity")]⟩

def kSin (x y : FE) (iy : Int) : FE := callF "std.f64.k_sin" [x.b, y.b, intB iy]
def kCos (x y : FE) : FE := callF "std.f64.k_cos" [x.b, y.b]

def sinDef : DefDecl := f1def fun x =>
  lv ((hiU x).md 2147483648) fun ix =>
  sel (ix.le 0x3fe921fb) (sel (ix.lt 0x3e500000) x (kSin x f0 0)) <|
  sel (ix.ge 0x7ff00000) (x - x) <|
  withRem x fun n y0 y1 => lv (n.md 4) fun q =>
    sel (q.eq 0) (kSin y0 y1 1) (sel (q.eq 1) (kCos y0 y1) (sel (q.eq 2) (-(kSin y0 y1 1)) (-(kCos y0 y1))))

def cosDef : DefDecl := f1def fun x =>
  lv ((hiU x).md 2147483648) fun ix =>
  sel (ix.le 0x3fe921fb) (sel (ix.lt 0x3e46a09e) f1 (kCos x f0)) <|
  sel (ix.ge 0x7ff00000) (x - x) <|
  withRem x fun n y0 y1 => lv (n.md 4) fun q =>
    sel (q.eq 0) (kCos y0 y1) (sel (q.eq 1) (-(kSin y0 y1 1)) (sel (q.eq 2) (-(kCos y0 y1)) (kSin y0 y1 1)))

def tanDef : DefDecl := f1def fun x =>
  lv ((hiU x).md 2147483648) fun ix =>
  sel (ix.le 0x3fe921fb) (sel (ix.lt 0x3e400000) x (callF "std.f64.k_tan" [x.b, f0.b, intB 0])) <|
  sel (ix.ge 0x7ff00000) (x - x) <|
  withRem x fun n y0 y1 => callF "std.f64.k_tan" [y0.b, y1.b, (n.md 2).b]

/-! ## Inverse trigonometric functions -/

def atanHi (i : Nat) : FE := kf (#[0x3FDDAC670561BB4F, 0x3FE921FB54442D18, 0x3FEF730BD281F69B, 0x3FF921FB54442D18].getD i 0)
def atanLo (i : Nat) : FE := kf (#[0x3C7A2B7F222F65E2, 0x3C81A62633145C07, 0x3C7007887AF0CBBD, 0x3C91A62633145C07].getD i 0)
def atanT (i : Nat) : FE := kf (#[0x3FD555555555550D, 0xBFC999999998EBC4, 0x3FC24924920083FF, 0xBFBC71C6FE231671,
  0x3FB745CDC54C206E, 0xBFB3B0F2AF749A6D, 0x3FB10D66A0D03D51, 0xBFADDE2D52DEFD9A, 0x3FA97B4B24760DEB,
  0xBFA2B4442C6A6C2F, 0x3F90AD3AE322DA11].getD i 0)

/-- `x * (s1 + s2)` of `libm`'s `atan`. -/
def atanPolyDef : DefDecl := f1def fun x =>
  lv (x * x) fun z => lv (z * z) fun w =>
  lv (z * (atanT 0 + w * (atanT 2 + w * (atanT 4 + w * (atanT 6 + w * (atanT 8 + w * atanT 10)))))) fun s1 =>
  lv (w * (atanT 1 + w * (atanT 3 + w * (atanT 5 + w * (atanT 7 + w * atanT 9))))) fun s2 =>
  x * (s1 + s2)

def atanDef : DefDecl := f1def fun x =>
  lv (hiU x) fun h => lv (h.ge 2147483648) fun sign => lv (h.md 2147483648) fun ix =>
  let poly (x : FE) : FE := callF "std.f64.atan_poly" [x.b]
  let signed (z : FE) : FE := lv z fun z => sel sign (-z) z
  sel (ix.ge 0x44100000) (sel x.isNan x (signed (atanHi 3 + kf 0x0000000003800000))) <|
  sel (ix.lt 0x3fdc0000) (sel (ix.lt 0x3e400000) x (x - poly x)) <|
  let red (id : Nat) (x : FE) : FE := lv x fun x => signed (atanHi id - ((poly x - atanLo id) - x))
  lv x.abs fun x =>
  sel (ix.lt 0x3ff30000)
    (sel (ix.lt 0x3fe60000) (red 0 ((f2 * x - f1) / (f2 + x))) (red 1 ((x - f1) / (x + f1))))
    (sel (ix.lt 0x40038000) (red 2 ((x - kf 0x3FF8000000000000) / (f1 + kf 0x3FF8000000000000 * x)))
      (red 3 ((-f1) / x)))

def atan2Def : DefDecl := f2def fun y x =>
  let pi := kf 0x400921FB54442D18
  let piLo := kf 0x3CA1A62633145C07
  sel (x.isNan.or y.isNan) (x + y) <|
  lv (hiU x) fun hx => lv (loU x) fun lx => lv (hiU y) fun hy => lv (loU y) fun ly =>
  sel ((hx.eq 0x3ff00000).and (lx.eq 0)) (callF "std.f64.atan" [y.b]) <|
  lv (hy.dv 2147483648 + (hx.dv 2147483648) * 2) fun m =>
  lv (hx.md 2147483648) fun ix => lv (hy.md 2147483648) fun iy =>
  let byM (a b c d : FE) : FE := sel (m.eq 0) a (sel (m.eq 1) b (sel (m.eq 2) c d))
  let halfPi : FE := sel ((m.md 2).eq 1) ((-pi) / f2) (pi / f2)
  sel ((iy.eq 0).and (ly.eq 0)) (byM y y pi (-pi)) <|
  sel ((ix.eq 0).and (lx.eq 0)) halfPi <|
  sel (ix.eq 0x7ff00000)
    (sel (iy.eq 0x7ff00000)
      (byM (pi / kf 0x4010000000000000) ((-pi) / kf 0x4010000000000000)
        (kf 0x4008000000000000 * pi / kf 0x4010000000000000) ((-kf 0x4008000000000000) * pi / kf 0x4010000000000000))
      (byM f0 (-f0) pi (-pi))) <|
  sel ((IE.lt (ix + 67108864) iy).or (iy.eq 0x7ff00000)) halfPi <|
  lv (sel ((m.ge 2).and (IE.lt (iy + 67108864) ix)) f0 (callF "std.f64.atan" [(y / x).abs.b])) fun z =>
  byM z (-z) (pi - (z - piLo)) ((z - piLo) - pi)

def acosR (z : FE) : FE :=
  lv z fun z =>
  lv (z * (kf 0x3FC5555555555555 + z * (kf 0xBFD4D61203EB6F7D + z * (kf 0x3FC9C1550E884455 + z * (kf 0xBFA48228B5688F3B
      + z * (kf 0x3F49EFE07501B288 + z * kf 0x3F023DE10DFDF709)))))) fun p =>
  lv (f1 + z * (kf 0xC0033A271C8A2D4B + z * (kf 0x40002AE59C598AC8 + z * (kf 0xBFE6066C1B8D0159 + z * kf 0x3FB3B8C5B12E9282)))) fun q =>
  p / q

def acosDef : DefDecl := f1def fun x =>
  let pio2Hi := kf 0x3FF921FB54442D18
  let pio2Lo := kf 0x3C91A62633145C07
  let tiny := kf 0x3870000000000000
  lv (hiU x) fun hx => lv (hx.md 2147483648) fun ix =>
  sel (ix.ge 0x3ff00000)
    (sel ((ix.eq 0x3ff00000).and ((loU x).eq 0)) (sel (hx.ge 2147483648) (f2 * pio2Hi + tiny) f0) (f0 / (x - x))) <|
  sel (ix.lt 0x3fe00000) (sel (ix.le 0x3c600000) (pio2Hi + tiny) (pio2Hi - (x - (pio2Lo - x * acosR (x * x))))) <|
  sel (hx.ge 2147483648)
    (lv ((f1 + x) * fhalf) fun z => lv z.sqrt fun s => lv (acosR z * s - pio2Lo) fun w => f2 * (pio2Hi - (s + w)))
    (lv ((f1 - x) * fhalf) fun z => lv z.sqrt fun s => lv (zeroLow s) fun df =>
      lv ((z - df * df) / (s + df)) fun c => lv (acosR z * s + c) fun w => f2 * (df + w))

/-! ## pow -/

def powHuge : FE := kf 0x7E37E43C8800759C
def powTiny : FE := kf 0x01A56E1FC2F8F359

/-- The second half of `libm`'s `pow`: `s * 2^(y * (t1 + t2))` from the split logarithm `t1 + t2` of `|x|`. -/
def powTailDef : DefDecl :=
  gdef 0 [.f64, .f64, .f64, .f64] .f64 (a4 fun y t1 t2 s =>
    let y : FE := ⟨y⟩
    let t1 : FE := ⟨t1⟩
    let t2 : FE := ⟨t2⟩
    let s : FE := ⟨s⟩
    let ovt := kf 0x3C971547652B82FE
    (lv (zeroLow y) fun y1 => lv ((y - y1) * t1 + y * t2) fun pl => lv (y1 * t1) fun ph0 => lv (pl + ph0) fun z =>
    lv (hiS z) fun j => lv (loU z) fun i =>
    sel ((j.ge 0x40900000).and ((((j - 0x40900000).ne 0).or (i.ne 0)).or ((pl + ovt).gt (z - ph0))))
      (s * powHuge * powHuge) <|
    sel ((j.lt 0x40900000).and (((j.md 2147483648).ge 0x4090cc00).and
          ((((j.md two32).ne 0xc090cc00).or (i.ne 0)).or (pl.le (z - ph0)))))
      (s * powTiny * powTiny) <|
    lv (j.md 2147483648) fun ii => lv ((ii.dv 1048576) - 0x3ff) fun k =>
    lv (ii.gt 0x3fe00000) fun scaled =>
    -- only when `scaled` (then `k >= -1`): n = j + (0x100000 >> (k+1)) and its new exponent kA
    let nAof : IE := j + IE.mk (divB (intB 1048576) (ipow2 (k + 1)).b)
    let kAof (nA : IE) : IE := (nA.md 2147483648).dv 1048576 - 0x3ff
    lv (sel scaled (lv nAof fun nA => lv (kAof nA) fun kA =>
          lv (IE.mk (divB ((nA.md 1048576) + 1048576).b (ipow2 (20 - kA)).b)) fun nB => sel (j.lt 0) (-nB) nB) (0 : IE)) fun n =>
    lv (sel scaled (lv nAof fun nA => lv (kAof nA) fun kA =>
          ph0 - words (nA - IE.mk (modB nA.b (ipow2 (20 - kA)).b)) 0) ph0) fun ph =>
    lv (zeroLow (pl + ph)) fun t => lv (t * kf 0x3FE62E4300000000) fun u =>
    lv ((pl - (t - ph)) * kf 0x3FE62E42FEFA39EF + t * kf 0xBE205C610CA86C39) fun v =>
    lv (u + v) fun z => lv (v - (z - u)) fun w => lv (z * z) fun t =>
    lv (z - t * (kf 0x3FC555555555553E + t * (kf 0xBF66C16C16BEBD93 + t * (kf 0x3F11566AAF25DE2C
        + t * (kf 0xBEBBBD41C5D26BF1 + t * kf 0x3E66376972BEA4D0))))) fun t1 =>
    lv ((z * t1) / (t1 - f2) - (w + z * w)) fun r => lv (f1 - (r - z)) fun z =>
    lv (hiS z + n * 1048576) fun j =>
    s * sel ((j.dv 1048576).le 0) (callF "std.f64.scalbn" [z.b, n.b]) (setHigh z j)).b)

def powDefF : DefDecl := f2def fun x y =>
  lv (hiU x) fun hxU => lv (loU x) fun lx => lv (hiU y) fun hyU => lv (loU y) fun ly =>
  lv (hiS x) fun hx => lv (hiS y) fun hy =>
  lv (hxU.md 2147483648) fun ix => lv (hyU.md 2147483648) fun iy =>
  sel ((iy.eq 0).and (ly.eq 0)) f1 <|
  sel ((hx.eq 0x3ff00000).and (lx.eq 0)) f1 <|
  sel ((ix.gt 0x7ff00000).or (((ix.eq 0x7ff00000).and (lx.ne 0)).or ((iy.gt 0x7ff00000).or ((iy.eq 0x7ff00000).and (ly.ne 0)))))
    (x + y) <|
  -- yisint: 0 not an integer, 1 odd, 2 even (only computed for a negative x)
  lv (sel (hx.lt 0)
        (sel (iy.ge 0x43400000) (2 : IE)
          (sel (iy.ge 0x3ff00000)
            (lv ((iy.dv 1048576) - 0x3ff) fun k =>
              sel (k.gt 20)
                (lv (ipow2 (52 - k)) fun p => lv (⟨divB ly.b p.b⟩ : IE) fun j =>
                  sel ((⟨modB ly.b p.b⟩ : IE).eq 0) (2 - j.md 2) 0)
                (sel (ly.eq 0)
                  (lv (ipow2 (20 - k)) fun p => lv (⟨divB iy.b p.b⟩ : IE) fun j =>
                    sel ((⟨modB iy.b p.b⟩ : IE).eq 0) (2 - j.md 2) 0)
                  0))
            0))
        (0 : IE)) fun yisint =>
  sel ((ly.eq 0).and (iy.eq 0x7ff00000))
    (sel ((ix.eq 0x3ff00000).and (lx.eq 0)) f1
      (sel (ix.ge 0x3ff00000) (sel (hy.ge 0) y f0) (sel (hy.ge 0) f0 (-y)))) <|
  sel ((ly.eq 0).and (iy.eq 0x3ff00000)) (sel (hy.ge 0) x (f1 / x)) <|
  sel ((ly.eq 0).and (hy.eq 0x40000000)) (x * x) <|
  sel ((ly.eq 0).and ((hy.eq 0x3fe00000).and (hx.ge 0))) x.sqrt <|
  lv x.abs fun ax =>
  sel ((lx.eq 0).and ((ix.eq 0x7ff00000).or ((ix.eq 0).or (ix.eq 0x3ff00000))))
    (lv (sel (hy.lt 0) (f1 / ax) ax) fun z =>
      sel (hx.lt 0)
        (sel ((ix.eq 0x3ff00000).and (yisint.eq 0)) ((z - z) / (z - z)) (sel (yisint.eq 1) (-z) z))
        z) <|
  sel ((hx.lt 0).and (yisint.eq 0)) ((x - x) / (x - x)) <|
  lv (sel ((hx.lt 0).and (yisint.eq 1)) (-f1) f1) fun s =>
  let tail (t1 t2 : FE) : FE := callF "std.f64.pow_tail" [y.b, t1.b, t2.b, s.b]
  sel (iy.gt 0x41e00000)
    (sel ((iy.gt 0x43f00000).and (ix.le 0x3fefffff)) (sel (hy.lt 0) (powHuge * powHuge) (powTiny * powTiny)) <|
     sel ((iy.gt 0x43f00000).and (ix.ge 0x3ff00000)) (sel (hy.gt 0) (powHuge * powHuge) (powTiny * powTiny)) <|
     sel (ix.lt 0x3fefffff) (sel (hy.lt 0) (s * powHuge * powHuge) (s * powTiny * powTiny)) <|
     sel (ix.gt 0x3ff00000) (sel (hy.gt 0) (s * powHuge * powHuge) (s * powTiny * powTiny)) <|
     lv (ax - f1) fun t =>
     lv ((t * t) * (fhalf - t * (kf 0x3FD5555555555555 - t * kf 0x3FD0000000000000))) fun w =>
     lv (kf 0x3FF7154760000000 * t) fun u => lv (t * kf 0x3E54AE0BF85DDF44 - w * kf 0x3FF71547652B82FE) fun v =>
     lv (zeroLow (u + v)) fun t1 => tail t1 (v - (t1 - u)))
    (lv (ix.lt 0x00100000) fun sub =>
     lv (sel sub (ax * kf 0x4340000000000000) ax) fun ax =>
     lv (sel sub (hiU ax) ix) fun ix =>
     lv ((ix.dv 1048576) - 0x3ff - sel sub 53 0) fun n0 =>
     lv (ix.md 1048576) fun j =>
     lv (j.ge 0xBB67A) fun up =>
     lv (sel (j.le 0x3988E) 0 (sel up 0 1)) fun k =>
     lv (sel up (n0 + 1) n0) fun n =>
     lv (j + 0x3ff00000 - sel up 0x00100000 0) fun ix =>
     lv (setHigh ax ix) fun ax =>
     let bp : FE := sel (k.eq 1) (kf 0x3FF8000000000000) f1
     let dpH : FE := sel (k.eq 1) (kf 0x3FE2B80340000000) f0
     let dpL : FE := sel (k.eq 1) (kf 0x3E4CFDEB43CFD006) f0
     lv (ax - bp) fun u => lv (f1 / (ax + bp)) fun v => lv (u * v) fun ss => lv (zeroLow ss) fun sh =>
     lv (words ((ix.dv 2) + 0x20000000 + 0x00080000 + k * 262144) 0) fun th =>
     lv (ax - (th - bp)) fun tl =>
     lv (v * ((u - sh * th) - sh * tl)) fun sl =>
     lv (ss * ss) fun s2 =>
     lv (s2 * s2 * (kf 0x3FE3333333333303 + s2 * (kf 0x3FDB6DB6DB6FABFF + s2 * (kf 0x3FD55555518F264D
         + s2 * (kf 0x3FD17460A91D4101 + s2 * (kf 0x3FCD864A93C9DB65 + s2 * kf 0x3FCA7E284A454EEF)))))) fun r =>
     lv (r + sl * (sh + ss)) fun r =>
     lv (sh * sh) fun s2 =>
     lv (zeroLow (kf 0x4008000000000000 + s2 + r)) fun th =>
     lv (r - ((th - kf 0x4008000000000000) - s2)) fun tl =>
     lv (sh * th) fun u => lv (sl * th + tl * ss) fun v =>
     lv (zeroLow (u + v)) fun ph => lv (v - (ph - u)) fun pl =>
     lv (kf 0x3FEEC709E0000000 * ph) fun zh =>
     lv (kf 0xBE3E2FE0145B01F5 * ph + pl * kf 0x3FEEC709DC3A03FD + dpL) fun zl =>
     lv (toF n) fun t =>
     lv (zeroLow (((zh + zl) + dpH) + t)) fun t1 =>
     tail t1 (zl - (((t1 - t) - dpH) - zh)))

/-! ## Integer powers (`f64.pow` of mechanical-forms.md section 2) -/

/-- One step of the left-to-right product: `acc * x` with `n` factors still to multiply (each product rounded once).
`n = 0` returns the accumulated product. -/
def powiStepDef : DefDecl :=
  gdef 0 [.f64, .f64, .int] .f64 (a3 fun acc0 x0 n0 =>
    let acc : FE := ⟨acc0⟩
    let x : FE := ⟨x0⟩
    let n : IE := ⟨n0⟩
    (sel (n.eq 0) acc (callF "std.f64.powi_step" [(acc * x).b, x0, (n - 1).b])).b)

/-- `x^n` for `n >= 0` as the left-to-right product `((1.0 * x) * x) ... * x` of `n` factors, `1.0` for `n = 0`.
A negative `n` fails by name: the specification defines the power for non-negative integers only. -/
def powiDef : DefDecl :=
  gdef 0 [.f64, .int] .f64 (a2 fun x n =>
    iteB (ltB n (intB 0)) (failB .f64 "std.f64.powi: negative exponent")
      (callT "std.f64.powi_step" [] [f1.b, x, n]))

/-! ## The library part -/

def floatDefs : List (DefId × DefDecl) := [
  ("std.f64.trunc", truncDef), ("std.f64.floor", floorDef), ("std.f64.ceil", ceilDef), ("std.f64.round", roundDef),
  ("std.f64.round_half_even", roundEvenDef), ("std.f64.fract", fractDef), ("std.f64.copysign", copysignDef),
  ("std.f64.is_finite", isFiniteDef), ("std.f64.scalbn", scalbnDef), ("std.f64.pow2", pow2Fdef),
  ("std.f64.exp", expDef), ("std.f64.ln_core", lnCoreDef), ("std.f64.ln", lnDef),
  ("std.f64.k_sin", kSinDef), ("std.f64.k_cos", kCosDef), ("std.f64.k_tan", kTanDef),
  ("std.f64.rem_pio2_medium", remMediumDef), ("std.f64.rem_pio2_large", remLargeDef), ("std.f64.rem_pio2", remPio2Def),
  ("std.f64.sin", sinDef), ("std.f64.cos", cosDef), ("std.f64.tan", tanDef),
  ("std.f64.atan_poly", atanPolyDef), ("std.f64.atan", atanDef), ("std.f64.atan2", atan2Def),
  ("std.f64.acos", acosDef), ("std.f64.pow_tail", powTailDef), ("std.f64.pow", powDefF),
  ("std.f64.powi_step", powiStepDef), ("std.f64.powi", powiDef)]

end Noema.Stdlib
