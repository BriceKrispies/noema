import NoemaTests.CBackendCorpus
import NoemaTests.PinnedGcc
import NoemaShell.NativeRun
/-!
# Agreement of the C backend with the reference machine (`lake exe noema-cbackend-test`, WG-6274, WG-6285)

For every case of `NoemaTests.CBackendCorpus.cases` (the native differential cases and the corpus
groups, 88 in all), the case runs as `runCase` does, with the native executable replaced by the C
backend:

1. the case is lowered to IR and run by the reference machine (`refRun`);
2. the ingested backend (`Codegen.Backend.emitC`) runs on the reference machine over the IR's
   mirror and returns the C text of the program;
3. the runtime (`codegen/runtime/noema_rt.c`) and that text are compiled by the pinned MinGW gcc
   tool object (`NoemaTests.PinnedGcc`: a `tool.run` in the OS sandbox, the backend's flags);
4. the executable runs in the sandbox (8 GiB memory cap) with the case's effective authority; its
   outcome line, console and exit code must equal the reference's.

Every case is built twice: the default runtime, and the collector's stress build (a 4 KiB
collection threshold, `-DNRT_GC_BYTES=4096`), so the collector runs at every few allocations.
A run-time input path check (the identity program applied to a value read from standard input)
runs in both builds.

Output goes under `out/cbackend/<case>/` (default build) and `out/cbackend-gc/<case>/`.
-/
open Noema Noema.Compile Noema.Authority Noema.Backend NoemaShell NativeTest

namespace NoemaTests.CBackendTest

mutual
/-- A closure value reduced to its function index: the C backend's closure holds only the
environment slots its body reads (the reference closure holds the whole environment), so the
environment of a closure that is part of a program's result is not part of what must agree. -/
def noClosureEnv : Noema.Json.J → Noema.Json.J
  | .obj kvs =>
    if kvs.any (·.1 == "clo") then .obj (kvs.filter (·.1 == "clo"))
    else .obj (noClosureEnvKvs kvs)
  | .arr xs => .arr (noClosureEnvList xs)
  | j => j
def noClosureEnvList : List Noema.Json.J → List Noema.Json.J
  | [] => []
  | x :: xs => noClosureEnv x :: noClosureEnvList xs
def noClosureEnvKvs : List (String × Noema.Json.J) → List (String × Noema.Json.J)
  | [] => []
  | (k, v) :: kvs => (k, noClosureEnv v) :: noClosureEnvKvs kvs
end

def sameOutcome (c ref : String) : Bool :=
  c == ref ||
  match Noema.Json.parse c, Noema.Json.parse ref with
  | .ok a, .ok b => (noClosureEnv a).render == (noClosureEnv b).render
  | _, _ => false

/-- The two build variants: the tool object's id, the output subdirectory and the extra flags. -/
def variants : List (String × String × List String) :=
  [("tool.cbackend", "cbackend", []),
   ("tool.cbackend-gc", "cbackend-gc", ["-DNRT_GC_BYTES=4096"])]

/-- Every generated program runs in the sandbox with this cap (8 GiB) and two minutes of CPU and wall time. -/
def sandboxLimits : NativeRun.RunLimits :=
  { memoryLimitBytes := 8 * 1024 * 1024 * 1024, cpuLimitMs := 120000, wallTimeoutMs := 120000 }

def dirName (s : String) : String := String.ofList (s.toList.map fun ch => if ch.isAlphanum then ch else '-')

/-- One case through the C backend in the build variant `tool`; returns the outcome line on agreement. -/
def runOne (repo : System.FilePath) (snap : Snapshot) (sub tool : String)
    (objs : List (ObjId × SemObject)) (rt : String) (c : Case) : ExceptT String IO String := do
  let s ← match snapshotOf c with
    | .ok s => pure s
    | .error e => throw s!"construction: {e}"
  if let .error _ := Check.checkSnapshot s then throw "ill-typed snapshot"
  let mainTy := match s.toProgram.def? "main" with
    | some d => d.ty
    | none => .unit
  let E := latentEffects mainTy
  if let .error _ := Check.infer s.toProgram [] E entry then throw "ill-typed entry"
  let prog ← match lower s entry with
    | .ok p => pure p
    | .error _ => throw "lowering failed"
  let man : AuthorityManifest :=
    { defaultManifest with requested := requestedOfEntry mainTy, permitted := c.permitted,
                           granted := c.granted, enforced := c.granted,
                           executionPolicy := "differential-test", artifactId := c.name }
  let eff := man.authority
  let (ro, rh) := refRun prog eff 50000000 1000 {} prog.start
  let refJson := ro.json
  check (refJson.startsWith c.expect) s!"reference outcome {refJson} does not start with {c.expect}"
  check (rh.console == c.console) s!"reference console {rh.console.quote} expected {c.console.quote}"
  let text ← match NoemaTests.CBackend.emitC objs prog eff (Noema.Compile.typeTable s) with
    | .ok t => pure t
    | .error e => throw s!"backend: {e}"
  let dir := repo / "out" / sub / dirName c.name
  IO.FS.createDirAll dir
  for d in c.dirs do IO.FS.createDirAll (dir / d)
  let src := rt ++ "\n" ++ text
  IO.FS.writeFile (dir / "program.c") src
  let built : Except String ByteArray ← PinnedGcc.compileC repo snap tool src
  let exe ← match built with
    | .ok b => pure b
    | .error e => throw s!"gcc: {e}"
  IO.FS.writeBinFile (dir / "program.exe") exe
  let r ←(NativeRun.runNative (dir / "program.exe") eff dir sandboxLimits : IO _)
  check (!r.timedOut && !r.memoryLimitHit && !r.cpuLimitHit) "C run hit a sandbox limit"
  check (sameOutcome r.outcome refJson)
    s!"C outcome {r.outcome.quote} differs from reference {refJson} (exit {r.exitCode}, stderr {r.stderr.quote})"
  check (r.console == rh.console) s!"C console {r.console.quote} differs from reference {rh.console.quote}"
  check (r.exitCode.toNat == ro.exitCode) s!"exit code {r.exitCode} expected {ro.exitCode}"
  return s!"{r.outcome} exit={r.exitCode}"

/-- The run-time input path: the identity program is applied to each value, which the test feeds as
one line of hex on standard input (the encoding of `Noema.DataVal`).  The values are those the C
runtime represents exactly (no 128-bit or unrepresentable constructors). -/
def inputValues : List (String × Noema.DataVal) :=
  let lst : List Noema.DataVal → Noema.DataVal :=
    fun xs => xs.foldr (fun x acc => .con "lean.List" 1 [x, acc]) (.con "lean.List" 0 [])
  [ ("list", lst [.lit (.int 1), .lit (.int 2), .lit (.int 3)]),
    ("empty list", lst []),
    ("int extremes", lst [.lit (.int (-9223372036854775808)), .lit (.int 9223372036854775807), .lit (.int 0)]) ]

def inputCheck (repo : System.FilePath) (snap : Snapshot) (sub tool : String)
    (objs : List (ObjId × SemObject)) (rt : String) : ExceptT String IO (List String) := do
  let s ← match snapshotOf NoemaTests.CBackendCorpus.identityCase with
    | .ok s => pure s
    | .error e => throw s!"construction: {e}"
  let prog ← match lower s (.ref "ident" []) with
    | .ok p => pure p
    | .error _ => throw "lowering failed"
  let eff : EffectiveAuthority := EffectiveAuthority.none
  let text ← match NoemaTests.CBackend.emitCInput objs prog eff (Noema.Compile.typeTable s) with
    | .ok t => pure t
    | .error e => throw s!"backend: {e}"
  let dir := repo / "out" / sub / "input-identity"
  IO.FS.createDirAll dir
  let src := rt ++ "\n" ++ text
  let built : Except String ByteArray ← PinnedGcc.compileC repo snap tool src
  let exe ← match built with
    | .ok b => pure b
    | .error e => throw s!"gcc: {e}"
  IO.FS.writeBinFile (dir / "program.exe") exe
  let mut out := []
  for (name, d) in inputValues do
    let hex := Noema.Persist.hexStr (Noema.DataVal.encode d)
    let expected := (RunOutcome.value d.toIR).json
    let r ← (NativeRun.runNative (dir / "program.exe") eff dir sandboxLimits (hex ++ "\n") : IO _)
    check (!r.timedOut && !r.memoryLimitHit && !r.cpuLimitHit) s!"input {name}: sandbox limit"
    check (sameOutcome r.outcome expected)
      s!"input {name}: C outcome {r.outcome.quote} differs from {expected.quote} (exit {r.exitCode})"
    out := out ++ [s!"input {name}: {r.outcome}"]
  return out

end NoemaTests.CBackendTest

open NoemaTests.CBackendTest in
/-- `--warm`: provisions the pinned gcc (its data copy) and exits, so that the test and the fixpoint
run in parallel lanes find it ready (`scripts/test.sh`, untimed step). -/
def main (args : List String) : IO UInt32 := do
  let repo ← IO.currentDir
  if args == ["--warm"] then
    match ← NoemaTests.PinnedGcc.driverSnapshot repo (variants.map fun (id, _, flags) => (id, flags)) with
    | .ok _ => return 0
    | .error e => do IO.println s!"FAIL gcc: {e}"; return 1
  let rt ← IO.FS.readFile (repo / "codegen" / "runtime" / "noema_rt.c")
  let rt := rt ++ (← IO.FS.readFile (repo / "codegen" / "runtime" / "noema_win.c"))
  let rt := rt ++ (← IO.FS.readFile (repo / "codegen" / "runtime" / "noema_fx_file.c"))
  let objs ← match ← NoemaTests.CBackend.ingestBackend with
    | .ok o => pure o
    | .error e => do IO.println s!"FAIL ingest: {e}"; return 1
  IO.println s!"ingested the backend: {objs.length} objects"
  let snap ← match ← NoemaTests.PinnedGcc.driverSnapshot repo (variants.map fun (id, _, flags) => (id, flags)) with
    | .ok s => pure s
    | .error e => do IO.println s!"FAIL gcc: {e}"; return 1
  let cases := NoemaTests.CBackendCorpus.cases
  let mut failures := 0
  for (tool, sub, _) in variants do
    let mut passed := 0
    let mut skipped := 0
    let mut failed := 0
    for c in cases do
      match ← (runOne repo snap sub tool objs rt c).run with
      | .ok info =>
        if info.startsWith "SKIP" then
          skipped := skipped + 1
          IO.println s!"[{sub}] {c.name}: {info}"
        else
          passed := passed + 1
          IO.println s!"[{sub}] PASS {c.name}: {info}"
      | .error e =>
        failed := failed + 1
        IO.println s!"[{sub}] FAIL {c.name}: {e}"
    match ← (inputCheck repo snap sub tool objs rt).run with
    | .ok lines => for l in lines do IO.println s!"[{sub}] PASS {l}"
    | .error e => failed := failed + 1; IO.println s!"[{sub}] FAIL input: {e}"
    IO.println s!"[{sub}] {passed} agree with the reference, {skipped} skipped, {failed} disagree"
    failures := failures + failed
  return (if failures == 0 then 0 else 1)
