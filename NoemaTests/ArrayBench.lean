import Noema
import NoemaShell.NativeBuild
import NoemaShell.NativeRun
/-!
# Array and byte-buffer measurement (`lake exe noemaarraybench`, WG-6253)

Each case is a loop `go : int -> τ -> τ` (counter first, buffer last) that performs `n`
sequential updates on a buffer, and `main () = len (go 0 init)`.  Every case is run on

* the kernel CEK machine (`Noema.runFast`),
* the verified IR machine (`Noema.Backend.refRun`),
* the native backend (`genLean`, built and run in the sandbox; wall time includes process
  start-up, which the `n = 0` row measures).

Wall-clock milliseconds are printed per run.  This is a measurement program, not a test:
it checks only that every run returns the expected length.

Usage: `noema-array-bench [n ...]` (default `1000000`).
-/
open Noema Noema.Compile Noema.Authority Noema.Backend NoemaShell

namespace ArrayBench

/-- Buffer size for the `set` cases (updates go to index `i % size`). -/
def size : Int := 1024

def loopDef (bufTy : Ty) (n : Nat) (update : NExpr) : Bool → DefId × Ty × NExpr
  | true =>
    -- buffer first: the buffer is captured by the partial application `go b`
    ("go", Ty.fn2 bufTy .int bufTy,
      .fn "go" "b" bufTy [] (.arrow .int [] bufTy)
        (N.lam "i" .int bufTy
          (.ite (N.eq (N.v "i") (N.int n)) (N.v "b")
            (N.app2 (N.v "go") update (N.add (N.v "i") (N.int 1))))))
  | false =>
  ("go", Ty.fn2 .int bufTy bufTy,
    .fn "go" "i" .int [] (.arrow bufTy [] bufTy)
      (N.lam "b" bufTy bufTy
        (.ite (N.eq (N.v "i") (N.int n)) (N.v "b")
          (N.app2 (N.v "go") (N.add (N.v "i") (N.int 1)) update))))

def idx : NExpr := .prim .intMod [N.v "i", N.int size]

structure Case where
  name : String
  bufTy : Ty
  init : NExpr
  update : NExpr
  len : NExpr → NExpr
  expect : Nat → Int
  /-- curry the buffer before the counter (only run for `n ≤ 100000`) -/
  bufFirst : Bool := false
  /-- replaces the loop: `main () = body n` (used to exercise `fold`/`map`) -/
  body : Option (Nat → NExpr) := none

def cases : List Case := [
  { name := "bytes set u8", bufTy := .bytes,
    init := .prim .bytesMake [N.int size, .lit (.u8 0)],
    update := .prim (.bytesSet (.int .u8)) [N.v "b", idx, .lit (.u8 7)],
    len := fun e => .prim .bytesLen [e], expect := fun _ => size },
  { name := "array u32 set", bufTy := .array .u32,
    init := .prim (.arrMake .u32) [N.int size, .lit (.u32 0)],
    update := .prim (.arrSet .u32) [N.v "b", idx, .lit (.u32 7)],
    len := fun e => .prim (.arrLen .u32) [e], expect := fun _ => size },
  { name := "array u32 push", bufTy := .array .u32,
    init := .prim (.arrMake .u32) [N.int 0, .lit (.u32 0)],
    update := .prim (.arrPush .u32) [N.v "b", .lit (.u32 7)],
    len := fun e => .prim (.arrLen .u32) [e], expect := fun n => n },
  { name := "array u32 push, buffer curried first", bufTy := .array .u32,
    init := .prim (.arrMake .u32) [N.int 0, .lit (.u32 0)],
    update := .prim (.arrPush .u32) [N.v "b", .lit (.u32 7)],
    len := fun e => .prim (.arrLen .u32) [e], expect := fun n => n, bufFirst := true },
  { name := "array int map then fold", bufTy := .array .int, init := N.int 0, update := N.v "b",
    len := id, expect := fun n => 9 * n,
    body := some fun n =>
      .prim (.arrFold .int .int)
        [.prim (.arrMap .int .int) [.prim (.arrMake .int) [N.int n, N.int 3],
           N.lam "x" .int .int (N.mul (N.v "x") (N.v "x"))],
         N.int 0,
         N.lam "acc" .int (.arrow .int [] .int) (N.lam "y" .int .int (N.add (N.v "acc") (N.v "y")))] }
]

def snapshotOf (c : Case) (n : Nat) : Except String Snapshot := do
  let mut s := Snapshot.empty
  let call := if c.bufFirst then N.app2 (.ref "go" []) c.init (N.int 0) else N.app2 (.ref "go" []) (N.int 0) c.init
  let mainBody := match c.body with
    | some b => b n
    | none => c.len call
  let defs := [loopDef c.bufTy n c.update c.bufFirst,
    ("main", Ty.fn1 .unit .int, N.lam "_u" .unit .int mainBody)]
  for (nm, ty, body) in defs do
    let b ← body.toDB []
    s := s.insert nm (.defn ⟨0, ty, b⟩)
  return s

def entry : Expr := .app (.ref "main" []) (.lit .unit)

def ms (t0 t1 : Nat) : String :=
  let us := (t1 - t0) / 1000
  s!"{us / 1000}.{toString (us % 1000 + 1000) |>.drop 1}"

def runCase (repo root : System.FilePath) (c : Case) (n : Nat) : ExceptT String IO Unit := do
  let s ← match snapshotOf c n with
    | .ok s => pure s
    | .error e => throw s!"construction: {e}"
  if let .error _ := Check.checkSnapshot s then throw "ill-typed snapshot"
  if let .error _ := Check.infer s.toProgram [] [] entry then throw "ill-typed entry"
  let want := c.expect n
  -- kernel CEK machine
  let t0 ← IO.monoNanosNow
  let (ko, steps) := runFast s.toProgram 1000000000 (.eval entry [] [])
  let kok := match ko with | .value (.lit (.int v)) => v == want | _ => false
  let t1 ← IO.monoNanosNow
  -- IR machine
  let prog ← match lower s entry with
    | .ok p => pure p
    | .error _ => throw "lowering failed"
  let eff := defaultManifest.authority
  let t2 ← IO.monoNanosNow
  let (ro, _) := refRun prog eff 1000000000 10 {} prog.start
  let rok := match ro with | .value (.lit (.int v)) => v == want | _ => false
  let t3 ← IO.monoNanosNow
  -- native backend
  let man : AuthorityManifest :=
    { defaultManifest with requested := [], executionPolicy := "measurement", artifactId := c.name }
  let built ← match ← (NativeBuild.buildNative repo (genLean prog man) (ensure := false) : IO _) with
    | .ok b => pure b
    | .error f => throw f.render
  let dir := root / s!"{c.name.replace " " "-"}-{n}"
  IO.FS.createDirAll dir
  let limits : NativeRun.RunLimits :=
    { memoryLimitBytes := 1024 * 1024 * 1024, cpuLimitMs := 600000, wallTimeoutMs := 600000 }
  let t4 ← IO.monoNanosNow
  let r ← (NativeRun.runNative built.exe man.authority dir limits : IO _)
  let t5 ← IO.monoNanosNow
  let nok := (r.outcome.splitOn s!"\"int\":{want}}").length > 1
  IO.println s!"{c.name}\tn={n}\tkernel {ms t0 t1} ms ({steps} steps{if kok then "" else ", WRONG"})\tIR {ms t2 t3} ms{if rok then "" else " (WRONG)"}\tnative {ms t4 t5} ms{if nok then "" else s!" (WRONG: {r.outcome} exit {r.exitCode} {r.stderr.take 300})"}"

end ArrayBench

open ArrayBench in
def main (args : List String) : IO UInt32 := do
  let ns := if args.isEmpty then [1000000] else args.filterMap String.toNat?
  let repo ← IO.currentDir
  match ← (NativeBuild.ensureRuntime repo).run with
  | .error f => IO.println s!"FAIL runtime: {f.render}"; return 1
  | .ok () => pure ()
  let root := repo / "out" / "array-bench" / toString (← IO.monoMsNow)
  IO.FS.createDirAll root
  for c in cases do
    for n in ns.filter (fun n => !c.bufFirst || n ≤ 100000) do
      match ← (runCase repo root c n).run with
      | .ok () => pure ()
      | .error e => IO.println s!"{c.name}\tn={n}\tERROR {e}"
  return 0
