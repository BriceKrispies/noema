import Noema
import Noema.Parallel.ReduceExpr
/-!
# `noema-paragree`: the threaded reduction agrees with the reference machine, bit for bit (WG-6306)

`Noema.Parallel.reduceFn` is the reference definition of `reduce`: the machine computes it as the
fixed balanced tree (`reduceFn_float_eval`).  `codegen/runtime/noema_par.c` is the C implementation
that spreads that same tree over threads.  This tool prepares the corpus and compares the answers;
`scripts/paragree.sh` builds and runs the C side (always in the sandbox, memory-capped).

* `cases DIR`: writes `DIR/cases.txt`, one case per line `id op width z n e0 .. e(n-1)` (bit
  patterns in hex), and `DIR/ref.out`, one line `id result` per case, the result computed by
  `Noema.run` on the reference definition.
* `compare REF GOT`: GOT has one line `id r1 r2 ..` per case (the result at each thread count); every
  column must equal the reference.  Prints the counts and the first differences.
-/
open Noema Noema.Parallel

namespace ParAgree

def hex (digits n : Nat) : String :=
  let s := String.ofList (Nat.toDigits 16 n)
  String.ofList (List.replicate (digits - s.length) '0') ++ s

structure Rng where
  s : UInt64

def Rng.next (r : Rng) : Rng × UInt64 :=
  let x := r.s
  let x := x ^^^ (x <<< 13)
  let x := x ^^^ (x >>> 7)
  let x := x ^^^ (x <<< 17)
  (⟨x⟩, x * 0x2545F4914F6CDD1D)

/-- A uniform number below `m`. -/
def Rng.below (r : Rng) (m : Nat) : Rng × Nat :=
  let (r, x) := r.next
  (r, (x >>> 11).toNat % m)

def ebits : Nat → Nat | 32 => 8 | _ => 11
def mbits : Nat → Nat | 32 => 23 | _ => 52

def pack (w : Nat) (sign exp man : Nat) : Nat :=
  sign * 2 ^ (ebits w + mbits w) + exp * 2 ^ mbits w + man

def bias (w : Nat) : Nat := 2 ^ (ebits w - 1) - 1

/-- A mantissa field. -/
def Rng.mant (r : Rng) (w : Nat) : Rng × Nat :=
  let (r, a) := r.below (2 ^ 26)
  let (r, b) := r.below (2 ^ 26)
  let (r, c) := r.below (2 ^ 26)
  (r, (a + b * 2 ^ 26 + c * 2 ^ 52) % 2 ^ mbits w)

/-- Any bit pattern, infinities and NaNs included. -/
def genBits (w : Nat) (r : Rng) : Rng × Nat :=
  let (r, s) := r.below 2
  let (r, e) := r.below (2 ^ ebits w)
  let (r, m) := r.mant w
  (r, pack w s e m)

/-- A moderate magnitude (the exponent within 20 of 1), so sums cancel and lose low bits. -/
def genCancel (w : Nat) (r : Rng) : Rng × Nat :=
  let (r, s) := r.below 2
  let (r, e) := r.below 41
  let (r, m) := r.mant w
  (r, pack w s (bias w + e - 20) m)

/-- The edge values of the format and ordinary ones. -/
def genSpecial (w : Nat) (r : Rng) : Rng × Nat :=
  let top := 2 ^ ebits w - 1
  let (r, k) := r.below 20
  let (r, s) := r.below 2
  match k with
  | 0 => (r, pack w s 0 0)
  | 1 => (r, pack w s top 0)
  | 2 => (r, pack w s top (2 ^ (mbits w - 1)))
  | 3 => (r, pack w s top 1)
  | 4 => (r, pack w s 0 1)
  | 5 => (r, pack w s 0 (2 ^ mbits w - 1))
  | 6 => (r, pack w s 1 0)
  | 7 => (r, pack w s (top - 1) (2 ^ mbits w - 1))
  | 8 => (r, pack w s (bias w) 0)
  | 9 => (r, pack w s (bias w - 1) 0)
  | 10 => (r, pack w s (bias w + 1) 0)
  | _ => genCancel w r

def gen (cls w : Nat) (r : Rng) : Rng × Nat :=
  match cls with
  | 0 => genBits w r
  | 1 => genSpecial w r
  | _ => genCancel w r

def opName : FloatOp → String
  | .add => "add" | .sub => "sub" | .mul => "mul" | .div => "div" | .min => "min" | .max => "max"

def widthOf : Nat → FloatWidth | 32 => .f32 | _ => .f64

def litOf (w : Nat) (n : Nat) : Value := .lit ((widthOf w).lit n)

def result? : Outcome → Option Nat
  | .value (.lit (.f32 v)) => some v.toNat
  | .value (.lit (.f64 v)) => some v.toNat
  | _ => none

def refResult (o : FloatOp) (w : Nat) (z : Nat) (xs : Array Nat) : String :=
  let P : Program := { type? := fun _ => none, eff? := fun _ => none, def? := fun _ => none }
  let fw := widthOf w
  let env := [Value.arr (xs.map (litOf w)), fbinClosure o fw, litOf w z]
  let (out, _) := Noema.run P (400 * xs.size + 4000) (.eval (reduceEntry fw.ty) env [])
  match result? out with
  | some v => hex (w / 4) v
  | none => "error"

def smallSizes : List Nat :=
  [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65, 100, 127, 128, 129]
def bigSizes : List Nat := [1000, 1025, 4096]

def casesCmd (dir : String) : IO UInt32 := do
  IO.FS.createDirAll dir
  let ops : List FloatOp := [.add, .sub, .mul, .div, .min, .max]
  let mut plan : List (FloatOp × Nat × Nat × Nat) := []
  for w in [32, 64] do
    for cls in [0, 1, 2] do
      for o in ops do
        for n in smallSizes do plan := plan ++ [(o, w, cls, n)]
      for o in [FloatOp.add, .max] do
        for n in bigSizes do plan := plan ++ [(o, w, cls, n)]
    plan := plan ++ [(.add, w, 2, 20000)]
  let mut rng : Rng := ⟨0x9E3779B97F4A7C15⟩
  let mut cases := ""
  let mut refs := ""
  let mut id := 0
  for (o, w, cls, n) in plan do
    let mut xs : Array Nat := #[]
    for _ in [0:n] do
      let (r', v) := gen cls w rng
      rng := r'
      xs := xs.push v
    let (r', z) := gen cls w rng
    rng := r'
    let digits := w / 4
    cases := cases ++ s!"{id} {opName o} {w} {hex digits z} {n}" ++ String.join (xs.toList.map fun x => " " ++ hex digits x) ++ "\n"
    refs := refs ++ s!"{id} {refResult o w z xs}\n"
    id := id + 1
  IO.FS.writeFile (dir ++ "/cases.txt") cases
  IO.FS.writeFile (dir ++ "/ref.out") refs
  IO.println s!"{id} cases written to {dir}"
  return 0

def compareCmd (refF gotF : String) : IO UInt32 := do
  let ref := ((← IO.FS.readFile refF).splitOn "\n").filter (· != "")
  let got := ((← IO.FS.readFile gotF).splitOn "\n").filter (· != "")
  let mut same := 0
  let mut bad := 0
  for (a, b) in ref.zip got do
    let ra := a.splitOn " "
    let rb := b.splitOn " "
    let ok := ra.length == 2 && rb.length ≥ 2 && rb.head? == ra.head? && rb.tail.all (· == ra[1]!) && ra[1]! != "error"
    if ok then same := same + 1
    else
      bad := bad + 1
      if bad ≤ 20 then IO.println s!"DIFF ref {a} | got {b}"
  IO.println s!"{same} agree, {bad} differ, {ref.length} reference lines, {got.length} threaded lines"
  return (if bad == 0 && ref.length == got.length then 0 else 1)

end ParAgree

def main : List String → IO UInt32
  | ["cases", dir] => ParAgree.casesCmd dir
  | ["compare", a, b] => ParAgree.compareCmd a b
  | _ => do IO.println "usage: noema-paragree cases DIR | compare REF GOT"; return 2
