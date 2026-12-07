import Lean
import Noema
import NoemaShell.Ingest
import Samples.MapSamples
/-!
# Finite-map step counts (`lake exe noema-map-bench`, WG-6259)

The sample functions `Samples.Maps.hitsLoop` and `Samples.Maps.insLoop` (ingest subset, see
`Noema.Lib.Map`) are translated to kernel objects by the semantic ingestion (`NoemaShell.Ingest`),
type checked, and run on the kernel machine (`Noema.runFast`), which counts machine steps.

Each loop builds the map `0 … n-1` by inserting the keys in order, then runs `m` operations on that
one map: `hitsLoop n m k` runs `m` lookups of `k`; `insLoop n m k` runs `m` insertions of `k`, each
followed by a lookup.  The build is the same for every `m`, so the per-operation cost is the slope

    (steps(m = M) - steps(m = 0)) / M,

which cancels the build exactly.  The insertion column is the slope of `insLoop` minus the slope of
the hit lookup, so it is the insertion alone up to the lookup on the larger map (one level deeper at
most).  The result of every run is checked: `hitsLoop` must return `M` for a present key and `0`
for an absent one, and `insLoop` must return `M`.

Usage: `noema-map-bench [n ...]` (default `1000 10000 100000`).  Measurement only.
-/
namespace MapBench

open Noema

def pre : String := "lean"

def names : List String := ["Samples.Maps.hitsLoop", "Samples.Maps.insLoop"]

/-- Lookups per slope measurement. -/
def M : Nat := 100

/-- Ingests the two loops and their dependencies into a checked kernel snapshot. -/
def ingestSnapshot : IO Snapshot := do
  unsafe Lean.enableInitializersExecution
  Lean.initSearchPath (← Lean.findSysroot)
  let env ← Lean.importModules #[{ module := `Samples.MapSamples }] {} (loadExts := true)
  let ctx : Lean.Core.Context := { fileName := "<ingest>", fileMap := default }
  let ns := names.map String.toName
  let (ing0, _) ← ((NoemaShell.Ingest.ingest ns).run').toIO ctx { env }
  let ing := ing0.pruneTo (ns.map NoemaShell.Ingest.irName)
  match Ingest.translate pre ing.decls with
  | .error ds => throw (IO.userError s!"translate: {ds.map (·.msg)}")
  | .ok entries =>
    let snap : Snapshot := Snapshot.ofList entries
    match Check.checkSnapshot snap with
    | .ok () => pure snap
    | .error _ => throw (IO.userError "snapshot does not type check")

/-- Kernel steps of a run, and the integer it returned (if it returned one). -/
def steps (s : Snapshot) (e : Expr) : Nat × Option Int :=
  let (o, n) := runFast s.toProgram 10000000000 (.eval e [] [])
  match o with
  | .value (.lit (.int v)) => (n, some v)
  | _ => (n, none)

def nat (n : Nat) : Expr := .lit (.int n)
def int (k : Int) : Expr := .lit (.int k)

/-- `f n m k` for an ingested two-level loop `f`. -/
def loop (f : String) (n m : Nat) (k : Int) : Expr :=
  .app (.app (.app (.ref (pre ++ ".Samples.Maps." ++ f) []) (nat n)) (nat m)) (int k)

end MapBench

open MapBench in
def main (args : List String) : IO UInt32 := do
  let ns := if args.isEmpty then [1000, 10000, 100000] else args.filterMap String.toNat?
  let s ← ingestSnapshot
  IO.println "n\tbuild steps\tfind? hit steps/op\tfind? miss steps/op\tinsert steps/op\tcheck"
  let mut ok := true
  for n in ns do
    let (b, bv) := steps s (loop "hitsLoop" n 0 (Int.ofNat (n - 1)))
    let (h0, hv0) := steps s (loop "hitsLoop" n 0 (Int.ofNat (n - 1)))
    let (h1, hv1) := steps s (loop "hitsLoop" n M (Int.ofNat (n - 1)))
    let (m0, mv0) := steps s (loop "hitsLoop" n 0 (-1))
    let (m1, mv1) := steps s (loop "hitsLoop" n M (-1))
    let (i0, iv0) := steps s (loop "insLoop" n 0 (Int.ofNat n))
    let (i1, iv1) := steps s (loop "insLoop" n M (Int.ofNat n))
    let hitSlope := (h1 - h0) / M
    let missSlope := (m1 - m0) / M
    let insSlope := (i1 - i0) / M
    let good := bv == some 0 && hv0 == some 0 && hv1 == some (Int.ofNat M)
      && mv0 == some 0 && mv1 == some 0 && iv0 == some 0 && iv1 == some (Int.ofNat M)
    if !good then ok := false
    IO.println s!"{n}\t{b}\t{hitSlope}\t{missSlope}\t{insSlope - hitSlope}\t{if good then "ok" else "FAILED"}"
  return if ok then 0 else 1
