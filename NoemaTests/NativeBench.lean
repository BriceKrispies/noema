import Noema
import NoemaShell.NativeBuild
/-!
# Native backend benchmark (`lake exe noemanativebench`)

A fixed set of programs, each a snapshot whose `main : unit -> τ` is run as `main ()`:

* **factorial** — non-tail-recursive `fact 20`, called 200 000 times from a tail-recursive
  driver over a pair `(i, acc)` (`acc := (acc + fact 20) % 1000003`);
* **fold** — a tail-recursive builder makes a list of 10^6 integers, then a tail-recursive
  left fold (state: pair of list and accumulator) sums it;
* **string** — a tail-recursive loop appends `toString i ++ ","` for i = 100 000 .. 1 and
  returns the length.

Method: each program is type checked, lowered (`Noema.Compile.lower`), generated
(`Noema.Backend.genLean`) and built (`NoemaShell.NativeBuild.buildWithRuntime`, `-O2`; the build
is timed separately for each program).  The executable is then run directly (no
sandbox, no host effects) `runs` times; the wall time of each run (process start to exit,
`IO.monoMsNow`) is recorded and the minimum and median are printed.  The outcome line must
contain the expected value, computed here in Lean.  A run that crashes (for example a stack
overflow of a non-loop recursion) is reported with its exit code.

Arguments: `[runs]` (default 3).
-/
open Noema Noema.Compile Noema.Authority Noema.Backend NoemaShell

namespace NativeBench

def listTy : TypeDecl := ⟨1, [⟨"nil", []⟩, ⟨"cons", [.tvar 0, .adt "List" [.tvar 0]]⟩]⟩
def pairTy : TypeDecl := ⟨2, [⟨"p", [.tvar 0, .tvar 1]⟩]⟩
def L : Ty := .adt "List" [.int]
def P (a b : Ty) : Ty := .adt "P" [a, b]
def nil : NExpr := .con "List" [.int] 0 []
def cons (h t : NExpr) : NExpr := .con "List" [.int] 1 [h, t]
def pr (a b : Ty) (x y : NExpr) : NExpr := .con "P" [a, b] 0 [x, y]

structure Bench where
  name : String
  defs : List (DefId × Ty × NExpr)
  expect : String

def main1 (cod : Ty) (body : NExpr) : DefId × Ty × NExpr :=
  ("main", Ty.fn1 .unit cod, N.lam "_u" .unit cod body)

open N in
def factBench (iters : Int) : Bench :=
  let pii := P .int .int
  { name := "factorial"
    defs := [
      ("fact", Ty.fn1 .int .int,
        .fn "fact" "n" .int [] .int
          (.ite (le (v "n") (int 0)) (int 1) (mul (v "n") (.app (v "fact") (sub (v "n") (int 1)))))),
      ("drive", Ty.fn1 pii .int,
        .fn "drive" "p" pii [] .int
          (.case (v "p") [(["i", "acc"],
            .ite (le (v "i") (int 0)) (v "acc")
              (.app (v "drive") (pr .int .int (sub (v "i") (int 1))
                (.prim .intMod [add (v "acc") (.app (.ref "fact" []) (int 20)), int 1000003]))))])),
      main1 .int (.app (.ref "drive" []) (pr .int .int (int iters) (int 0)))]
    expect := toString ((List.range iters.toNat).foldl (fun acc _ => (acc + 2432902008176640000) % 1000003) (0 : Int)) }

open N in
def foldBench (n : Int) : Bench :=
  let pli := P L .int
  { name := "fold"
    defs := [
      ("build", Ty.fn1 pli L,
        .fn "build" "p" pli [] L
          (.case (v "p") [(["acc", "n"],
            .ite (le (v "n") (int 0)) (v "acc")
              (.app (v "build") (pr L .int (cons (v "n") (v "acc")) (sub (v "n") (int 1)))))])),
      ("foldSum", Ty.fn1 pli .int,
        .fn "go" "p" pli [] .int
          (.case (v "p") [(["xs", "acc"],
            .case (v "xs") [([], v "acc"),
              (["h", "t"], .app (v "go") (pr L .int (v "t") (add (v "acc") (v "h"))))])])),
      main1 .int (.app (.ref "foldSum" []) (pr L .int (.app (.ref "build" []) (pr L .int nil (int n))) (int 0)))]
    expect := toString (n * (n + 1) / 2) }

open N in
def strBench (n : Nat) : Bench :=
  let pis := P .int .str
  { name := "string"
    defs := [
      ("sb", Ty.fn1 pis .str,
        .fn "sb" "p" pis [] .str
          (.case (v "p") [(["i", "s"],
            .ite (le (v "i") (int 0)) (v "s")
              (.app (v "sb") (pr .int .str (sub (v "i") (int 1))
                (.prim .strAppend [v "s", .prim .strAppend [.prim .strOfInt [v "i"], str ","]]))))])),
      main1 .int (.prim .strLen [.app (.ref "sb" []) (pr .int .str (int n) (str ""))])]
    expect := toString ((List.range n).foldl (fun acc i => acc + (toString (i + 1)).length + 1) 0) }

def benches : List Bench := [factBench 200000, foldBench 1000000, strBench 100000]

def snapshotOf (b : Bench) : Except String Snapshot := do
  let mut s := Snapshot.empty
  for (t, d) in hostTypes ++ [("List", listTy), ("P", pairTy)] do s := s.insert t (.type d)
  for (op, d) in hostEffects do s := s.insert op (.effect d)
  for (n, ty, body) in b.defs do
    s := s.insert n (.defn ⟨0, ty, ← body.toDB []⟩)
  return s

def entry : Expr := .app (.ref "main" []) (.lit .unit)

def prepare (repo root : System.FilePath) (b : Bench) : ExceptT String IO (System.FilePath × Nat) := do
  let s ← match snapshotOf b with
    | .ok s => pure s
    | .error e => throw s!"construction: {e}"
  if let .error es := Check.checkSnapshot s then throw s!"ill-typed snapshot ({es.length} objects)"
  let prog ← match lower s entry with
    | .ok p => pure p
    | .error _ => throw "lowering failed"
  let start ← IO.monoMsNow
  match ← (NativeBuild.buildWithRuntime repo root (genLean prog defaultManifest (snapshotTypes s prog)) : IO _) with
  | .ok built => pure (built.exe, (← IO.monoMsNow) - start)
  | .error f => throw f.render

def median (xs : List Nat) : Nat :=
  let s := xs.mergeSort (fun a b => decide (a ≤ b))
  s.getD (s.length / 2) 0

end NativeBench

open NativeBench in
def main (args : List String) : IO UInt32 := IO.FS.withTempDir fun root => do
  let runs := (args.head?.bind String.toNat?).getD 3
  let repo ← IO.currentDir
  match ← (NativeBuild.ensureRuntime repo).run with
  | .error f => IO.println s!"FAIL runtime: {f.render}"; return 1
  | .ok () => pure ()
  let mut failures := 0
  for b in benches do
    match ← (prepare repo root b).run with
    | .error e => failures := failures + 1; IO.println s!"FAIL {b.name}: {e}"
    | .ok (exe, buildMs) =>
      IO.println s!"BUILD {b.name}: {buildMs} ms"
      let mut times : List Nat := []
      let mut bad : Option String := none
      for _ in [0:runs] do
        let t0 ← IO.monoMsNow
        let o ← IO.Process.output { cmd := exe.toString }
        let t1 ← IO.monoMsNow
        times := times ++ [t1 - t0]
        let line := (o.stdout.trimAscii.toString.splitOn "\n").getLastD ""
        unless o.exitCode == 0 && (line.splitOn b.expect).length > 1 do
          bad := some s!"exit {o.exitCode}, outcome {line.quote}, stderr {o.stderr.take 200 |>.toString |>.quote}"
      match bad with
      | some m => failures := failures + 1; IO.println s!"FAIL {b.name}: {m} (times ms {times})"
      | none =>
        IO.println s!"BENCH {b.name}: min {times.foldl min (times.headD 0)} ms, median {median times} ms, runs {times}"
  return (if failures == 0 then 0 else 1)
