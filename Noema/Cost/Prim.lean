import Noema.Cost.Graph
import Noema.Core.Machine
/-!
# The stated cost of every primitive (WG-6305)

Every machine step is one unit of work.  A primitive application is one step (`step`) plus, when it
touches data in proportion to its size, `Prim.dataWork` further unit operations: `CG.bulk n`, `n`
independent operations (copying `n` bytes, filling `n` slots) launched by a binary fork tree of
depth `⌈log₂ n⌉`.  They add `n + ⌈log₂ n⌉` to the work and `⌈log₂ n⌉ + 1` to the span.

**How a new primitive states its cost.**  `Prim.dataWork` matches on every constructor of `Prim`
with no catch-all: adding a primitive without stating its data work is a compile error here.  A
primitive that *applies a function to elements* (as `arrFold` and `arrMap` do) is not given a
formula: the machine runs it through its resumption primitive (`Prim.arrK`) and the cost graph of
each application is collected by the resumption frame, combined as `Prim.costMode` says
(`seq`: one after the other, `par`: side by side).  So:

| primitive (its own contribution, without evaluating its arguments) | work | span |
|---|---|---|
| scalar and inspection primitives (`intAdd`, `strByteAt`, `bytesGet`, `arrGet`, `arrLen` ...) | 1 | 1 |
| `arrSet`, `arrPush`, `bytesSet` (in place under unique ownership, see below) | 1 | 1 |
| `arrMake n x`, `bytesMake n b`, `arrSlice a o n`, `bytesSlice b o n` | `1 + n + ⌈log₂ n⌉` | `⌈log₂ n⌉ + 2` (`1` when `n = 0`) |
| `bytesConcat a b`, `strAppend a b` (`m = \|a\| + \|b\|`) | `1 + m + ⌈log₂ m⌉` | `⌈log₂ m⌉ + 2` |
| `arrMap a f`, `n` elements, the body of `f` costs work `w_i`, span `s_i` on element `i` | `1 + sum (w_i + 2) + ⌈log₂ n⌉` | `1 + ⌈log₂ n⌉ + max (s_i + 2)` |
| `arrFold a z f`, `n` elements, the two applications of `f` (to the accumulator, to the element) have body costs `u_i`, `v_i` | `1 + sum (u_i + v_i + 5)` | the same, as a sum of spans |

The `2` in `arrMap` is the machine step that applies `f` to the element and the one that writes the
result; the `5` in `arrFold` is the four steps that apply the curried function twice plus the
accumulation.  The exact graphs are those `Noema.Cost.cstep` builds; `Noema.Cost.Examples` checks
the whole thing by evaluation.  `arrMap` is the data-parallel primitive: its element applications
are independent behind a fork tree.  `arrFold` is a sequential left fold: its applications depend on
each other through the accumulator.

Unique ownership: `arrSet`, `arrPush` and `bytesSet` are charged one unit, which is the cost when
the buffer is not shared (the in-place update of WG-6253).  The reference machine does not track
sharing, so a program that updates a buffer it also keeps using pays a copy there that this model
does not charge: the later schedule-independence work (WG-6306) is where ownership is made a
checked property.  Unbounded `int` arithmetic is charged one unit whatever the magnitude.
-/
namespace Noema.Cost

/-- How the cost graphs of the successive applications of a resumed primitive combine. -/
inductive CostMode where
  /-- one after the other: each application depends on the previous one (a fold) -/
  | seq
  /-- side by side: the applications are independent (a map) -/
  | par
  deriving DecidableEq, Repr

/-- Depth of the fork tree that starts `n` applications: none for a sequential combination,
`⌈log₂ n⌉` dependent forks for independent ones. -/
def CostMode.fork : CostMode → Nat → Nat
  | .seq, _ => 0
  | .par, n => clog2 n

/-- The graph of a list of element applications' graphs. -/
def CostMode.comb (m : CostMode) (gs : List CG) : CG :=
  .seq (.chain (m.fork gs.length)) (match m with | .seq => seqAll gs | .par => parAll gs)

theorem CostMode.work_comb (m : CostMode) (gs : List CG) :
    (m.comb gs).work = m.fork gs.length + (gs.map CG.work).sum := by
  cases m
  · simp [CostMode.comb, CostMode.fork, CG.work, work_seqAll]
  · simp [CostMode.comb, CostMode.fork, CG.work, work_parAll]

theorem CostMode.steps_comb (m : CostMode) (gs : List CG) : (m.comb gs).steps = (gs.map CG.steps).sum := by
  cases m
  · simp [CostMode.comb, CG.steps, steps_seqAll]
  · simp [CostMode.comb, CG.steps, steps_parAll]

/-- **Span of the combination**: for `seq` the sum (a fold is as long as all its applications);
for `par` the fork depth plus the maximum (a map is as long as its fork tree and its longest
application). -/
theorem CostMode.span_comb (m : CostMode) (gs : List CG) :
    (m.comb gs).span = m.fork gs.length + match m with
      | .seq => (gs.map CG.span).sum
      | .par => listMax (gs.map CG.span) := by
  cases m
  · simp [CostMode.comb, CostMode.fork, CG.span, span_seqAll]
  · simp [CostMode.comb, CostMode.fork, CG.span, span_parAll]

/-! ## Data-parallel reduction (WG-6306)

`reduce` is not a kernel primitive: it is the library definition `Noema.Parallel.reduceFn`, a
recursion on index ranges whose two recursive calls are the function part and the argument of one
application, so the machine evaluates them side by side.  Its result is the fixed balanced tree
`Noema.Parallel.treeFold`.  **Stated cost** for `n >= 1` elements, where `fw` and `fs` are the work and
span of evaluating `(f x) y` for evaluated `x` and `y` (the application `app (app (var 0) (var 1))
(var 2)` in the environment `[f, x, y]`; 16 and 13 for a closure over a scalar primitive):

| | work | span |
|---|---|---|
| `reduce a f z`, `n >= 1` | `47 + (n - 1) * (65 + fw)` | `<= 37 + ⌈log₂ n⌉ * (23 + fs)`, equal when `n` is a power of two |
| `reduce a f z`, `n = 0` | `36` | `28` |

The shape is that of the balanced tree `treeReduce`: `n` leaves, `n - 1` combines, depth `⌈log₂ n⌉`
(its work and span are proved in `Noema.Cost.Spec`, `treeReduce_work` and `treeReduce_span`, for any leaf
and combine graphs).  A leaf (one element: the recursive call, the two tests and the `arrGet`) costs 47 work and 37
span; every internal node adds `65 + fw` work and `23 + fs` span (its call, tests, division, index
arithmetic and the two applications of the combining function; the two subtrees run side by side).
Counted per node the work and span shares are not those of one `treeReduce` instance (a combine's
span would exceed its work), so the stated contract is the closed form.  The numbers are the reference machine's, checked for the scalar closure
by `Noema.Cost.Examples`; the general formula in `fw` and `fs` is the contract a closure with a
heavier body is held to (each combine pays the closure's own cost). -/

/-- The stated work of `reduce` on `n >= 1` elements; `fw` is the work of one application of the
combining function. -/
def reduceWork (n fw : Nat) : Nat := 47 + (n - 1) * (65 + fw)

/-- The stated span bound of `reduce` on `n >= 1` elements; `fs` is the span of one application of
the combining function; equal when `n` is a power of two. -/
def reduceSpanBound (n fs : Nat) : Nat := 37 + clog2 n * (23 + fs)

end Noema.Cost

namespace Noema
open Noema.Cost

/-- How the resumption primitive of a higher-order primitive combines element applications.  Only
the resumption primitives (`arrFoldK`, `arrMapK`) are ever resumed. -/
def Prim.costMode : Prim → CostMode
  | .arrMapK _ _ => .par
  | _ => .seq

/-- The data size a value contributes to a primitive's work: bytes of a string or buffer, slots of
an array. -/
def Value.costLen : Value → Nat
  | .lit (.str s) => s.utf8ByteSize
  | .lit (.bytes b) => b.size
  | .arr xs => xs.size
  | _ => 0

/-- A non-negative `int` argument as a count (`0` for anything else). -/
def Value.costNat : Value → Nat
  | .lit (.int n) => n.toNat
  | _ => 0

/-- Number of decimal digits of an `int` argument. -/
def Value.costDigits : Value → Nat
  | .lit (.int n) => (toString n).length
  | _ => 0

/-- **The data work of a primitive application**: unit operations beyond its one machine step, all
independent of each other.  No catch-all case: a new primitive must be added here. -/
def Prim.dataWork (p : Prim) (vs : List Value) : Nat :=
  let a := vs.getD 0 default
  let b := vs.getD 1 default
  let c := vs.getD 2 default
  match p with
  -- sequences: proportional to the size of what is built or compared
  | .strAppend => a.costLen + b.costLen
  | .strEq | .strLt => min a.costLen b.costLen
  | .strLen => a.costLen
  | .strOfInt => a.costDigits
  | .strOfBytes => a.costLen
  | .strSlice => c.costNat
  | .bytesMake => a.costNat
  | .arrMake _ => a.costNat
  | .bytesSlice => c.costNat
  | .arrSlice _ => c.costNat
  | .bytesConcat => a.costLen + b.costLen
  -- constant time
  | .intAdd | .intSub | .intMul | .intDiv | .intMod | .intNeg | .intLt | .intLe | .intEq
  | .boolNot | .boolAnd | .boolOr | .boolEq
  | .strByteLen | .strByteAt
  | .u64Add | .u64Sub | .u64Mul | .u64AddChecked | .u64SubChecked | .u64MulChecked
  | .u64Lt | .u64Eq | .u64OfInt | .u64ToInt
  | .iBin _ _ | .iUn _ _ | .iCmp _ _ | .iConv _ _ | .iOfInt _ | .iToInt _
  | .charOfU32 | .charToU32 | .charCmp _
  | .fBin _ _ | .fUn _ _ | .fFma _ | .fCmp _ _ | .fUno _
  | .fExt | .fTrunc | .fOfInt _ | .fToInt _ | .fToIntSat _ _ | .fToBits _ | .fOfBits _
  | .bytesLen | .bytesGet _ | .bytesSet _
  | .arrLen _ | .arrGet _ | .arrSet _ | .arrPush _ | .arrEmpty _ => 0
  -- higher-order: the cost is that of the element applications, collected by the machine
  | .arrFold _ _ | .arrMap _ _ | .arrFoldK _ _ | .arrMapK _ _ => 0
  -- the reference machine does not evaluate foreign code
  | .callForeign _ _ _ => 0

end Noema
