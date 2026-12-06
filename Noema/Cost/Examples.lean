import Noema.Cost.Report
import Noema.Parallel.ReduceExpr
/-!
# Worked costs (WG-6305)

Each statement below is checked by the kernel (`decide` evaluates the cost machine): they pin the
stated work and span of the constructs and of the data-parallel primitives the language has.

* a primitive's arguments are evaluated side by side: `(1 + 2) + (3 + 4)` has span 8 against work 14,
  while the same four numbers added one after another through `let` have span 11 against work 12;
* `arrMap` over `n` elements: the work grows by 3 steps per element (the application, the body, the
  write into the result) and the span only by the depth of the two fork trees (`⌈log₂ n⌉` each), so
  doubling `n` adds 2 to the span;
* `arrFold` over `n` elements is a sequential left fold: the span grows with `n`;
* a failure and an effect request end the cost where the machine stops.
-/
set_option maxRecDepth 100000
namespace Noema.Cost.Examples
open Noema

/-- `(steps, work, span)` of evaluating a closed expression with no definitions. -/
def costOf (e : Expr) (fuel : Nat := 100000) : String × Nat × Nat × Nat :=
  let P : Program := { type? := fun _ => none, eff? := fun op => if op == "e" then some ⟨.unit, .int⟩ else none,
                       def? := fun _ => none }
  let r := crun P fuel (.start e)
  (outcomeBrief r.outcome, r.steps, r.cost.work, r.cost.span)

def lint (n : Int) : Expr := .lit (.int n)
def idf : Expr := .fn .int [] .int (.var 0)
/-- `fun acc => fun x => x + acc` -/
def addf : Expr := .fn .int [] (.arrow .int [] .int) (.fn .int [] .int (.prim .intAdd [.var 0, .var 2]))
def arr (n : Nat) : Expr := .prim (.arrMake .int) [lint n, lint 7]
def mapE (n : Nat) : Expr := .prim (.arrMap .int .int) [arr n, idf]
def foldE (n : Nat) : Expr := .prim (.arrFold .int .int) [arr n, lint 0, addf]

/-- Arguments run side by side. -/
example : costOf (.prim .intAdd [.prim .intAdd [lint 1, lint 2], .prim .intAdd [lint 3, lint 4]])
    = ("value", 14, 14, 8) := by decide
/-- `let` is sequential. -/
example : costOf (.letE (lint 1) (.letE (lint 2) (.prim .intAdd [.var 0, .var 1])))
    = ("value", 12, 12, 11) := by decide
/-- A function and its argument are evaluated side by side, then the body runs. -/
example : costOf (.app (.fn .int [] .int (.prim .intAdd [.var 0, lint 1])) (lint 5))
    = ("value", 11, 11, 9) := by decide

/-- `arrMap`: work linear, span almost flat (the two fork trees), for `n = 4, 8, 16`. -/
example : costOf (mapE 4) = ("value", 22, 30, 16) := by decide
example : costOf (mapE 8) = ("value", 34, 48, 18) := by decide
example : costOf (mapE 16) = ("value", 58, 82, 20) := by decide

/-- `arrFold`: work linear and span linear. -/
example : costOf (foldE 4) = ("value", 56, 62, 47) := by decide
example : costOf (foldE 8) = ("value", 100, 111, 84) := by decide
example : costOf (foldE 16) = ("value", 188, 208, 157) := by decide

/-- A failure ends the cost at the failing step; an effect request ends the segment. -/
example : costOf (.prim .intDiv [lint 1, lint 0]) = ("failed: division by zero", 5, 5, 4) := by decide
example : costOf (.perform "e" (.lit .unit)) = ("request e", 3, 3, 3) := by decide

/-! ### `reduce` (WG-6306)

The reference definition `Noema.Parallel.reduceFn` against its stated cost (`Noema.Cost.Prim`,
`reduceWork`, `reduceSpanBound`).  `fw` and `fs` are the work and span of one application of the
combining closure to two evaluated values: 16 and 13 for the closure over a scalar primitive, 20 and
16 for a closure whose body adds two more primitives. -/

def addClo : Value := .clo [] (.fn .int [] .int (.prim .intAdd [.var 2, .var 0]))
def addClo2 : Value :=
  .clo [] (.fn .int [] .int (.prim .intAdd [.prim .intAdd [.var 2, .var 0], .lit (.int 0)]))

/-- The integers `0 .. n - 1` (structural, so that the kernel can evaluate it). -/
def intList : Nat → List Value
  | 0 => []
  | n + 1 => intList n ++ [.lit (.int (n : Int))]

def ints (n : Nat) : Value := .arr ⟨intList n⟩

/-- `(outcome, work, span)` of `reduce a f 0` over `n` integers. -/
def reduceCost (c : Value) (n : Nat) (fuel : Nat := 1000000) : String × Nat × Nat :=
  let P : Program := { type? := fun _ => none, eff? := fun _ => none, def? := fun _ => none }
  let r := crun P fuel (.eval (Parallel.reduceEntry .int) [ints n, c, .lit (.int 0)] .nil [])
  (outcomeBrief r.outcome, r.cost.work, r.cost.span)

/-- The cost of one application of a combining closure. -/
def applyCost (c : Value) : Nat × Nat :=
  let P : Program := { type? := fun _ => none, eff? := fun _ => none, def? := fun _ => none }
  let r := crun P 100000 (.eval (.app (.app (.var 0) (.var 1)) (.var 2)) [c, .lit (.int 1), .lit (.int 2)] .nil [])
  (r.cost.work, r.cost.span)

example : applyCost addClo = (16, 13) := by decide
example : applyCost addClo2 = (20, 16) := by decide

/-- An empty array costs the call and the first test. -/
example : reduceCost addClo 0 = ("value", 36, 28) := by decide

/-- The stated work holds exactly and the stated span bound holds (with equality at powers of two),
for `n = 1 .. 20` and both closures. -/
example : (List.range 20).all (fun k =>
    let n := k + 1
    let r := reduceCost addClo n
    r.1 == "value" && r.2.1 == Cost.reduceWork n 16 && r.2.2 ≤ Cost.reduceSpanBound n 13 &&
      (if n = 1 ∨ n = 2 ∨ n = 4 ∨ n = 8 ∨ n = 16 then r.2.2 == Cost.reduceSpanBound n 13 else true)) = true := by
  decide
example : (List.range 12).all (fun k =>
    let n := k + 1
    let r := reduceCost addClo2 n
    r.1 == "value" && r.2.1 == Cost.reduceWork n 20 && r.2.2 ≤ Cost.reduceSpanBound n 16 &&
      (if n = 1 ∨ n = 2 ∨ n = 4 ∨ n = 8 then r.2.2 == Cost.reduceSpanBound n 16 else true)) = true := by
  decide

/-- Doubling the array adds 81 per element to the work and 36 to the span (`n = 64, 128`). -/
example : reduceCost addClo 64 = ("value", Cost.reduceWork 64 16, Cost.reduceSpanBound 64 13) := by decide
example : reduceCost addClo 128 = ("value", Cost.reduceWork 128 16, Cost.reduceSpanBound 128 13) := by decide

end Noema.Cost.Examples
