import Noema.Core.Syntax
import Noema.Graph.Object
/-!
# Benchmark statistics (pure)

The measuring side of the benchmark harness (`NoemaShell.Bench`) does the timing; every
number derived from samples is computed here, in integer arithmetic only (no floating point,
so a summary is reproducible from its samples and a verdict from two summaries).

* `summarize` — nearest-rank percentiles (p10 … p95), minimum, maximum and mean of a sample
  list (nanoseconds, or any natural-number unit).
* `noisePermille` — the spread of one measurement as a share of its median, in parts per
  thousand: `(p90 - p10) / (2 * p50)`.  A benchmark that moves less than this between
  repetitions of the same build cannot show a change of that size.
* `compare` — verdict between a baseline and a candidate summary: `slower` / `faster` only when
  the medians differ by more than the larger of the two noise floors (and of `minPermille`),
  otherwise `withinNoise`.
* `Gen.chain` — a large generated snapshot (a chain of `n` typed definitions) for the
  `incr.check` benchmark.
-/
namespace Noema.Bench

def sortNat (xs : List Nat) : List Nat := (xs.toArray.qsort (· < ·)).toList

/-- Nearest-rank percentile `p` (0..100) of an ascending list; `0` for the empty list. -/
def percentile (sorted : List Nat) (p : Nat) : Nat :=
  match sorted.length with
  | 0 => 0
  | n =>
    let rank := (p * n + 99) / 100
    sorted.getD ((if rank = 0 then 1 else rank) - 1) 0

structure Summary where
  n : Nat
  min : Nat
  p10 : Nat
  p25 : Nat
  p50 : Nat
  p75 : Nat
  p90 : Nat
  p95 : Nat
  max : Nat
  mean : Nat
  deriving Repr, Inhabited, DecidableEq

def summarize (xs : List Nat) : Summary :=
  let s := sortNat xs
  { n := s.length, min := s.headD 0, p10 := percentile s 10, p25 := percentile s 25,
    p50 := percentile s 50, p75 := percentile s 75, p90 := percentile s 90, p95 := percentile s 95,
    max := (s.reverse).headD 0, mean := if s.length = 0 then 0 else s.foldl (· + ·) 0 / s.length }

/-- Spread of a measurement relative to its median, in parts per thousand. -/
def noisePermille (s : Summary) : Nat :=
  if s.p50 = 0 then 0 else (s.p90 - s.p10) * 500 / s.p50

inductive Verdict where
  | faster | slower | withinNoise
  deriving Repr, Inhabited, DecidableEq

def Verdict.name : Verdict → String
  | .faster => "faster" | .slower => "slower" | .withinNoise => "within-noise"

structure Comparison where
  /-- (candidate median − baseline median) / baseline median, in parts per thousand (negative = faster) -/
  deltaPermille : Int
  /-- the threshold the delta had to exceed: max of both noise floors and `minPermille` -/
  thresholdPermille : Nat
  verdict : Verdict
  deriving Repr, Inhabited

/-- Compare a candidate (`b`) against a baseline (`a`).  `minPermille` is the floor under the
noise (default 2%) so a perfectly steady pair of measurements still needs a real change. -/
def compare (a b : Summary) (minPermille : Nat := 20) : Comparison :=
  let thr := Nat.max minPermille (Nat.max (noisePermille a) (noisePermille b))
  let delta : Int :=
    if a.p50 = 0 then 0 else ((b.p50 : Int) - (a.p50 : Int)) * 1000 / (a.p50 : Int)
  { deltaPermille := delta, thresholdPermille := thr,
    verdict := if delta > (thr : Int) then .slower else if delta < -(thr : Int) then .faster else .withinNoise }

/-- Swapping baseline and candidate swaps the verdict (the threshold is symmetric). -/
theorem compare_threshold_symm (a b : Summary) (m : Nat) :
    (compare a b m).thresholdPermille = (compare b a m).thresholdPermille := by
  simp only [compare]
  have h : (noisePermille a).max (noisePermille b) = (noisePermille b).max (noisePermille a) := Nat.max_comm _ _
  rw [h]

namespace Gen

/-- Identity of the `i`-th generated definition (zero padded: ids sort in index order). -/
def id (i : Nat) : String :=
  let s := toString i
  "bench.gen/d" ++ String.ofList (List.replicate (7 - s.length) '0') ++ s

/-- `d0 = fn x => x`, `d_i = fn x => d_{i-1} x + i`: `n` definitions, each depending on the
previous one, each with a typed body of a few nodes. -/
def chain (n : Nat) : Snapshot :=
  Snapshot.ofList <| (List.range n).map fun i =>
    (id i, SemObject.defn
      { params := 0, ty := .arrow .int [] .int,
        body := match i with
          | 0 => .fn .int [] .int (.var 0)
          | k + 1 => .fn .int [] .int
              (.prim .intAdd [.app (.ref (id k) []) (.var 0), .lit (.int (k + 1))]) })

/-- `n` definitions that all depend only on `d0` (a wide snapshot: small dependency closures). -/
def wide (n : Nat) : Snapshot :=
  Snapshot.ofList <| (List.range n).map fun i =>
    (id i, SemObject.defn
      { params := 0, ty := .arrow .int [] .int,
        body := match i with
          | 0 => .fn .int [] .int (.var 0)
          | k + 1 => .fn .int [] .int
              (.prim .intAdd [.app (.ref (id 0) []) (.var 0), .lit (.int (k + 1))]) })

end Gen
end Noema.Bench
