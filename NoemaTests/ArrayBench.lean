import Noema
import NoemaShell.NativeBuild
import NoemaShell.NativeRun
/-!
# Array and byte-buffer measurement (`lake exe noemaarraybench`, WG-6253)

Each case is a loop `go : int -> τ -> τ` (counter first, buffer last) that performs `n`
sequential updates on a buffer, and `main () = len (go 0 init)`.  Every case is run on

* the kernel CEK machine: the liveness-trimmed machine (`Noema.Compile.lrun`, WG-6279) by default,
  the reference machine (`Noema.runFast`) with `--ref`,
* the verified IR machine (`Noema.Backend.refRun`),
* the native backend (`genLean`, built and run in the sandbox; wall time includes process
  start-up, which the `n = 0` row measures).

Wall-clock milliseconds are printed per run.  This is a measurement program, not a test:
it checks only that every run returns the expected length.

Usage: `noema-array-bench [n ...] [--ref] [--no-native] [--no-ir] [--probe]` (default `n = 1000000`).
`--probe` runs the buffer-ownership probe instead: 200000 `bytesSet` updates on buffers of 2e3 .. 2e6
bytes, with the buffer last (`go i b`), let-bound (`let b2 = bytesSet b .. in go (i+1) b2`) and
captured by a closure that is applied once; the time must not grow with the size of the buffer.
-/
open Noema Noema.Compile Noema.Authority Noema.Backend NoemaShell

namespace ArrayBench

/-- Buffer size for the `set` cases (updates go to index `i % size`). -/
def size0 : Int := 1024

/-- How the loop passes the buffer: `last` is `go i b`; `first` curries the buffer before the counter;
`letBound` binds the updated buffer with `let` before the recursive call; `closure` updates the buffer
inside a closure that captures it and is applied once; `closureLet` captures a let-bound alias `b1`
(the update reads `b1`). -/
inductive Shape where
  | last | first | letBound | closure | closureLet
  deriving BEq

def loopDef (bufTy : Ty) (n : Nat) (update : NExpr) : Shape → DefId × Ty × NExpr
  | .letBound =>
  ("go", Ty.fn2 .int bufTy bufTy,
    .fn "go" "i" .int [] (.arrow bufTy [] bufTy)
      (N.lam "b" bufTy bufTy
        (.ite (N.eq (N.v "i") (N.int n)) (N.v "b")
          (.letE "b2" update (N.app2 (N.v "go") (N.add (N.v "i") (N.int 1)) (N.v "b2"))))))
  | .closure =>
  ("go", Ty.fn2 .int bufTy bufTy,
    .fn "go" "i" .int [] (.arrow bufTy [] bufTy)
      (N.lam "b" bufTy bufTy
        (.ite (N.eq (N.v "i") (N.int n)) (N.v "b")
          (.letE "f" (.fn "f" "u" .int [] bufTy update)
            (N.app2 (N.v "go") (N.add (N.v "i") (N.int 1)) (.app (N.v "f") (N.int 0)))))))
  | .closureLet =>
  ("go", Ty.fn2 .int bufTy bufTy,
    .fn "go" "i" .int [] (.arrow bufTy [] bufTy)
      (N.lam "b" bufTy bufTy
        (.ite (N.eq (N.v "i") (N.int n)) (N.v "b")
          (.letE "b1" (N.v "b") (.letE "f" (.fn "f" "u" .int [] bufTy update)
            (N.app2 (N.v "go") (N.add (N.v "i") (N.int 1)) (.app (N.v "f") (N.int 0))))))))
  | .first =>
    -- buffer first: the buffer is captured by the partial application `go b`
    ("go", Ty.fn2 bufTy .int bufTy,
      .fn "go" "b" bufTy [] (.arrow .int [] bufTy)
        (N.lam "i" .int bufTy
          (.ite (N.eq (N.v "i") (N.int n)) (N.v "b")
            (N.app2 (N.v "go") update (N.add (N.v "i") (N.int 1))))))
  | .last =>
  ("go", Ty.fn2 .int bufTy bufTy,
    .fn "go" "i" .int [] (.arrow bufTy [] bufTy)
      (N.lam "b" bufTy bufTy
        (.ite (N.eq (N.v "i") (N.int n)) (N.v "b")
          (N.app2 (N.v "go") (N.add (N.v "i") (N.int 1)) update))))

def idx (size : Int) : NExpr := .prim .intMod [N.v "i", N.int size]

structure Case where
  name : String
  bufTy : Ty
  init : NExpr
  update : NExpr
  len : NExpr → NExpr
  expect : Nat → Int
  /-- how the loop passes the buffer (`first`: only run for `n ≤ 100000`) -/
  shape : Shape := .last
  /-- replaces the loop: `main () = body n` (used to exercise `fold`/`map`) -/
  body : Option (Nat → NExpr) := none

def cases (size : Int) : List Case := [
  { name := "bytes set u8", bufTy := .bytes,
    init := .prim .bytesMake [N.int size, .lit (.u8 0)],
    update := .prim (.bytesSet (.int .u8)) [N.v "b", idx size, .lit (.u8 7)],
    len := fun e => .prim .bytesLen [e], expect := fun _ => size },
  { name := "array u32 set", bufTy := .array .u32,
    init := .prim (.arrMake .u32) [N.int size, .lit (.u32 0)],
    update := .prim (.arrSet .u32) [N.v "b", idx size, .lit (.u32 7)],
    len := fun e => .prim (.arrLen .u32) [e], expect := fun _ => size },
  { name := "array u32 push", bufTy := .array .u32,
    init := .prim (.arrMake .u32) [N.int 0, .lit (.u32 0)],
    update := .prim (.arrPush .u32) [N.v "b", .lit (.u32 7)],
    len := fun e => .prim (.arrLen .u32) [e], expect := fun n => n },
  { name := "array u32 push, buffer curried first", bufTy := .array .u32,
    init := .prim (.arrMake .u32) [N.int 0, .lit (.u32 0)],
    update := .prim (.arrPush .u32) [N.v "b", .lit (.u32 7)],
    len := fun e => .prim (.arrLen .u32) [e], expect := fun n => n, shape := .first },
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
  let call := if c.shape == .first then N.app2 (.ref "go" []) c.init (N.int 0) else N.app2 (.ref "go" []) (N.int 0) c.init
  let mainBody := match c.body with
    | some b => b n
    | none => c.len call
  let defs := [loopDef c.bufTy n c.update c.shape,
    ("main", Ty.fn1 .unit .int, N.lam "_u" .unit .int mainBody)]
  for (nm, ty, body) in defs do
    let b ← body.toDB []
    s := s.insert nm (.defn ⟨0, ty, b⟩)
  return s

def entry : Expr := .app (.ref "main" []) (.lit .unit)

def ms (t0 t1 : Nat) : String :=
  let us := (t1 - t0) / 1000
  s!"{us / 1000}.{toString (us % 1000 + 1000) |>.drop 1}"

structure Opts where
  ref : Bool := false
  noNative : Bool := false
  noIR : Bool := false

def runCase (repo root : System.FilePath) (o : Opts) (c : Case) (size : Int) (n : Nat) :
    ExceptT String IO Unit := do
  let s ← match snapshotOf c n with
    | .ok s => pure s
    | .error e => throw s!"construction: {e}"
  if let .error _ := Check.checkSnapshot s then throw "ill-typed snapshot"
  if let .error _ := Check.infer s.toProgram [] [] entry then throw "ill-typed entry"
  let want := c.expect n
  let prog ← match lower s entry with
    | .ok p => pure p
    | .error _ => throw "lowering failed"
  let some lp := liveProgram s entry | throw "annotation failed"
  -- kernel machine: trimmed (default) or reference
  let t0 ← IO.monoNanosNow
  let (ko, steps) : Outcome × Nat :=
    if o.ref then runFast s.toProgram 1000000000 (.eval entry [] [])
    else match liveRun lp 1000000000 with
      | (.value v, k) => (.value (match v with | .lit l => .lit l | _ => .lit .unit), k)
      | (_, k) => (.stuck "live", k)
  let kok := match ko with | .value (.lit (.int v)) => v == want | _ => false
  let t1 ← IO.monoNanosNow
  -- IR machine
  let eff := defaultManifest.authority
  let t2 ← IO.monoNanosNow
  let rok := if o.noIR then true else
    match (refRun prog eff 1000000000 10 {} prog.start).1 with
    | .value (.lit (.int v)) => v == want
    | _ => false
  let t3 ← IO.monoNanosNow
  let kn := if o.ref then "kernel (reference)" else "kernel (trimmed)"
  let irText := if o.noIR then "" else s!"	IR {ms t2 t3} ms{if rok then "" else " (WRONG)"}"
  if o.noNative then
    IO.println s!"{c.name}	size={size}	n={n}	{kn} {ms t0 t1} ms ({steps} steps{if kok then "" else ", WRONG"}){irText}"
    return
  -- native backend
  let man : AuthorityManifest :=
    { defaultManifest with requested := [], executionPolicy := "measurement", artifactId := c.name }
  let buildStart ← IO.monoNanosNow
  let built ← match ← (NativeBuild.buildWithRuntime repo (root / "builds") (genLean prog man) : IO _) with
    | .ok b => pure b
    | .error f => throw f.render
  let buildEnd ← IO.monoNanosNow
  let dir := root / s!"{c.name.replace " " "-"}-{n}"
  IO.FS.createDirAll dir
  let limits : NativeRun.RunLimits :=
    { memoryLimitBytes := 1024 * 1024 * 1024, cpuLimitMs := 600000, wallTimeoutMs := 600000 }
  let t4 ← IO.monoNanosNow
  let r ← (NativeRun.runNative built.exe man.authority dir limits : IO _)
  let t5 ← IO.monoNanosNow
  let nok := (r.outcome.splitOn s!"\"int\":{want}}").length > 1
  IO.println s!"{c.name}	n={n}	{kn} {ms t0 t1} ms ({steps} steps{if kok then "" else ", WRONG"}){irText}	native {ms t4 t5} ms (build {ms buildStart buildEnd} ms){if nok then "" else s!" (WRONG: {r.outcome} exit {r.exitCode} {r.stderr.take 300})"}"

/-- The buffer-ownership probe: `n` updates of a `size`-byte buffer, three ways of holding it. -/
def probeCases (size : Int) : List Case :=
  let upd : NExpr := .prim (.bytesSet (.int .u8)) [N.v "b", idx size, .lit (.u8 7)]
  let mk (name : String) (shape : Shape) : Case :=
    { name, bufTy := .bytes, init := .prim .bytesMake [N.int size, .lit (.u8 0)], update := upd,
      len := fun e => .prim .bytesLen [e], expect := fun _ => size, shape }
  let upd1 : NExpr := .prim (.bytesSet (.int .u8)) [N.v "b1", idx size, .lit (.u8 7)]
  [mk "bytes set, buffer last" .last, mk "bytes set, let-bound" .letBound,
   mk "bytes set, closure-captured" .closure,
   { mk "bytes set, closure over a let-bound alias" .closureLet with update := upd1 }]

end ArrayBench

open ArrayBench in
def main (args : List String) : IO UInt32 := IO.FS.withTempDir fun root => do
  let o : Opts := ⟨args.contains "--ref", args.contains "--no-native", args.contains "--no-ir"⟩
  let repo ← IO.currentDir
  if args.contains "--probe" then
    -- every case on the kernel machine only: the size of the buffer must not change the time
    let n := (args.filterMap String.toNat?).headD 200000
    for size in [2000, 20000, 200000, 2000000] do
      for c in probeCases size do
        match ← (runCase repo repo { o with noNative := true, noIR := true } c size n).run with
        | .ok () => pure ()
        | .error e => IO.println s!"{c.name}	size={size}	n={n}	ERROR {e}"
    return 0
  let ns := if args.all (fun a => a.startsWith "--") then [1000000] else args.filterMap String.toNat?
  if !o.noNative then
    match ← (NativeBuild.ensureRuntime repo).run with
    | .error f => IO.println s!"FAIL runtime: {f.render}"; return 1
    | .ok () => pure ()
  for c in cases size0 do
    for n in ns.filter (fun n => c.shape != .first || n ≤ 100000) do
      match ← (runCase repo root o c size0 n).run with
      | .ok () => pure ()
      | .error e => IO.println s!"{c.name}	n={n}	ERROR {e}"
  return 0
