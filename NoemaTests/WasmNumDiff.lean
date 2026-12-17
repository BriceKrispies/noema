import NoemaShell.Telemetry
import Noema
/-!
# Differential test of the Wasm numeric backend (`lake exe noemawasmnumdiff`)

For every case a one-primitive program `prim p [literals]` is lowered to IR, a Wasm module
is generated, validated and round-tripped through the binary format, and both machines run
it: the reference IR machine (the kernel's `Prim.eval`, including the x86-SSE NaN policy)
and the pure Wasm interpreter, which makes *different* legal NaN choices than the kernel
(`Noema.Wasm.Interp`), so a missing canonicalisation in the generated code is a
disagreement.

Cases are generated, not hand-picked: bit-exact float vectors (specials, subnormals,
rounding boundaries, every NaN class and the vectors of `Noema.NumVectors`, plus
pseudo-random patterns) in all pairs; integer edge values of every width in all pairs;
conversion sources and boundaries; byte buffers with in- and out-of-bounds offsets.

The only accepted difference is the documented backend range trap: the IR result is an
`int` outside the `i64` range and the Wasm run stops with `int out of backend range`.

A negative control runs a Wasm function that applies the raw `f64.add` without
canonicalisation and shows that its NaN result differs from the kernel's, i.e. that the
differential test is able to see the problem the generated code solves.
-/
open Noema Noema.Compile Noema.Wasm Noema.Wasm.Gen Noema.Wasm.Diff

namespace WasmNumDiff

def lcg (s : UInt64) : UInt64 := s * 6364136223846793005 + 1442695040888963407

/-- `n` pseudo-random 64-bit patterns (the high bits of the generator are the better ones). -/
def rnd (n : Nat) (seed : UInt64) : List UInt64 :=
  match n with
  | 0 => []
  | k + 1 => let s := lcg seed; (s ^^^ (s >>> 29)) :: rnd k s

def f64Special : List Nat :=
  [0, 0x8000000000000000, 0x3FF0000000000000, 0xBFF0000000000000, 0x4000000000000000,
   0x3FE0000000000000, 0x3FB999999999999A, 0x3FC999999999999A, 0x3FD5555555555555,
   0x4008000000000000, 0x4022000000000000, 0x7FEFFFFFFFFFFFFF, 0x0010000000000000,
   0x000FFFFFFFFFFFFF, 0x0000000000000001, 0x0000000000000003, 0x8000000000000001,
   0x7FF0000000000000, 0xFFF0000000000000,
   0x7FF8000000000000, 0xFFF8000000000000, 0x7FF4000000000001, 0xFFF8000000000123,
   0x7FF8000000000001, 0x7FFFFFFFFFFFFFFF,
   0x4340000000000000, 0x43E0000000000000, 0xC3E0000000000000, 0x43DFFFFFFFFFFFFF,
   0x41E0000000000000, 0xC1E0000000000000, 0x41F0000000000000, 0x43F0000000000000,
   0x406FF00000000000, 0xC00C000000000000, 0xBFE0000000000000, 0x3FF0000002000000,
   0xBFF0000004000000, 0x7C80000000000000, 0x7C90000000000000, 0x36A0000000000000]

def f32Special : List Nat :=
  [0, 0x80000000, 0x3F800000, 0xBF800000, 0x40000000, 0x3F000000, 0x3DCCCCCD, 0x3E4CCCCD,
   0x3EAAAAAB, 0x40400000, 0x7F7FFFFF, 0x00800000, 0x007FFFFF, 0x00000001, 0x80000001,
   0x7F800000, 0xFF800000,
   0x7FC00000, 0xFFC00000, 0x7FA00001, 0x7FC00123, 0xFFC00123, 0x7FFFFFFF,
   0x4B800000, 0x4F000000, 0xCF000000, 0x5F000000, 0xDF000000, 0x4F7FFFFF,
   0x437F8000, 0xC0600000, 0xBF000000, 0x3F800001, 0x3FFFFFFF]

def f64Vals : List Nat := f64Special ++ (rnd 14 7).map UInt64.toNat
def f32Vals : List Nat := f32Special ++ (rnd 14 11).map fun (x : UInt64) => (x >>> 32).toNat % 4294967296

/-- Integer edge values of a width (bit patterns), the explicit part of `intVals`. -/
def intEdge (w : IntWidth) : List Nat :=
  let m := w.modulus
  let h := m / 2
  ([0, 1, 2, 3, 7, 8, 10, 100, w.bits - 1, w.bits, w.bits + 1, 255 % m, 256 % m, m - 1, m - 2, m - 3, h, h - 1, h + 1,
    m / 3, 2 * m / 3, 0x55555555555555 % m, 0xAAAAAAAAAAAAAA % m]).eraseDups

/-- Integer values of a width: the explicit edge values, then pseudo-random patterns.  The edge
values are a prefix of the list (`eraseDups` keeps first occurrences), so `intEdge w` has
`(intEdge w).length` leading entries. -/
def intVals (w : IntWidth) : List Nat :=
  let m := w.modulus
  (intEdge w ++ (rnd 4 (UInt64.ofNat (w.bits * 13))).map fun x => x.toNat % m).eraseDups

/-- `int` values around every range boundary (all inside the backend's `i64` range). -/
def intBounds : List Int :=
  [0, 1, -1, 2, 127, 128, 255, 256, 32767, 32768, 65535, 65536, -128, -129, -32768, -32769,
   2 ^ 31 - 1, 2 ^ 31, 2 ^ 31 + 1, -(2 ^ 31), -(2 ^ 31) - 1, 2 ^ 32 - 1, 2 ^ 32, 2 ^ 32 + 1,
   2 ^ 53, 2 ^ 53 + 1, 2 ^ 62, 2 ^ 63 - 1, -(2 ^ 63), -(2 ^ 63) + 1, 1000000007, -1000000007,
   9007199254740993, 4611686018427387905]

def pairs {α β : Type} (xs : List α) (ys : List β) : List (α × β) := xs.flatMap fun x => ys.map fun y => (x, y)

/-- Routine sampling keeps one pair in this many of the non-edge pairs (full mode keeps all; WG-6324 takes
one in 96, the diagonal and the edge partners are always kept). -/
def routineStride : Nat := 96

/-- Operand pairs of a sweep over `xs`, whose first `E` entries are the explicit edge values.
Full mode: every pair.  Routine mode (deterministic, fixed seed): the diagonal (every value against
itself: NaN with NaN, equal operands), every edge value in both operand positions with two fixed
partners, and a seeded one-in-`routineStride` sample of all pairs. -/
def sweep2 (full : Bool) (E : Nat) (xs : List Nat) : List (Nat × Nat) :=
  if full then pairs xs xs else
  let n := xs.length
  let get (i : Nat) : Nat := xs.getD (i % n) 0
  let diag := (List.range n).map fun i => (get i, get i)
  let edge := (List.range E).flatMap fun i => [(get i, get (i * 7 + 3)), (get (i * 5 + 1), get i)]
  let sampled := (List.range (n * n)).filterMap fun k =>
    if ((lcg (UInt64.ofNat (k + 1))) >>> 33).toNat % routineStride == 0 then some (get (k / n), get (k % n)) else none
  diag ++ edge ++ sampled

/-! ## Running cases -/

structure Tally where
  name : String
  total : Nat := 0
  agree : Nat := 0
  /-- agreed on a structured failure (subset of `agree`) -/
  failed : Nat := 0
  /-- agreed on a float NaN result (subset of `agree`) -/
  nan : Nat := 0
  /-- documented range divergence -/
  range : Nat := 0
  bad : List String := []

def isNaNLit : Lit → Bool
  | .f32 v => FFmt.f32.isNaN v.toNat
  | .f64 v => FFmt.f64.isNaN v.toNat
  | _ => false

def classify (t : Tally) (p : Prim) (args : List Lit) (r : Report) : Tally :=
  let t := { t with total := t.total + 1 }
  if r.agree then
    let failed := match r.ir with | .failed _ => 1 | _ => 0
    let nan := match r.ir with | .value (.lit l) => if isNaNLit l then 1 else 0 | _ => 0
    { t with agree := t.agree + 1, failed := t.failed + failed, nan := t.nan + nan }
  else if rangeOk r then { t with range := t.range + 1 }
  else if t.bad.length < 5 then
    { t with bad := t.bad ++ [s!"{reprStr p} {reprStr args}: {r.fmt}"] }
  else t

def runCase (p : Prim) (args : List Lit) : Report :=
  diffReport Snapshot.empty (.prim p (args.map Expr.lit))

/-- Every case is compared; those that complete on the IR machine are packed into shared modules
(`Noema.Wasm.Diff.diffMany`), the rest and any tuple that disagrees run one case at a time. -/
def runCases (name : String) (cases : List (Prim × List Lit)) : Tally :=
  -- Split only at diffMany module boundaries. The worker pool can share
  -- the large groups without changing any module, case or report order.
  let es := cases.toArray.map fun (p, args) => Expr.prim p (args.map Expr.lit)
  let stride := 8 * batchSize
  let jobs := (List.range ((es.size + stride - 1) / stride)).map fun i =>
    Task.spawn fun _ => diffMany Snapshot.empty (es.extract (i*stride) ((i+1)*stride)).toList
  let reports := jobs.flatMap Task.get
  if reports.length != cases.length then
    { name, bad := [s!"{name}: expected {cases.length} reports, got {reports.length}"] }
  else
    (cases.zip reports).foldl (fun t (c, r) => classify t c.1 c.2 r) { name }

/-! ## Case generators -/

def intOps : List IntOp :=
  [.add, .sub, .mul, .addChecked, .subChecked, .mulChecked, .div, .rem, .and, .or, .xor, .shl, .shr]
def cmps : List NumCmp := [.eq, .ne, .lt, .le, .gt, .ge]

def intBinCases (full : Bool) : List (Prim × List Lit) :=
  allWidths.flatMap fun w =>
    intOps.flatMap fun op =>
      (sweep2 full (intEdge w).length (intVals w)).map fun (a, b) => (Prim.iBin op w, [w.lit a, w.lit b])

def intUnCases : List (Prim × List Lit) :=
  allWidths.flatMap fun w =>
    [IntUnOp.not, .neg].flatMap fun op => (intVals w).map fun a => (Prim.iUn op w, [w.lit a])

def intCmpCases (full : Bool) : List (Prim × List Lit) :=
  allWidths.flatMap fun w =>
    cmps.flatMap fun c => (sweep2 full (intEdge w).length (intVals w)).map fun (a, b) => (Prim.iCmp c w, [w.lit a, w.lit b])

def intConvCases : List (Prim × List Lit) :=
  (pairs allWidths allWidths).flatMap fun (s, d) => (intVals s).map fun a => (Prim.iConv s d, [s.lit a])

def intOfToCases : List (Prim × List Lit) :=
  allWidths.flatMap fun w =>
    intBounds.map (fun i => (Prim.iOfInt w, [Lit.int i])) ++ (intVals w).map fun a => (Prim.iToInt w, [w.lit a])

def floatLit (fw : FloatWidth) (n : Nat) : Lit := fw.lit n
def floatVals : FloatWidth → List Nat
  | .f32 => f32Vals
  | .f64 => f64Vals

def floatEdge : FloatWidth → Nat
  | .f32 => f32Special.length
  | .f64 => f64Special.length

def floatBinCases (full : Bool) : List (Prim × List Lit) :=
  [FloatWidth.f32, .f64].flatMap fun fw =>
    ([FloatOp.add, .sub, .mul, .div, .min, .max].flatMap fun op =>
      (sweep2 full (floatEdge fw) (floatVals fw)).map fun (a, b) => (Prim.fBin op fw, [fw.lit a, fw.lit b]))

def floatCmpCases (full : Bool) : List (Prim × List Lit) :=
  [FloatWidth.f32, .f64].flatMap fun fw =>
    (cmps.flatMap fun c =>
      (sweep2 full (floatEdge fw) (floatVals fw)).map fun (a, b) => (Prim.fCmp c fw, [fw.lit a, fw.lit b])) ++
    (sweep2 full (floatEdge fw) (floatVals fw)).map fun (a, b) => (Prim.fUno fw, [fw.lit a, fw.lit b])

def floatUnCases : List (Prim × List Lit) :=
  [FloatWidth.f32, .f64].flatMap fun fw =>
    [FloatUnOp.neg, .abs, .sqrt].flatMap fun op => (floatVals fw).map fun a => (Prim.fUn op fw, [fw.lit a])

def floatConvCases : List (Prim × List Lit) :=
  (f32Vals.map fun a => (Prim.fExt, [Lit.f32 (UInt32.ofNat a)])) ++
  (f64Vals.map fun a => (Prim.fTrunc, [Lit.f64 (UInt64.ofNat a)])) ++
  ([FloatWidth.f32, .f64].flatMap fun fw =>
    (intBounds.map fun i => (Prim.fOfInt fw, [Lit.int i])) ++
    ((floatVals fw).flatMap fun a =>
      [(Prim.fToInt fw, [fw.lit a]), (Prim.fToBits fw, [fw.lit a])] ++
      (allWidths.map fun d => (Prim.fToIntSat fw d, [fw.lit a]))) ++
    ((intVals fw.bitsW).map fun a => (Prim.fOfBits fw, [fw.bitsW.lit a])))

def bufs : List (List UInt8) :=
  [[], [0x7F], [1, 2, 3, 4, 5, 6, 7, 8, 9], [0xFF, 0xFE, 0xFD, 0x80, 0x00, 0x01, 0x7F, 0x80, 0xC0, 0x3F, 0x12, 0x34],
   (List.range 40).map fun i => (i * 37 % 256).toUInt8]

def scalars : List MemScalar :=
  allWidths.map MemScalar.int ++ [.float .f32, .float .f64]

def bytesCases : List (Prim × List Lit) :=
  let offs (b : List UInt8) (sz : Nat) : List Int :=
    [-1, 0, 1, 3, 4, (b.length : Int) - sz, (b.length : Int) - sz + 1, (b.length : Int), (b.length : Int) + 1,
     -(2 ^ 63), 2 ^ 62]
  (pairs ([-1, 0, 1, 5, 100] : List Int) ([0, 1, 255] : List Nat)).map (fun (n, f) => (Prim.bytesMake, [Lit.int n, Lit.u8 (UInt8.ofNat f)])) ++
  (bufs.map fun b => (Prim.bytesLen, [Lit.bytes (ByteArray.ofBytes b)])) ++
  (pairs bufs bufs).map (fun (a, b) => (Prim.bytesConcat, [Lit.bytes (ByteArray.ofBytes a), Lit.bytes (ByteArray.ofBytes b)])) ++
  (bufs.flatMap fun b =>
    (pairs (offs b 0) (offs b 0)).map fun (o, l) => (Prim.bytesSlice, [Lit.bytes (ByteArray.ofBytes b), Lit.int o, Lit.int l])) ++
  (bufs.flatMap fun b => scalars.flatMap fun k =>
    (offs b k.size).flatMap fun o =>
      (Prim.bytesGet k, [Lit.bytes (ByteArray.ofBytes b), Lit.int o]) ::
      ((intVals (match k with | .int w => w | .float .f32 => .u32 | .float .f64 => .u64)).take 6).map fun v =>
        (Prim.bytesSet k, [Lit.bytes (ByteArray.ofBytes b), Lit.int o, k.lit v]))

/-! ## Negative control -/

/-- `(i64, i64) → i64`: raw `f64.add` of the two bit patterns, no canonicalisation. -/
def rawAddModule : Module where
  types := [⟨[.i64, .i64], [.i64]⟩]
  funcs := [⟨0, [], [.localGet 0, .f64ReinterpretI64, .localGet 1, .f64ReinterpretI64, .f64Bin .add,
    .i64ReinterpretF64]⟩]
  exports := [⟨"add", .func, 0⟩]

def rawAdd (a b : Nat) : Option Nat :=
  match instantiate rawAddModule [] with
  | .ok inst =>
    match invoke inst "add" [.i64 (UInt64.ofNat a), .i64 (UInt64.ofNat b)] 100 with
    | .value [.i64 v] _ => some v.toNat
    | _ => none
  | .error _ => none

/-- inf + (-inf): the kernel gives the negative default NaN, the raw Wasm instruction (in this
interpreter) the positive canonical NaN; and two different NaN operands: first vs last. -/
def controlOk : Bool :=
  rawAdd 0x7FF0000000000000 0xFFF0000000000000 == some 0x7FF8000000000000 &&
  FFmt.f64.add 0x7FF0000000000000 0xFFF0000000000000 == 0xFFF8000000000000 &&
  rawAdd 0x7FF8000000000001 0x7FF8000000000002 == some 0x7FF8000000000002 &&
  FFmt.f64.add 0x7FF8000000000001 0x7FF8000000000002 == 0x7FF8000000000001

/-! ## Composite programs (several values of the new types in one result) -/

def tup (args : List Expr) : Expr := .con "t.Tup" [] 0 args
def p2 (p : Prim) (a b : Lit) : Expr := .prim p [.lit a, .lit b]

def composite : List (String × Expr) :=
  [("tuple of mixed scalars",
    tup [p2 (.iBin .add .u8) (.u8 200) (.u8 100), p2 (.iBin .mul .i32) (.i32 0x10000) (.i32 0x10000),
         p2 (.fBin .div .f64) (.f64 0x3FF0000000000000) (.f64 0x4008000000000000),
         p2 (.fBin .sub .f32) (.f32 0x7F800000) (.f32 0x7F800000),
         .prim .bytesConcat [.lit (.bytes (ByteArray.ofBytes [1, 2])), .lit (.bytes (ByteArray.ofBytes [3]))]]),
   ("let-bound float through ite",
    .letE (p2 (.fBin .mul .f64) (.f64 0x4000000000000000) (.f64 0x4008000000000000))
      (.ite (.prim (.fCmp .lt .f64) [.var 0, .lit (.f64 0x4020000000000000)])
        (.prim (.fUn .sqrt .f64) [.var 0]) (.lit (.f64 0)))),
   ("failure inside a let after a float op",
    .letE (p2 (.fBin .add .f32) (.f32 0x3F800000) (.f32 0x40000000))
      (.prim (.iBin .div .i64) [.lit (.i64 5), .lit (.i64 0)])),
   ("buffer written then read",
    .letE (.prim (.bytesSet (.int .u32)) [.lit (.bytes (ByteArray.ofBytes [0, 0, 0, 0, 0, 0])), .lit (.int 1), .lit (.u32 0xDEADBEEF)])
      (tup [.prim (.bytesGet (.int .u16)) [.var 0, .lit (.int 3)], .prim .bytesLen [.var 0],
            .prim .bytesSlice [.var 0, .lit (.int 1), .lit (.int 4)]]))]

end WasmNumDiff

open WasmNumDiff in
def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args => do
  let full := args.contains "--full"
  IO.println (if full then "mode: full sweep" else "mode: routine sample (run with --full for the full sweep)")
  -- the groups are independent pure computations: one task each (WG-6324)
  let tasks : List (Task Tally) :=
    [Task.spawn fun _ => runCases "int binary (13 ops x 6 widths)" (intBinCases full),
     Task.spawn fun _ => runCases "int unary" intUnCases,
     Task.spawn fun _ => runCases "int compare" (intCmpCases full),
     Task.spawn fun _ => runCases "int conversions iConv" intConvCases,
     Task.spawn fun _ => runCases "iOfInt / iToInt" intOfToCases,
     Task.spawn fun _ => runCases "float binary (add sub mul div min max)" (floatBinCases full),
     Task.spawn fun _ => runCases "float compare / unordered" (floatCmpCases full),
     Task.spawn fun _ => runCases "float unary (neg abs sqrt)" floatUnCases,
     Task.spawn fun _ => runCases "float conversions (ext trunc ofInt toInt toIntSat bits)" floatConvCases,
     Task.spawn fun _ => runCases "byte buffers" bytesCases,
     Task.spawn fun _ => composite.foldl (fun t (c : String × Expr) =>
       let r := diffReport Snapshot.empty c.2
       if r.agree then { t with total := t.total + 1, agree := t.agree + 1 }
       else { t with total := t.total + 1, bad := t.bad ++ [s!"{c.1}: {r.fmt}"] }) { name := "composite programs" }]
  let groups : List Tally := tasks.map Task.get
  let mut bad := 0
  let mut total := 0
  let mut agree := 0
  let mut range := 0
  for g in groups do
    IO.println s!"{g.name}: {g.total} cases, {g.agree} agree ({g.failed} structured failures, {g.nan} NaN results), {g.range} documented range traps, {g.total - g.agree - g.range} disagree"
    for b in g.bad do IO.println s!"  DISAGREE {b}"
    bad := bad + max g.bad.length (g.total - g.agree - g.range)
    total := total + g.total
    agree := agree + g.agree
    range := range + g.range
  IO.println s!"negative control (raw f64.add differs from the kernel on NaN): {controlOk}"
  IO.println s!"TOTAL {total} cases: {agree} agree, {range} range, {bad} disagree"
  pure (if bad == 0 && controlOk then 0 else 1)
