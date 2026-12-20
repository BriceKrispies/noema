import NoemaShell.Telemetry
import Noema
import NoemaShell.NativeBuild
import NoemaShell.NativeRun
/-!
# Differential test of the native backend (`lake exe noemanativetest`)

Each case is a snapshot (built with the named-term helpers) whose `main : unit -E-> τ`
is run as `main ()`:

1. type check the snapshot and the entry (`checkSnapshot`, `infer`);
2. lower it (`Noema.Compile.lower`) and run the **reference**: the verified IR machine
   driven by `Noema.Backend.refRun` (host requests answered through the same pure
   `hostPlan` and a model host);
3. generate Lean (`genLean`), build it (`NativeBuild.buildWithRuntime`) and run the
   executable in the sandbox (`NativeRun.runNative`) with grants derived from the
   effective authority;
4. compare the JSON outcome line, the console output and the exit code, check the
   reference outcome against the expected one, and check files the native run must or
   must not have written.

Prints one `PASS`/`FAIL` line per case; exits non-zero if any case fails.
-/
open Noema Noema.Compile Noema.Authority Noema.Backend NoemaShell

namespace NativeTest

structure Case where
  name : String
  types : List (TypeId × TypeDecl) := []
  defs : List (DefId × Ty × NExpr)
  /-- kernel objects added as they are (the output of `Noema.Ingest.translate`) -/
  objects : List (ObjId × SemObject) := []
  permitted : Policy := []
  granted : Policy := []
  /-- directories created under the run's filesystem root -/
  dirs : List String := []
  /-- the reference outcome line must start with this -/
  expect : String
  /-- expected console output -/
  console : String := ""
  /-- files after the native run: `(path, some content)` must exist with that content,
  `(path, none)` must not exist -/
  files : List (String × Option String) := []
  /-- the reference machine's step budget for one drive -/
  fuel : Nat := 50000000

def listTy : TypeDecl := ⟨1, [⟨"nil", []⟩, ⟨"cons", [.tvar 0, .adt "List" [.tvar 0]]⟩]⟩
def L : Ty := .adt "List" [.int]
def nil : NExpr := .con "List" [.int] 0 []
def cons (h t : NExpr) : NExpr := .con "List" [.int] 1 [h, t]

open N in
def rangeDef : DefId × Ty × NExpr :=
  ("range", Ty.fn1 .int L,
    .fn "range" "n" .int [] L (.ite (le (v "n") (int 0)) nil (cons (v "n") (.app (v "range") (sub (v "n") (int 1))))))

open N in
def mapDef : DefId × Ty × NExpr :=
  ("map", Ty.fn2 (Ty.fn1 .int .int) L L,
    lam "f" (Ty.fn1 .int .int) (Ty.fn1 L L)
      (.fn "go" "xs" L [] L (.case (v "xs") [([], nil), (["h", "t"], cons (.app (v "f") (v "h")) (.app (v "go") (v "t")))])))

open N in
def sumDef : DefId × Ty × NExpr :=
  ("sum", Ty.fn1 L .int,
    .fn "sum" "xs" L [] .int (.case (v "xs") [([], int 0), (["h", "t"], add (v "h") (.app (v "sum") (v "t")))]))

def main1 (cod : Ty) (body : NExpr) (eff : List EffId := []) : DefId × Ty × NExpr :=
  ("main", Ty.fn1 .unit cod eff, N.lam "_u" .unit cod body eff)

def consoleW : EffId := "host.console.write"
def fsW : EffId := "host.fs.write"
def fsR : EffId := "host.fs.read"

def fsWrite (p d : String) : NExpr := .perform fsW (.con FsWriteTy [] 0 [N.str p, N.str d])

def consoleProg : NExpr :=
  .letE "_a" (.perform consoleW (N.str "hello\n")) (.letE "_b" (.perform consoleW (N.str "world")) (N.int 42))

open N in
def cases : List Case := [
  { name := "factorial (self recursion)"
    defs := [("fact", Ty.fn1 .int .int,
        .fn "fact" "n" .int [] .int
          (.ite (le (v "n") (int 0)) (int 1) (mul (v "n") (.app (v "fact") (sub (v "n") (int 1)))))),
      main1 .int (.app (.ref "fact" []) (int 20))]
    expect := "{\"outcome\":\"value\",\"value\":{\"int\":2432902008176640000}}" },
  { name := "console write with grant"
    defs := [main1 .int consoleProg [consoleW]]
    permitted := [⟨.consoleWrite, .any⟩]
    granted := Policy.consoleChannels
    expect := "{\"outcome\":\"value\",\"value\":{\"int\":42}}"
    console := "hello\nworld" },
  { name := "fs write+read inside grant"
    defs := [main1 .str (.letE "_w" (fsWrite "out/result.txt" "payload-123") (.perform fsR (str "out/result.txt"))) [fsW, fsR]]
    permitted := [⟨.fsWrite, .any⟩, ⟨.fsRead, .any⟩]
    granted := [⟨.fsWrite, .path ["out"]⟩, ⟨.fsRead, .path ["out"]⟩]
    dirs := ["out", "other"]
    expect := "{\"outcome\":\"value\",\"value\":{\"str\":\"payload-123\"}}"
    files := [("out/result.txt", some "payload-123")] },
  { name := "fs write climbing out of grant (denied)"
    defs := [main1 .unit (fsWrite "out/../other/escape.txt" "x") [fsW]]
    permitted := [⟨.fsWrite, .any⟩]
    granted := [⟨.fsWrite, .path ["out"]⟩]
    dirs := ["out", "other"]
    expect := "{\"outcome\":\"denied\",\"op\":\"host.fs.write\",\"message\":\"authority denied: rejected path component"
    files := [("other/escape.txt", none), ("escape.txt", none)] }
]

def snapshotOf (c : Case) : Except String Snapshot := do
  let mut s := Snapshot.empty
  for (t, d) in hostTypes ++ c.types do s := s.insert t (.type d)
  for (op, d) in hostEffects do s := s.insert op (.effect d)
  for (id, o) in c.objects do s := s.insert id o
  for (n, ty, body) in c.defs do
    let params := 0
    let b ← body.toDB []
    s := s.insert n (.defn ⟨params, ty, b⟩)
  return s

def entry : Expr := .app (.ref "main" []) (.lit .unit)

def check (b : Bool) (msg : String) : ExceptT String IO Unit := unless b do throw msg

/-- Exercise the former cache location using only this test's temporary files.
Even with matching source, the old executable must never be selected or overwritten. -/
def runCase (repo root : System.FilePath) (c : Case) : ExceptT String IO String := do
  let s ← match snapshotOf c with
    | .ok s => pure s
    | .error e => throw s!"construction: {e}"
  if let .error es := Check.checkSnapshot s then throw s!"ill-typed snapshot ({es.length} objects)"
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
  -- reference
  let (ro, rh) := refRun prog eff 50000000 1000 {} prog.start
  let refJson := ro.json
  check (refJson.startsWith c.expect) s!"reference outcome {refJson} does not start with {c.expect}"
  check (rh.console == c.console) s!"reference console {rh.console.quote} expected {c.console.quote}"
  let src := genLean prog man (snapshotTypes s prog)
  let builds := root / "builds"
  let legacy := builds / (← NativeBuild.inputHash repo src)
  IO.FS.createDirAll legacy
  IO.FS.writeFile (legacy / "Main.lean") src
  let stale := legacy / "prog.exe"
  IO.FS.writeFile stale "stale native output"
  let start ← IO.monoMsNow
  let built ← match ← (NativeBuild.buildWithRuntime repo builds src : IO _) with
    | .ok b => pure b
    | .error f => throw f.render
  let buildMs := (← IO.monoMsNow) - start
  check (built.dir.parent == some legacy && built.exe != stale && (← IO.FS.readFile stale) == "stale native output")
    "native build reused or overwrote a stale artifact"
  let dir := root / (String.ofList (c.name.toList.map fun ch => if ch.isAlphanum then ch else '-'))
  IO.FS.createDirAll dir
  for d in c.dirs do IO.FS.createDirAll (dir / d)
  let runStart ← IO.monoMsNow
  let r ← (NativeRun.runNative built.exe eff dir : IO _)
  let runMs := (← IO.monoMsNow) - runStart
  check (!r.timedOut && !r.memoryLimitHit && !r.cpuLimitHit) "native run hit a sandbox limit"
  check (r.outcome == refJson) s!"native outcome {r.outcome.quote} differs from reference {refJson} (exit {r.exitCode}, stderr {r.stderr.quote})"
  check (r.console == rh.console) s!"native console {r.console.quote} differs from reference {rh.console.quote}"
  check (r.exitCode.toNat == ro.exitCode) s!"exit code {r.exitCode} expected {ro.exitCode}"
  for (p, want) in c.files do
    let f := (p.splitOn "/").foldl (fun (acc : System.FilePath) (x : String) => acc / x) dir
    match want with
    | some content =>
      check (← f.pathExists) s!"expected file {p} missing"
      let got ← IO.FS.readFile f
      check (got == content) s!"file {p}: {got.quote} expected {content.quote}"
    | none => check (!(← f.pathExists)) s!"file {p} must not exist"
  return s!"{r.outcome} exit={r.exitCode} (build {buildMs} ms, run {runMs} ms)"

end NativeTest

open NativeTest in
def runMain (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun rest => do
  unless rest.isEmpty do IO.eprintln "usage: noema-native-test"; return 2
  let repo ← IO.currentDir
  match ← (NativeBuild.ensureRuntime repo).run with
  | .error f => IO.println s!"FAIL runtime: {f.render}"; return 1
  | .ok () => pure ()
  let mut failures := 0
  -- Each case owns all of its output, including the stale-file control.
  let tasks ← cases.mapM fun c => do
    let t ← IO.asTask (IO.FS.withTempDir fun root => (runCase repo root c).run) .dedicated
    pure (c, t)
  for (c, t) in tasks do
    match ← IO.ofExcept (← IO.wait t) with
    | .ok info => IO.println s!"PASS {c.name}: {info}"
    | .error e => failures := failures + 1; IO.println s!"FAIL {c.name}: {e}"
  IO.println s!"{cases.length - failures}/{cases.length} passed"
  return (if failures == 0 then 0 else 1)
