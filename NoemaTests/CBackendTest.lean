import NoemaTests.NativeTest
import NoemaTests.CBackend
import NoemaShell.NativeRun
/-!
# Agreement of the C backend with the reference machine (`lake exe noema-cbackend-test`, WG-6274)

For every case of the native differential test (`NativeTest.cases`), the case runs as `runCase`
does, with the native executable replaced by the C backend:

1. the case is lowered to IR and run by the reference machine (`refRun`);
2. the ingested backend (`Codegen.Backend.emitC`) runs on the reference machine over the IR's
   mirror and returns the C text of the program;
3. the runtime (`codegen/runtime/noema_rt.c`) and that text are compiled with the pinned MinGW gcc
   (flags `-O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11`);
4. the executable runs in the sandbox with the case's effective authority; its outcome line,
   console and exit code must equal the reference's.

Output goes under `out/cbackend/<case>/`.
-/
open Noema Noema.Compile Noema.Authority Noema.Backend NoemaShell NativeTest

namespace NoemaTests.CBackendTest

/-- The pinned MinGW gcc (as in `plugins/nyn/CEmitProbe.lean`). -/
def gccPath : String := "C:/ProgramData/mingw64/mingw64/bin/gcc.exe"

def cflags : List String :=
  ["-O2", "-fwrapv", "-fno-strict-aliasing", "-ffp-contract=off", "-std=gnu11", "-w"]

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

/-- One case through the C backend; returns the outcome line on agreement. -/
def runOne (root : System.FilePath) (objs : List (ObjId × SemObject)) (rt : String)
    (c : Case) : ExceptT String IO String := do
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
  let dir := root / (String.ofList (c.name.toList.map fun ch => if ch.isAlphanum then ch else '-'))
  IO.FS.createDirAll dir
  for d in c.dirs do IO.FS.createDirAll (dir / d)
  IO.FS.writeFile (dir / "program.c") (rt ++ "\n" ++ text)
  let args := (cflags ++ ["-o", (dir / "program.exe").toString, (dir / "program.c").toString]).toArray
  let g ← (IO.Process.output { cmd := gccPath, args } : IO _)
  unless g.exitCode == 0 do throw s!"gcc: {g.stderr.take 600}"
  let r ← (NativeRun.runNative (dir / "program.exe") eff dir : IO _)
  check (!r.timedOut && !r.memoryLimitHit && !r.cpuLimitHit) "C run hit a sandbox limit"
  check (sameOutcome r.outcome refJson)
    s!"C outcome {r.outcome.quote} differs from reference {refJson} (exit {r.exitCode}, stderr {r.stderr.quote})"
  check (r.console == rh.console) s!"C console {r.console.quote} differs from reference {rh.console.quote}"
  check (r.exitCode.toNat == ro.exitCode) s!"exit code {r.exitCode} expected {ro.exitCode}"
  return s!"{r.outcome} exit={r.exitCode}"

end NoemaTests.CBackendTest

open NoemaTests.CBackendTest in
def main : IO UInt32 := do
  let repo ← IO.currentDir
  let root := repo / "out" / "cbackend"
  IO.FS.createDirAll root
  let rt ← IO.FS.readFile (repo / "codegen" / "runtime" / "noema_rt.c")
  let objs ← match ← NoemaTests.CBackend.ingestBackend with
    | .ok o => pure o
    | .error e => do IO.println s!"FAIL ingest: {e}"; return 1
  IO.println s!"ingested the backend: {objs.length} objects"
  let mut failures := 0
  let mut skipped := 0
  let mut passed := 0
  for c in NativeTest.cases do
    match ← (runOne root objs rt c).run with
    | .ok info =>
      if info.startsWith "SKIP" then
        skipped := skipped + 1
        IO.println s!"{c.name}: {info}"
      else
        passed := passed + 1
        IO.println s!"PASS {c.name}: {info}"
    | .error e =>
      failures := failures + 1
      IO.println s!"FAIL {c.name}: {e}"
  IO.println s!"{passed} agree with the reference, {skipped} skipped (effects), {failures} disagree"
  return (if failures == 0 then 0 else 1)
