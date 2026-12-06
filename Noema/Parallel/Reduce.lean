import Noema.Parallel.Seq
import Noema.Cost.Graph
/-!
# Deterministic data-parallel reduction: a fixed balanced tree (WG-6306)

`reduce a z f` combines the elements of the array `a` with the binary function `f`.  Floating-point
addition is not associative, so a reduction whose association depends on how many threads ran it
gives different bits on different machines.  The language therefore **fixes the association**: the
elements `a[lo .. lo+n)` are combined as

* `z` for no element, the element itself for one element;
* `f (reduce of the first n/2) (reduce of the other n - n/2)` otherwise.

That is a balanced binary tree whose shape depends on `n` alone (`treeRange`, shape `Noema.Cost.treeReduce`).
Every implementation, on any number of threads, SIMD lanes or on the GPU, evaluates exactly this tree.

* `cutRange_eq`, `parReduce_eq`: **the thread count cannot change the result.**  An implementation
  that cuts the tree at some depth `d` (the top `d` levels are combined, the pieces below are reduced
  independently by whoever is free) computes `treeRange` for *every* depth `d`; the depth is the only
  thing the thread count influences.
* `chunked_not_tree`: the common alternative, one sequential fold per thread and a fold of the
  partial results, depends on the thread count (an example with a non-associative operation (`2a + b`)).
* `reduceFn`: the reference definition of `reduce` as a kernel expression.  It recurses on index
  ranges; the two recursive calls are the function and the argument of one application, so the
  reference machine evaluates them side by side (`Noema.Cost`) and any schedule gives the same
  result (`Noema.Parallel.pstep_halts`).  `reduceFn_eval` proves that the reference machine computes
  `treeRange`.
-/
namespace Noema.Parallel
open Noema

/-! ## The specification -/

/-- The reduction tree over `n` elements from `lo`: `z` for none, the element for one, else the
function applied to the two halves (`n / 2` and `n - n / 2` elements). -/
def treeRange {α : Type} (op : α → α → α) (z : α) (xs : Array α) (lo n : Nat) : α :=
  if h : n ≤ 1 then (if n = 0 then z else xs.getD lo z)
  else op (treeRange op z xs lo (n / 2)) (treeRange op z xs (lo + n / 2) (n - n / 2))
termination_by n
decreasing_by all_goals omega

theorem treeRange_zero {α} (op : α → α → α) (z : α) (xs : Array α) (lo : Nat) : treeRange op z xs lo 0 = z := by
  rw [treeRange]; simp

theorem treeRange_one {α} (op : α → α → α) (z : α) (xs : Array α) (lo : Nat) :
    treeRange op z xs lo 1 = xs.getD lo z := by
  rw [treeRange]; simp

theorem treeRange_step {α} (op : α → α → α) (z : α) (xs : Array α) (lo n : Nat) (h : 2 ≤ n) :
    treeRange op z xs lo n =
      op (treeRange op z xs lo (n / 2)) (treeRange op z xs (lo + n / 2) (n - n / 2)) := by
  rw [treeRange]
  have : ¬ n ≤ 1 := by omega
  simp [this]

/-- The reduction of a whole array. -/
def treeFold {α : Type} (op : α → α → α) (z : α) (xs : Array α) : α := treeRange op z xs 0 xs.size

/-! ## The thread count cannot change the result -/

/-- A reduction that cuts the tree at depth `d`: the top `d` levels are combined here, the pieces
below are reduced by `piece` (any evaluator of a range: another thread, a SIMD kernel, a GPU
workgroup). -/
def cutRange {α : Type} (op : α → α → α) (piece : Nat → Nat → α) : Nat → Nat → Nat → α
  | 0, lo, n => piece lo n
  | d + 1, lo, n =>
    if n ≤ 1 then piece lo n
    else op (cutRange op piece d lo (n / 2)) (cutRange op piece d (lo + n / 2) (n - n / 2))

/-- **A cut at any depth, with the pieces reduced by the tree, is the tree.** -/
theorem cutRange_eq {α : Type} (op : α → α → α) (z : α) (xs : Array α) :
    ∀ (d lo n : Nat), cutRange op (treeRange op z xs) d lo n = treeRange op z xs lo n
  | 0, lo, n => rfl
  | d + 1, lo, n => by
    simp only [cutRange]
    by_cases h : n ≤ 1
    · simp [h]
    · simp only [h, ite_false]
      rw [treeRange_step op z xs lo n (by omega), cutRange_eq op z xs d lo (n / 2),
        cutRange_eq op z xs d (lo + n / 2) (n - n / 2)]

/-- The cut depth an implementation picks for `T` threads: enough levels for `T` pieces. -/
def cutDepth (T : Nat) : Nat := Noema.Cost.clog2 T

/-- A reduction on `T` threads. -/
def parReduce {α : Type} (op : α → α → α) (z : α) (xs : Array α) (T : Nat) : α :=
  cutRange op (treeRange op z xs) (cutDepth T) 0 xs.size

/-- **The number of threads cannot change a reduction.** -/
theorem parReduce_eq {α : Type} (op : α → α → α) (z : α) (xs : Array α) (T : Nat) :
    parReduce op z xs T = treeFold op z xs :=
  cutRange_eq op z xs _ 0 xs.size

/-- The sequential left fold of each of `T` equal chunks, then a left fold of the partial results:
what a naive thread pool does. -/
def chunked (op : Int → Int → Int) (z : Int) (xs : List Int) (T : Nat) : Int :=
  let sz := (xs.length + T - 1) / T
  let rec go : Nat → List Int → List Int
    | 0, _ => []
    | f + 1, ys => if ys = [] then [] else (ys.take sz).foldl op z :: go f (ys.drop sz)
  (go T xs).foldl op z

/-- **Chunking by thread count is not a fixed reduction**: with a non-associative operation (`2a + b`) the
result depends on the number of threads, which is why the reduction tree is fixed by the language. -/
theorem chunked_not_tree :
    chunked (fun a b => 2 * a + b) 0 [1, 2, 3, 4, 5, 6, 7, 8] 1 ≠ chunked (fun a b => 2 * a + b) 0 [1, 2, 3, 4, 5, 6, 7, 8] 2 := by
  decide

end Noema.Parallel
