import Noema.Cost.Prim
/-!
# What a data-parallel primitive must state (WG-6305)

The language has two data-parallel primitives with their own cost rule, `arrMap` (independent
applications, `CostMode.par`) and `arrFold` (a sequential left fold, `CostMode.seq`); and the
first-order bulk primitives (`arrMake`, `arrSlice`, `bytesMake`, `bytesSlice`, `bytesConcat`,
`strAppend`, ...) whose data work `Prim.dataWork` states as `n` independent unit operations behind a
fork tree (`CG.bulk n`: work `n + ⌈log₂ n⌉`, span `⌈log₂ n⌉ + 1`).

A new data-parallel primitive is added in one of two ways, and states its cost in the same place:

1. **First-order** (`gather`, `scatter` with distinct indices, `arrFill`, ...): give its
   `Prim.dataWork` case (the compiler refuses a `Prim` without one).  Work `1 + n + ⌈log₂ n⌉`, span
   `⌈log₂ n⌉ + 2`.  A `scatter` whose indices may collide must also fix the winner by a rule that
   does not depend on schedule (the largest source index), which costs a segmented reduction: it
   states the cost of that reduction, not `bulk n`.
2. **Higher-order** (`reduce`, `scan`, `filter`): the machine runs it through a resumption primitive
   (`Prim.arrK`); the frame collects the cost graphs of the applications and `Prim.costMode` says how
   they combine.  A combination that is neither `seq` nor `par` (a reduction tree) adds a
   `CostMode` constructor with its `comb` graph and its three lemmas (`work_comb`, `steps_comb`,
   `span_comb`), as `treeReduce` below does for a balanced reduction.

Target statements, the primitive's own contribution without evaluating its arguments (`n` elements, one application of the combining function costing work `c` and span
`d`, one element costing work `a` and span `b`):

| primitive | work | span |
|---|---|---|
| `map` | `n * (a + 2) + 1` | `b + 2 + 1 + ⌈log₂ n⌉` |
| `fold` (sequential) | `n * (a + k)` | `n * (b + k)` |
| `reduce` (balanced tree, fixed order) | `n * a + (n - 1) * c` | `b + ⌈log₂ n⌉ * d` |
| `scan` (up-sweep and down-sweep) | `2 * n * a + 2 * (n - 1) * c` | `b + 2 * ⌈log₂ n⌉ * d` |
| `gather`, `scatter` (distinct indices) | `n + ⌈log₂ n⌉` | `⌈log₂ n⌉ + 1` |
| `filter` (scan, then scatter) | `O(n)` | `O(log n)` |

Only `map`, `fold` and the bulk primitives exist today; their statements are proved from the machine
(see `Noema.Cost.Examples` for the kernel-checked instances).  `reduce` is proved below as a graph
statement; the reference definition of `reduce` (WG-6306, `Noema.Parallel.reduceFn`) states its
measured contract in `Noema.Cost.Prim` (`reduceWork`, `reduceSpanBound`).  `scan` and `filter` are
listed as the targets they must meet, not proved.
-/
namespace Noema.Cost

/-- The graph of a balanced binary reduction of `n` leaves, each costing the graph `leaf`, each
combine costing the graph `comb`: the two halves side by side, then one combine. -/
def treeReduce (leaf comb : CG) (n : Nat) : CG :=
  if h : n ≤ 1 then (if n = 0 then .nil else leaf)
  else .seq (.par (treeReduce leaf comb (n / 2)) (treeReduce leaf comb ((n + 1) / 2))) comb
termination_by n
decreasing_by all_goals omega

theorem treeReduce_work (leaf comb : CG) : ∀ n, 1 ≤ n →
    (treeReduce leaf comb n).work = n * leaf.work + (n - 1) * comb.work := by
  intro n
  induction n using Nat.strongRecOn with
  | _ n ih =>
    intro hn
    rw [treeReduce]
    by_cases h1 : n ≤ 1
    · have : n = 1 := by omega
      subst this; simp
    · simp only [h1, dite_false, CG.work]
      have e1 := ih (n / 2) (by omega) (by omega)
      have e2 := ih ((n + 1) / 2) (by omega) (by omega)
      rw [e1, e2]
      have hsum : n / 2 + (n + 1) / 2 = n := by omega
      have : (n / 2 - 1) + ((n + 1) / 2 - 1) + 1 = n - 1 := by omega
      calc _ = (n / 2 + (n + 1) / 2) * leaf.work + ((n / 2 - 1) + ((n + 1) / 2 - 1) + 1) * comb.work := by
              simp only [Nat.add_mul, Nat.one_mul]; omega
        _ = _ := by rw [hsum, this]

theorem treeReduce_span (leaf comb : CG) : ∀ n, 1 ≤ n →
    (treeReduce leaf comb n).span = leaf.span + clog2 n * comb.span := by
  intro n
  induction n using Nat.strongRecOn with
  | _ n ih =>
    intro hn
    rw [treeReduce]
    by_cases h1 : n ≤ 1
    · have : n = 1 := by omega
      subst this; simp [clog2_le_one]
    · simp only [h1, dite_false, CG.span]
      have e1 := ih (n / 2) (by omega) (by omega)
      have e2 := ih ((n + 1) / 2) (by omega) (by omega)
      rw [e1, e2, clog2_step (by omega : 2 ≤ n)]
      have hm := Nat.mul_le_mul_right comb.span (clog2_mono (by omega : n / 2 ≤ (n + 1) / 2))
      rw [Nat.add_mul, Nat.one_mul]
      omega

end Noema.Cost
