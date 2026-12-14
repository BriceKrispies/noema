import NoemaTests.NativeTest
import NoemaShell.NativeRun
/-!
# The C backend's agreement corpus (WG-6285)

The cases `NoemaTests.CBackendTest` runs against the reference machine, in addition to the native
differential cases (`NativeTest.cases`).  Each is a snapshot of named Noema terms, run as `main ()`
(or, for `identityCases`, applied to a run-time input).  Groups:

* `floatCases`: IEEE binary64 and binary32 operations, unary operations, fused multiply-add,
  comparisons, the unordered predicate, conversions and saturating float-to-int, over bit-exact
  edge vectors (signed zeros, infinities, NaN payloads, subnormals);
* `intCases`: fixed-width integers (`u8` ... `i128`, signed and unsigned, WG-6416): arithmetic, comparisons, unary operations,
  conversions and the int conversion of every width, over the boundary values of the width;
* `bigCases`: unbounded integers beyond 64 bits, computed in the program;
* `arrayCases`: arrays (fold, map, foldK, mapK, slice, set, out-of-bounds and negative-length
  failures);
* `closureCases`, `adtCases`, `bytesCases`, `textCases`: closures (curried, returned, passed),
  constructors and `case` over several constructors, byte buffers, UTF-8 text and its byte access
  and order (the order of finite-map keys);
* `effectCases`: host effects with and without grants, path refusals, sorted listing, metadata and
  delete, a clock without its grant, console reads at end of input;
* `ingestCases`: ingested Lean (the IR a frontend produces, translated by `Noema.Ingest.translate`):
  `Array.toList` then `List.map`, `Array.mk`, a `match` on `Array` and a `match` on `Int` (WG-6406);
* `failureCases`: checked integer overflow, an explicit `fail` in a closure.

The corpus has 90 cases in all (`cases.length`): 16 native, 74 added here.
-/
open Noema Noema.Compile Noema.Authority Noema.Backend NoemaShell NativeTest

namespace NoemaTests.CBackendCorpus

open N

def mainCase (name : String) (body : NExpr) (cod : Ty) (permitted granted : Policy := [])
    (eff : List EffId := []) (dirs : List String := []) : Case :=
  { name := name, defs := [("main", Ty.fn1 .unit cod eff, N.lam "_u" .unit cod body eff)],
    permitted := permitted, granted := granted, dirs := dirs, expect := "" }

def f64 (b : UInt64) : NExpr := .lit (.f64 b)
def f32 (b : UInt32) : NExpr := .lit (.f32 b)

/-- an array literal built by pushes -/
def arrOf (t : Ty) (xs : List NExpr) : NExpr :=
  xs.foldl (fun acc x => .prim (.arrPush t) [acc, x]) (.prim (.arrEmpty t) [])

def S64 : List UInt64 :=
  [0x3FF8000000000000, 0x3FB999999999999A, 0x4008000000000000, 0, 0x8000000000000000,
   0x7FF0000000000000, 0xFFF0000000000000, 0x7FF8000000000001, 0xFFF8000000000002,
   0x0000000000000001, 0x7FEFFFFFFFFFFFFF, 0xC000000000000000, 0x3FF0000000000000]
def S32 : List UInt32 :=
  [0x3F800000, 0x3DCCCCCD, 0x40400000, 0, 0x80000000, 0x7F800000, 0xFF800000, 0x7FC00001,
   0xFFC00002, 1, 0x7F7FFFFF, 0xC0000000, 0x3F000000]

/-- The operand pairs of the binary float sweeps (WG-6324): one pair per class, so that every class meets
every other class at least once: signed zeros; one and three; the two infinities; the two quiet NaNs
(a payload and the other sign); the smallest subnormal and the largest finite value; zero against the
largest finite value; a quiet NaN against itself.  Each pair is bit-exact. -/
def FP64 : List (UInt64 × UInt64) :=
  [ (0, 0x8000000000000000), (0x3FF0000000000000, 0x4008000000000000),
    (0x7FF0000000000000, 0xFFF0000000000000), (0x7FF8000000000001, 0xFFF8000000000002),
    (0x0000000000000001, 0x7FEFFFFFFFFFFFFF), (0, 0x7FEFFFFFFFFFFFFF), (0x7FF8000000000001, 0x7FF8000000000001) ]
def FP32 : List (UInt32 × UInt32) :=
  [ (0, 0x80000000), (0x3F800000, 0x40400000),
    (0x7F800000, 0xFF800000), (0x7FC00001, 0xFFC00002),
    (1, 0x7F7FFFFF), (0, 0x7F7FFFFF), (0x7FC00001, 0x7FC00001) ]

def fbin : List FloatOp := [.add, .sub, .mul, .div, .min, .max]

def floatCases : List Case :=
  [ mainCase "f64 binops" (arrOf .f64 (fbin.flatMap fun op =>
      FP64.map fun (a, b) => .prim (.fBin op .f64) [f64 a, f64 b])) (.array .f64),
    mainCase "f32 binops" (arrOf .f32 (fbin.flatMap fun op =>
      FP32.map fun (a, b) => .prim (.fBin op .f32) [f32 a, f32 b])) (.array .f32),
    mainCase "f64 unary" (arrOf .f64 ([FloatUnOp.neg, .abs, .sqrt].flatMap fun op =>
      S64.map fun a => .prim (.fUn op .f64) [f64 a])) (.array .f64),
    mainCase "f32 unary" (arrOf .f32 ([FloatUnOp.neg, .abs, .sqrt].flatMap fun op =>
      S32.map fun a => .prim (.fUn op .f32) [f32 a])) (.array .f32),
    mainCase "fma" (arrOf .f64 ((S64.take 6).flatMap fun a => (S64.take 5).map fun b =>
      .prim (.fFma .f64) [f64 a, f64 b, f64 0x3FF0000000000000])) (.array .f64),
    mainCase "fcmp" (arrOf .bool ([NumCmp.eq, .ne, .lt, .le, .gt, .ge].flatMap fun c =>
      FP64.map fun (a, b) => .prim (.fCmp c .f64) [f64 a, f64 b])) (.array .bool),
    mainCase "fUno" (arrOf .bool (FP32.map fun (a, b) => .prim (.fUno .f32) [f32 a, f32 b]))
      (.array .bool),
    mainCase "conversions" (arrOf .f64 (S32.map fun a => .prim .fExt [f32 a])) (.array .f64),
    mainCase "fTrunc" (arrOf .f32 (S64.map fun a => .prim .fTrunc [f64 a])) (.array .f32),
    mainCase "fOfInt" (arrOf .f64 ([0, 1, -1, 9007199254740993, 9223372036854775807,
        -9223372036854775808].map fun i => .prim (.fOfInt .f64) [N.int i])) (.array .f64),
    mainCase "fToIntSat i32" (arrOf .i32 ((S64 ++ [0x4000000000000000]).map fun a =>
        .prim (.fToIntSat .f64 .i32) [f64 a])) (.array .i32),
  ]

def arrInts : NExpr := .prim (.arrPush .int) [.prim (.arrPush .int) [.prim (.arrPush .int) [.prim (.arrEmpty .int) [], N.int 1], N.int 2], N.int 3]

/-- reads of several versions of one array -/
def versionReads : List NExpr :=
  [("xs", 0), ("xs", 1), ("ys", 0), ("zs", 3), ("zs", 0), ("ws", 0), ("ws", 1), ("zs", 1), ("xs", 2)].map
    fun (n, i) => NExpr.prim (.arrGet .int) [v n, N.int i]

def arrayCases : List Case :=
  [ mainCase "array fold and map" (.letE "xs" arrInts
      (.prim (.arrFold .int .int) [.prim (.arrMap .int .int) [v "xs", lam "x" .int .int (mul (v "x") (v "x"))],
        N.int 0, lam "acc" .int (Ty.fn1 .int .int) (lam "x" .int .int (add (mul (v "acc") (N.int 10)) (v "x")))]))
      .int,
    mainCase "array get out of bounds fails" (.prim (.arrGet .int) [arrInts, N.int 3]) .int,
    mainCase "array make negative fails" (.prim (.arrLen .int) [.prim (.arrMake .int) [N.int (-1), N.int 0]]) .int,
    mainCase "array slice and set" (.letE "ys" (.prim (.arrSet .int) [arrInts, N.int 0, N.int 9])
      (.prim (.arrGet .int) [.prim (.arrSlice .int) [v "ys", N.int 0, N.int 2], N.int 0])) .int,
    mainCase "array foldK from index" (.prim (.arrFoldK .int .int) [arrInts,
        lam "acc" .int (Ty.fn1 .int .int) (lam "x" .int .int (add (v "acc") (v "x"))), N.int 1, N.int 100]) .int,
    mainCase "array: older versions stay readable after set and push"
      (.letE "xs" arrInts
        (.letE "ys" (.prim (.arrSet .int) [v "xs", N.int 0, N.int 9])
          (.letE "zs" (.prim (.arrPush .int) [v "ys", N.int 4])
            (.letE "ws" (.prim (.arrSet .int) [v "xs", N.int 1, N.int 8])
              (arrOf .int (versionReads ++ ["xs", "ys", "zs", "ws"].map fun n => (NExpr.prim (.arrLen .int) [v n]))))))) (.array .int),
    mainCase "array mapK from index" (.prim (.arrMapK .int .int) [arrInts,
        lam "x" .int .int (mul (v "x") (N.int 2)), N.int 1, arrInts, N.int 7]) (.array .int)
  ]

def fsPermit : Policy := [⟨.fsWrite, .any⟩, ⟨.fsRead, .any⟩, ⟨.fsCreate, .any⟩, ⟨.fsDelete, .any⟩,
  ⟨.fsList, .any⟩, ⟨.fsMeta, .any⟩]
def fsGrantOut : Policy := [⟨.fsWrite, .path ["out"]⟩, ⟨.fsRead, .path ["out"]⟩,
  ⟨.fsCreate, .path ["out"]⟩, ⟨.fsDelete, .path ["out"]⟩, ⟨.fsList, .path ["out"]⟩, ⟨.fsMeta, .path ["out"]⟩]

def fsWr (p d : String) : NExpr := .perform "host.fs.write" (.con FsWriteTy [] 0 [N.str p, N.str d])

def effectCases : List Case :=
  let eff : List EffId := ["host.fs.write"]
  [ mainCase "effect: dotdot refused" (fsWr "out/../x.txt" "a") .unit fsPermit fsGrantOut eff ["out"],
    mainCase "effect: reserved name refused" (fsWr "out/CON.txt" "a") .unit fsPermit fsGrantOut eff ["out"],
    mainCase "effect: sibling prefix refused" (fsWr "outx/f.txt" "a") .unit fsPermit fsGrantOut eff ["out", "outx"],
    mainCase "effect: trailing dot refused" (fsWr "out/a." "a") .unit fsPermit fsGrantOut eff ["out"],
    mainCase "effect: colon refused" (fsWr "out/a:b" "a") .unit fsPermit fsGrantOut eff ["out"],
    mainCase "effect: control character refused" (fsWr "out/a\u0001" "a") .unit fsPermit fsGrantOut eff ["out"],
    mainCase "effect: absolute refused" (fsWr "/out/x.txt" "a") .unit fsPermit fsGrantOut eff ["out"],
    mainCase "effect: superscript device refused" (fsWr "out/COM¹.x" "a") .unit fsPermit fsGrantOut eff ["out"],
    mainCase "effect: space-led name allowed" (fsWr "out/ a.txt" "ok") .unit fsPermit fsGrantOut eff ["out"],
    mainCase "effect: list sorted" (.letE "_1" (fsWr "out/b.txt" "2") (.letE "_2" (fsWr "out/a.txt" "1")
      (.perform "host.fs.list" (N.str "out")))) .str fsPermit fsGrantOut
      ["host.fs.write", "host.fs.list"] ["out"],
    mainCase "effect: write then meta then delete" (.letE "_1" (fsWr "out/m.txt" "12345")
      (.letE "sz" (.perform "host.fs.meta" (N.str "out/m.txt"))
      (.letE "_2" (.perform "host.fs.delete" (N.str "out/m.txt")) (v "sz")))) .int fsPermit fsGrantOut
      ["host.fs.write", "host.fs.meta", "host.fs.delete"] ["out"],
    mainCase "effect: clock denied without grant" (.perform "host.clock.now" N.unit) .int
      [⟨.clock, .unscoped⟩] [] ["host.clock.now"],
    mainCase "effect: console read at end of input" (.perform "host.console.read" N.unit) .str
      [⟨.consoleRead, .unscoped⟩] [⟨.consoleRead, .unscoped⟩] ["host.console.read"]
  ]

namespace IntGroup

def wname : IntWidth → String := IntWidth.name

def bitsOf : IntWidth → Nat := IntWidth.bits

def valsOf : IntWidth → List Nat
  | .u8 => [0, 1, 127, 128, 255]
  | .u16 => [0, 1, 255, 256, 65535]
  | .u32 => [0, 1, 0x7fffffff, 0x80000000, 0xffffffff]
  | .u64 => [0, 1, 0x8000000000000000, 0xffffffffffffffff]
  | .i32 => [0, 1, 0xffffffff, 0x80000000, 0x7fffffff]
  | .i64 => [0, 1, 0xffffffffffffffff, 0x8000000000000000, 0x7fffffffffffffff]
  | .i8 => [0, 1, 0xff, 0x80, 0x7f]
  | .i16 => [0, 1, 0xffff, 0x8000, 0x7fff]
  | .u128 => [0, 1, 0x80000000000000000000000000000000, 0xffffffffffffffffffffffffffffffff]
  | .i128 => [0, 1, 0xffffffffffffffffffffffffffffffff, 0x80000000000000000000000000000000,
      0x7fffffffffffffffffffffffffffffff]

/-- A literal of width `w` with bit pattern `b`. -/
def litOf (w : IntWidth) (b : Nat) : NExpr :=
  match w with
  | .u8 => .lit (.u8 (UInt8.ofNat b)) | .u16 => .lit (.u16 (UInt16.ofNat b))
  | .u32 => .lit (.u32 (UInt32.ofNat b)) | .u64 => .lit (.u64 (UInt64.ofNat b))
  | .i32 => .lit (.i32 (UInt32.ofNat b)) | .i64 => .lit (.i64 (UInt64.ofNat b))
  | .i8 => .lit (.i8 (UInt8.ofNat b)) | .i16 => .lit (.i16 (UInt16.ofNat b))
  | .u128 => .lit (.u128 (UInt64.ofNat b) (UInt64.ofNat (b / 2 ^ 64)))
  | .i128 => .lit (.i128 (UInt64.ofNat b) (UInt64.ofNat (b / 2 ^ 64)))

def signedMin (w : IntWidth) : Nat :=
  match w with
  | .i32 => 0x80000000 | .i64 => 0x8000000000000000 | .i8 => 0x80 | .i16 => 0x8000
  | .i128 => 0x80000000000000000000000000000000 | _ => 0

def isSigned : IntWidth → Bool := IntWidth.signed

def allOps : List IntOp := [.add, .sub, .mul, .div, .rem, .and, .or, .xor, .shl, .shr]

/-- Operand pairs whose operation does not fail (no division by zero, no signed overflow of
division, shift amounts inside the width). -/
def okPair (w : IntWidth) (op : IntOp) (p : Nat × Nat) : Bool :=
  let a := p.1
  let b := p.2
  match op with
  | .div | .rem =>
    !(b == 0) && !(isSigned w && a == signedMin w && b == 2 ^ bitsOf w - 1)
  | .shl | .shr => decide (b < bitsOf w)
  | _ => true

/-- The operand pairs of an integer sweep (WG-6324): one pair per boundary class of the width: zero
against one, the maximum bit pattern against one and one against the maximum, and the signed minimum
(zero when unsigned) against the maximum bit pattern. -/
def intPairs (w : IntWidth) : List (Nat × Nat) :=
  let mx := 2 ^ bitsOf w - 1
  [(0, 1), (mx, 1), (1, mx), (signedMin w, mx)]

def okPairs (w : IntWidth) (op : IntOp) : List (Nat × Nat) :=
  (intPairs w).filter (okPair w op)

def arithCase (w : IntWidth) : Case :=
  let elems : List NExpr := allOps.flatMap fun op =>
    (okPairs w op).map fun (a, b) => .prim (.iBin op w) [litOf w a, litOf w b]
  let arr := elems.foldl (fun acc x => .prim (.arrPush w.ty) [acc, x]) (.prim (.arrEmpty w.ty) [])
  { name := s!"int {wname w} arithmetic", defs := [("main", Ty.fn1 .unit (.array w.ty) [],
      N.lam "_u" .unit (.array w.ty) arr [])], expect := "" }

def cmpCase (w : IntWidth) : Case :=
  let cmps := [NumCmp.eq, .ne, .lt, .le, .gt, .ge]
  let elems : List NExpr := cmps.flatMap fun c =>
    (intPairs w).map fun (a, b) => .prim (.iCmp c w) [litOf w a, litOf w b]
  let arr := elems.foldl (fun acc x => .prim (.arrPush .bool) [acc, x]) (.prim (.arrEmpty .bool) [])
  { name := s!"int {wname w} compare", defs := [("main", Ty.fn1 .unit (.array .bool) [],
      N.lam "_u" .unit (.array .bool) arr [])], expect := "" }

/-- the value of a width-`w` bit pattern as the kernel's int -/
def sval (w : IntWidth) (a : Nat) : Int :=
  if isSigned w && a ≥ 2 ^ (bitsOf w - 1) then (a : Int) - 2 ^ bitsOf w else (a : Int)

def wrapTo (d : IntWidth) (x : Int) : Nat := (x % (2 ^ bitsOf d : Int)).toNat

def dstVal (d : IntWidth) (n : Nat) : Int :=
  if isSigned d && n ≥ 2 ^ (bitsOf d - 1) then (n : Int) - 2 ^ bitsOf d else (n : Int)

/-- the int conversion of a value is in the 64-bit range (the sweeps of the 64-bit and narrower
widths keep to it); the 128-bit widths are swept over their whole range (unbounded ints, as
`bigCases`) -/
def fitsI64 (x : Int) : Bool := decide (-(2 ^ 63 : Int) ≤ x) && decide (x < 2 ^ 63)

def wide (w : IntWidth) : Bool := bitsOf w == 128

def unaryCase (w : IntWidth) : Case :=
  let vs := (valsOf w).filter fun a => wide w || (fitsI64 (sval w a) && fitsI64 (dstVal w (wrapTo w (-(sval w a) - 1))) && fitsI64 (dstVal w (wrapTo w (-(sval w a)))))
  let elems : List NExpr := vs.flatMap fun a =>
    [ .prim (.iToInt w) [.prim (.iUn .not w) [litOf w a]],
      .prim (.iToInt w) [.prim (.iUn .neg w) [litOf w a]],
      .prim (.iToInt w) [litOf w a] ]
  let arr := elems.foldl (fun acc x => .prim (.arrPush .int) [acc, x]) (.prim (.arrEmpty .int) [])
  { name := s!"int {wname w} unary and to-int", defs := [("main", Ty.fn1 .unit (.array .int) [],
      N.lam "_u" .unit (.array .int) arr [])], expect := "" }

def convCase (w : IntWidth) : Case :=
  let dsts := [IntWidth.u8, .u16, .u32, .u64, .i32, .i64, .i8, .i16, .u128, .i128]
  let elems : List NExpr := dsts.flatMap fun d =>
    (valsOf w).filter (fun a => wide d || fitsI64 (dstVal d (wrapTo d (sval w a)))) |>.map fun a =>
      .prim (.iToInt d) [.prim (.iConv w d) [litOf w a]]
  let arr := elems.foldl (fun acc x => .prim (.arrPush .int) [acc, x]) (.prim (.arrEmpty .int) [])
  { name := s!"int {wname w} conversions", defs := [("main", Ty.fn1 .unit (.array .int) [],
      N.lam "_u" .unit (.array .int) arr [])], expect := "" }

def intCases : List Case :=
  [.u8, .u16, .u32, .u64, .i32, .i64, .i8, .i16, .u128, .i128].flatMap fun w => [arithCase w, cmpCase w, unaryCase w, convCase w]

end IntGroup

def bigCases : List Case :=
  let p32 : NExpr := N.int 4294967296
  let x1 : NExpr := .prim .intMul [p32, p32]
  let x2 : NExpr := .prim .intSub [x1, N.int 1]
  let x3 : NExpr := .prim .intMul [x1, x1]
  let ng : NExpr := .prim .intNeg [x3]
  let x4 : NExpr := .prim .intMul [x2, x3]
  let ops : List NExpr := [x1, x2, x3, ng, x4,
    .prim .intAdd [x3, x2], .prim .intSub [x2, x3], .prim .intMul [x4, ng],
    .prim .intDiv [x3, x2], .prim .intMod [x3, x2], .prim .intDiv [ng, x2], .prim .intMod [ng, x2],
    .prim .intDiv [x4, ng], .prim .intMod [x4, ng], .prim .intDiv [ng, N.int (-7)], .prim .intMod [ng, N.int (-7)],
    .prim .intDiv [x2, N.int (-3)], .prim .intMod [x2, N.int (-3)],
    .prim .intNeg [N.int (-9223372036854775808)],
    .prim .intSub [N.int (-9223372036854775808), N.int 1],
    -- the `i64` boundary (WG-6865: a small-integer fast path must agree with the unbounded one at its edge)
    .prim .intAdd [N.int 9223372036854775807, N.int 1],
    .prim .intAdd [N.int 9223372036854775807, N.int 9223372036854775807],
    .prim .intSub [N.int 0, N.int (-9223372036854775808)],
    .prim .intMul [N.int 3037000500, N.int 3037000500],
    .prim .intMul [N.int (-3037000500), N.int 3037000500],
    .prim .intMul [N.int 3037000499, N.int 3037000499],
    .prim .intMul [N.int (-9223372036854775808), N.int (-1)],
    .prim .intDiv [N.int (-9223372036854775808), N.int (-1)],
    .prim .intMod [N.int (-9223372036854775808), N.int (-1)],
    .prim .intDiv [N.int 9223372036854775807, N.int (-1)],
    .prim .intDiv [N.int (-7), N.int 2], .prim .intMod [N.int (-7), N.int 2],
    .prim .intDiv [N.int (-7), N.int (-2)], .prim .intMod [N.int (-7), N.int (-2)],
    .prim .intDiv [N.int 7, N.int (-2)], .prim .intMod [N.int 7, N.int (-2)],
    .prim .intSub [.prim .intAdd [N.int 9223372036854775807, N.int 1], N.int 1],
    .prim (.fToInt .f64) [.prim (.fOfInt .f64) [N.int 9223372036854775807]],
    .prim (.fToInt .f64) [.prim (.fOfInt .f64) [x3]],
    .prim (.fToInt .f64) [.prim (.fOfInt .f64) [x2]],
    .prim (.fToInt .f32) [.prim (.fOfInt .f32) [x2]],
    .prim (.iToInt .u64) [.prim (.iOfInt .u64) [x2]],
    .prim (.iToInt .i64) [.prim (.iOfInt .i64) [N.int (-9223372036854775808)]],
    .prim .u64ToInt [.prim .u64OfInt [N.int 0]]]
  let mx : NExpr := N.int 9223372036854775807
  let cmps : List NExpr := [.prim .intLt [mx, .prim .intAdd [mx, N.int 1]], .prim .intLt [.prim .intSub [N.int (-9223372036854775808), N.int 1], N.int (-9223372036854775808)],
    .prim .intEq [.prim .intSub [.prim .intAdd [mx, N.int 1], N.int 1], mx], .prim .intLe [mx, mx],
    .prim .intLt [x1, x3], .prim .intLe [x3, x3], .prim .intEq [x2, x1],
    .prim .intLt [ng, N.int 0], .prim .intLe [x3, ng], .prim .intEq [x4, x4]]
  [ mainCase "big int arithmetic" (arrOf .int ops) (.array .int),
    mainCase "big int compare" (arrOf .bool cmps) (.array .bool) ]

/-- Closures: curried application, a closure passed to a function and returned from one. -/
def closureCases : List Case :=
  [ mainCase "closure: curried add" (.letE "add" (lam "x" .int (Ty.fn1 .int .int)
        (lam "y" .int .int (add (v "x") (v "y"))))
      (app2 (v "add") (N.int 3) (N.int 4))) .int,
    mainCase "closure: twice applied to a closure" (.letE "inc" (lam "x" .int .int (add (v "x") (N.int 1)))
      (.letE "twice" (lam "f" (Ty.fn1 .int .int) (Ty.fn1 .int .int)
          (lam "x" .int .int (.app (v "f") (.app (v "f") (v "x")))))
        (.app (.app (v "twice") (v "inc")) (N.int 40)))) .int,
    mainCase "closure: returned, capturing a closure" (.letE "k" (N.int 5)
      (.letE "mk" (lam "a" .int (Ty.fn1 .int .int) (lam "b" .int .int (add (v "a") (add (v "b") (v "k")))))
        (.app (.app (v "mk") (N.int 10)) (N.int 100)))) .int ]

/-- Tail calls (WG-6454): one million deep, in a function that calls itself, in two functions that call each
other, and through a function value passed in, each run under a one-megabyte stack. -/
def tailDepth : Int := 1000000

def tailCases : List Case :=
  [ { name := "tail call: self, one million deep"
      defs := [("count", Ty.fn1 .int (Ty.fn1 .int .int),
          lam "n" .int (Ty.fn1 .int .int) (lam "acc" .int .int (.ite (eq (v "n") (N.int 0)) (v "acc")
            (app2 (.ref "count" []) (sub (v "n") (N.int 1)) (add (v "acc") (N.int 1)))))),
        main1 .int (app2 (.ref "count" []) (N.int tailDepth) (N.int 0))]
      fuel := 4000000000
      expect := "{\"outcome\":\"value\",\"value\":{\"int\":1000000}}" },
    { name := "tail call: even and odd, one million deep"
      defs := [("isEven", Ty.fn1 .int .bool,
          lam "n" .int .bool (.ite (eq (v "n") (N.int 0)) (N.bool true) (.app (.ref "isOdd" []) (sub (v "n") (N.int 1))))),
        ("isOdd", Ty.fn1 .int .bool,
          lam "n" .int .bool (.ite (eq (v "n") (N.int 0)) (N.bool false) (.app (.ref "isEven" []) (sub (v "n") (N.int 1))))),
        main1 .bool (.app (.ref "isEven" []) (N.int tailDepth))]
      fuel := 4000000000
      expect := "{\"outcome\":\"value\",\"value\":{\"bool\":true}}" },
    { name := "tail call: through a function value, one million deep"
      defs := [("loop", Ty.fn1 (Ty.fn1 .int .int) (Ty.fn1 .int .int),
          lam "k" (Ty.fn1 .int .int) (Ty.fn1 .int .int) (lam "n" .int .int (.ite (eq (v "n") (N.int 0)) (N.int 7)
            (.app (v "k") (sub (v "n") (N.int 1)))))),
        ("go", Ty.fn1 .int .int,
          lam "n" .int .int (app2 (.ref "loop" []) (lam "m" .int .int (.app (.ref "go" []) (v "m"))) (v "n"))),
        main1 .int (.app (.ref "go" []) (N.int tailDepth))]
      fuel := 4000000000
      expect := "{\"outcome\":\"value\",\"value\":{\"int\":7}}" } ]

/-- Constructors and `case` over a type with three constructors, and a constructor returned as a value. -/
def shapeTy : TypeDecl := ⟨0, [⟨"empty", []⟩, ⟨"circle", [.int]⟩, ⟨"rect", [.int, .int]⟩]⟩

def shapeArea (s : NExpr) : NExpr :=
  .case s [([], N.int 0), (["r"], mul (N.int 3) (mul (v "r") (v "r"))), (["w", "h"], mul (v "w") (v "h"))]

def adtCases : List Case :=
  [ { name := "adt: case over rect", types := [("Shape", shapeTy)],
      defs := [main1 .int (shapeArea (.con "Shape" [] 2 [N.int 3, N.int 4]))], expect := "" },
    { name := "adt: case over circle", types := [("Shape", shapeTy)],
      defs := [main1 .int (shapeArea (.con "Shape" [] 1 [N.int 5]))], expect := "" },
    { name := "adt: case over empty", types := [("Shape", shapeTy)],
      defs := [main1 .int (shapeArea (.con "Shape" [] 0 []))], expect := "" },
    { name := "adt: constructor as result", types := [("Shape", shapeTy)],
      defs := [main1 (.adt "Shape" []) (.con "Shape" [] 2 [N.int 6, N.int 7])], expect := "" } ]

def bytesCases : List Case :=
  [ mainCase "bytes: make, set, length, get" (.letE "b" (.prim .bytesMake [N.int 4, .lit (.u8 7)])
      (.letE "b2" (.prim (.bytesSet (.int .u8)) [v "b", N.int 1, .lit (.u8 200)])
        (add (.prim .bytesLen [v "b2"]) (.prim (.iToInt .u8) [.prim (.bytesGet (.int .u8)) [v "b2", N.int 1]]))))
    .int,
    mainCase "bytes: literal, concat, get" (.letE "c" (.prim .bytesConcat
        [.lit (.bytes ⟨#[1, 2, 255]⟩), .lit (.bytes ⟨#[3]⟩)])
      (.prim (.iToInt .u8) [.prim (.bytesGet (.int .u8)) [v "c", N.int 2]])) .int ]

def textCases : List Case :=
  [ mainCase "text: slice by bytes" (.prim .strSlice [N.str "abcdef", N.int 1, N.int 3]) .str,
    mainCase "text: byte access and length" (add (.prim .strByteLen [N.str "héllo"])
      (.prim (.iToInt .u8) [.prim .strByteAt [N.str "abc", N.int 1]])) .int,
    mainCase "text: order of finite-map keys" (.prim .strLt [N.str "apple", N.str "apples"]) .bool,
    mainCase "text: built from bytes" (.prim .strOfBytes [.lit (.bytes ⟨#[104, 105]⟩)]) .str ]

/-- Ingested Lean (WG-6406): the IR a frontend produces for `Array.toList`, `Array.mk`, a `match` on
`Array` and a `match` on `Int`, translated by `Noema.Ingest.translate`, run through both sides.  Lean's
`Array` is a structure over a `List`, but an ingested array is the kernel's array: reading the
structure as an ingested type made `Array.toList` a `case` on an array ("case on a non-constructor"). -/
def ingestObjects : List (ObjId × SemObject) :=
  open Noema.Ingest in
  let lst := fun (t : IngestTy) => IngestTy.adt "List" [t]
  let ds : List IngestDecl :=
    [ .type "List" ["a"] [⟨"List.nil", []⟩, ⟨"List.cons", [.tvar "a", lst (.tvar "a")]⟩],
      .func "List.map" ["a", "b"] [("f", .fn (.tvar "a") (.tvar "b")), ("xs", lst (.tvar "a"))] (lst (.tvar "b"))
        (.matchE "List" (.var "xs")
          [.mk "List.nil" [] (.con "List" [.tvar "b"] "List.nil" []),
           .mk "List.cons" ["h", "t"] (.con "List" [.tvar "b"] "List.cons"
             [.app (.var "f") [.var "h"], .call "List.map" [.tvar "a", .tvar "b"] [.var "f", .var "t"]])]),
      -- `a.toList.map (· * 2)`
      .func "toListMap" [] [("a", .array .int)] (lst .int)
        (.call "List.map" [.int, .int] [.lam "x" .int .int (.prim "Int.mul" [.var "x", .intLit 2]),
          .arr "toList" .int [.var "a"]]),
      -- `match a.toList with | [] => 0 | x :: _ => x`
      .func "head" [] [("a", .array .int)] .int
        (.matchE "List" (.arr "toList" .int [.var "a"])
          [.mk "List.nil" [] (.intLit 0), .mk "List.cons" ["h", "t"] (.var "h")]),
      -- `match a with | ⟨[]⟩ => 0 | ⟨x :: xs⟩ => x` (the structure's field is `toList`)
      .func "unwrap" [] [("a", .array .int)] .int
        (.letE "l" (.arr "toList" .int [.var "a"])
          (.matchE "List" (.var "l")
            [.mk "List.nil" [] (.intLit 0), .mk "List.cons" ["h", "t"] (.var "h")])),
      -- `(Array.mk a.toList).size`, the round trip
      .func "roundTrip" [] [("a", .array .int)] .int
        (.arr "size" .int [.arr "ofList" .int [.arr "toList" .int [.var "a"]]]),
      -- `match i with | .ofNat k => k + 1 | .negSucc k => k * 10`
      .func "intCase" [] [("i", .int)] .int
        (.letE "$m" (.var "i")
          (.ite (.prim "Int.lt" [.var "$m", .intLit 0])
            (.letE "k" (.prim "Nat.sub" [.prim "Int.natAbs" [.var "$m"], .natLit 1])
              (.prim "Nat.mul" [.var "k", .natLit 10]))
            (.letE "k" (.prim "Int.toNat" [.var "$m"]) (.prim "Nat.add" [.var "k", .natLit 1])))) ]
  match translate "lean" ds with
  | .ok os => os
  | .error _ => []

def ingestCases : List Case :=
  let c (n : String) : NExpr := .ref s!"lean.{n}" []
  let ints (xs : List Int) : NExpr := arrOf .int (xs.map N.int)
  [ { name := "ingested: Array.toList then List.map", objects := ingestObjects,
      defs := [main1 (.adt "lean.List" [.int]) (.app (c "toListMap") arrInts)],
      expect := "{\"outcome\":\"value\",\"value\":{\"con\":\"lean.List\",\"tag\":1,\"fields\":[{\"int\":2},{\"con\":\"lean.List\",\"tag\":1,\"fields\":[{\"int\":4}," },
    { name := "ingested: Array.toList, Array.mk and Int match", objects := ingestObjects,
      defs := [main1 (.array .int) (arrOf .int
        [ .app (c "head") (ints []), .app (c "head") arrInts, .app (c "unwrap") (ints [7, 8]),
          .app (c "roundTrip") (ints []), .app (c "roundTrip") arrInts,
          .app (c "intCase") (N.int 0), .app (c "intCase") (N.int 5),
          .app (c "intCase") (N.int (-1)), .app (c "intCase") (N.int (-4)) ])],
      expect := "{\"outcome\":\"value\",\"value\":{\"array\":[{\"int\":0},{\"int\":1},{\"int\":7},{\"int\":0},{\"int\":3},{\"int\":1},{\"int\":6},{\"int\":0},{\"int\":30}]}" } ]

/-- Failures that end a run with a failure outcome: checked overflow, `fail` inside a closure. -/
def failureCases : List Case :=
  [ mainCase "failure: i32 checked add overflows" (.prim (.iBin .addChecked .i32) [.lit (.i32 0x7fffffff), .lit (.i32 1)])
      .i32,
    mainCase "failure: i64 checked mul overflows" (.prim (.iBin .mulChecked .i64)
      [.lit (.i64 0x4000000000000000), .lit (.i64 4)]) .i64,
    mainCase "failure: fail inside a closure" (.letE "f" (lam "x" .int .int (.fail .int "boom"))
      (.app (v "f") (N.int 1))) .int ]

/-- WG-6416: the Unicode scalar and the widths that need more than the generic sweeps: `char` at its
boundaries (conversion from and to `u32`, comparison, the checked conversion refusing a surrogate and a
value above U+10FFFF), the 128-bit widths through unbounded ints, byte buffers of every new scalar, and
float-to-int saturation at the new widths. -/
def u32 (n : Nat) : NExpr := .lit (.u32 (UInt32.ofNat n))

def scalarCases : List Case :=
  let cps : List Nat := [0, 0xD7FF, 0xE000, 0x10FFFF]
  let chars : List NExpr := cps.map fun n => .prim .charOfU32 [u32 n]
  let two64 : NExpr := .prim .intMul [N.int 4294967296, N.int 4294967296]
  let two127 : NExpr := .prim .intMul [two64, .prim .intMul [N.int 2147483648, N.int 4294967296]]
  let two128 : NExpr := .prim .intMul [two64, two64]
  let big : List NExpr :=
    [ .prim (.iToInt .u128) [.prim (.iOfInt .u128) [.prim .intSub [two128, N.int 1]]],
      .prim (.iToInt .i128) [.prim (.iOfInt .i128) [.prim .intSub [two127, N.int 1]]],
      .prim (.iToInt .i128) [.prim (.iOfInt .i128) [.prim .intNeg [two127]]],
      .prim (.iToInt .u128) [.prim (.iConv .i8 .u128) [.lit (.i8 0xff)]],
      .prim (.iToInt .i128) [.prim (.iConv .u128 .i128) [.lit (.u128 0xffffffffffffffff 0xffffffffffffffff)]],
      .prim (.iToInt .u8) [.prim (.iConv .u128 .u8) [.lit (.u128 0x123 0x456)]],
      .prim (.iToInt .u128) [.prim (.iBin .mul .u128) [.lit (.u128 0xffffffffffffffff 0xffffffffffffffff),
        .lit (.u128 3 0)]],
      .prim (.iToInt .u128) [.prim (.iBin .shl .u128) [.lit (.u128 1 0), .lit (.u128 127 0)]],
      .prim (.iToInt .i128) [.prim (.iBin .shr .i128) [.lit (.i128 0 0x8000000000000000), .lit (.i128 127 0)]] ]
  let sat : List NExpr :=
    [ .prim (.iToInt .u128) [.prim (.fToIntSat .f64 .u128) [f64 0x4630000000000000]],
      .prim (.iToInt .u128) [.prim (.fToIntSat .f64 .u128) [f64 0xBFF0000000000000]],
      .prim (.iToInt .i128) [.prim (.fToIntSat .f64 .i128) [f64 0xC7F0000000000000]],
      .prim (.iToInt .i8) [.prim (.fToIntSat .f64 .i8) [f64 0x4059000000000000]],
      .prim (.iToInt .i16) [.prim (.fToIntSat .f64 .i16) [f64 0xC0F0000000000000]],
      .prim (.iToInt .i128) [.prim (.fToIntSat .f64 .i128) [f64 0x7FF8000000000001]] ]
  let sc (k : MemScalar) (v : NExpr) (rd : NExpr → NExpr) : NExpr :=
    rd (.prim (.bytesGet k) [.prim (.bytesSet k) [.prim .bytesMake [N.int 18, .lit (.u8 0xAA)], N.int 1, v], N.int 1])
  [ mainCase "char: conversions and order" (arrOf .u32 (chars.map fun c => .prim .charToU32 [c]) ) (.array .u32),
    mainCase "char: comparisons" (arrOf .bool ([NumCmp.eq, .ne, .lt, .le, .gt, .ge].flatMap fun c =>
      [.prim (.charCmp c) [chars[0]!, chars[3]!], .prim (.charCmp c) [chars[1]!, chars[2]!],
       .prim (.charCmp c) [chars[2]!, chars[2]!]])) (.array .bool),
    mainCase "char: literal result" (.prim .charOfU32 [u32 0x1F600]) .char,
    mainCase "wide integers through unbounded ints" (arrOf .int big) (.array .int),
    mainCase "saturating float to new widths" (arrOf .int sat) (.array .int),
    mainCase "bytes: i8 i16 u128 i128" (arrOf .int
      [ sc (.int .i8) (.lit (.i8 0x80)) fun x => .prim (.iToInt .i8) [x],
        sc (.int .i16) (.lit (.i16 0x8001)) fun x => .prim (.iToInt .i16) [x],
        sc (.int .u128) (.lit (.u128 0x0807060504030201 0x100f0e0d0c0b0a09)) fun x => .prim (.iToInt .u128) [x],
        sc (.int .i128) (.lit (.i128 0xffffffffffffffff 0xffffffffffffffff)) fun x => .prim (.iToInt .i128) [x] ])
      (.array .int) ]

/-- Failures of the new widths: the checked conversion to `char`, checked and out-of-range `int`
conversions, signed division overflow, a shift amount past the width, division by zero. -/
def scalarFailureCases : List Case :=
  [ mainCase "failure: surrogate is not a char" (.prim .charOfU32 [u32 0xD800]) .char,
    mainCase "failure: above U+10FFFF is not a char" (.prim .charOfU32 [u32 0x110000]) .char,
    mainCase "failure: i8 out of range" (.prim (.iOfInt .i8) [N.int 128]) .i8,
    mainCase "failure: u128 negative" (.prim (.iOfInt .u128) [N.int (-1)]) .u128,
    mainCase "failure: u128 checked add overflows" (.prim (.iBin .addChecked .u128)
      [.lit (.u128 0xffffffffffffffff 0xffffffffffffffff), .lit (.u128 1 0)]) .u128,
    mainCase "failure: i128 minimum divided by -1" (.prim (.iBin .div .i128)
      [.lit (.i128 0 0x8000000000000000), .lit (.i128 0xffffffffffffffff 0xffffffffffffffff)]) .i128,
    mainCase "failure: i128 shift amount past the width" (.prim (.iBin .shl .i128)
      [.lit (.i128 1 0), .lit (.i128 128 0)]) .i128,
    mainCase "failure: i16 division by zero" (.prim (.iBin .div .i16) [.lit (.i16 5), .lit (.i16 0)]) .i16 ]

/-- The run-time input path: the identity on a value of the input type. -/
def identityCase : Case :=
  { name := "input identity", defs := [("ident", Ty.fn1 .int .int, N.lam "x" .int .int (N.v "x") [])],
    expect := "" }

/-- The whole corpus: the native differential cases, then the groups above. -/
def cases : List Case :=
  NativeTest.cases ++ floatCases ++ arrayCases ++ effectCases ++ IntGroup.intCases ++ bigCases ++
    closureCases ++ tailCases ++ adtCases ++ bytesCases ++ textCases ++ ingestCases ++ failureCases ++ scalarCases ++
    scalarFailureCases

end NoemaTests.CBackendCorpus
