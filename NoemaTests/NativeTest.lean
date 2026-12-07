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
3. generate Lean (`genLean`), build it (`NativeBuild.buildNative`) and run the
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
  { name := "fibonacci (recursion through a global)"
    defs := [("fib", Ty.fn1 .int .int,
        lam "n" .int .int (.ite (lt (v "n") (int 2)) (v "n")
          (add (.app (.ref "fib" []) (sub (v "n") (int 1))) (.app (.ref "fib" []) (sub (v "n") (int 2)))))),
      main1 .int (.app (.ref "fib" []) (int 20))]
    expect := "{\"outcome\":\"value\",\"value\":{\"int\":6765}}" },
  { name := "mutual recursion (even/odd)"
    defs := [("isEven", Ty.fn1 .int .bool,
        lam "n" .int .bool (.ite (eq (v "n") (int 0)) (bool true) (.app (.ref "isOdd" []) (sub (v "n") (int 1))))),
      ("isOdd", Ty.fn1 .int .bool,
        lam "n" .int .bool (.ite (eq (v "n") (int 0)) (bool false) (.app (.ref "isEven" []) (sub (v "n") (int 1))))),
      main1 .bool (.app (.ref "isEven" []) (int 1001))]
    expect := "{\"outcome\":\"value\",\"value\":{\"bool\":false}}" },
  { name := "ADT list: range, map, fold"
    types := [("List", listTy)]
    defs := [rangeDef, mapDef, sumDef,
      main1 .int (.letE "xs" (.app (.ref "range" []) (int 10))
        (.app (.ref "sum" []) (app2 (.ref "map" []) (lam "x" .int .int (mul (v "x") (v "x"))) (v "xs"))))]
    expect := "{\"outcome\":\"value\",\"value\":{\"int\":385}}" },
  { name := "ADT list value"
    types := [("List", listTy)]
    defs := [rangeDef, mapDef,
      main1 L (app2 (.ref "map" []) (lam "x" .int .int (add (v "x") (int 100))) (.app (.ref "range" []) (int 2)))]
    expect := "{\"outcome\":\"value\",\"value\":{\"con\":\"List\",\"tag\":1,\"fields\":[{\"int\":102},{\"con\":\"List\",\"tag\":1,\"fields\":[{\"int\":101},{\"con\":\"List\",\"tag\":0,\"fields\":[]}]}]}}" },
  { name := "closures capturing variables"
    defs := [main1 .int
      (.letE "a" (int 10)
        (.letE "add" (lam "x" .int .int (add (v "x") (v "a")))
          (.letE "mk" (lam "y" .int (Ty.fn1 .int .int) (lam "z" .int .int (add (mul (v "y") (v "z")) (v "a"))))
            (add (.app (v "add") (int 5)) (app2 (v "mk") (int 3) (int 4))))))]
    expect := "{\"outcome\":\"value\",\"value\":{\"int\":37}}" },
  { name := "closure as result value"
    defs := [main1 (Ty.fn1 .int .int)
      (.letE "a" (int 10) (.app (lam "y" .int (Ty.fn1 .int .int) (lam "z" .int .int (add (v "y") (v "a")))) (int 3)))]
    expect := "{\"outcome\":\"value\",\"value\":{\"clo\":" },
  { name := "strings: append, len, ofInt"
    defs := [main1 .str
      (.letE "s" (str "héllo wörld")
        (.prim .strAppend [.prim .strAppend [str "n=", .prim .strOfInt [mul (.prim .strLen [v "s"]) (int (-7))]], str "!\n\"q\""]))]
    expect := "{\"outcome\":\"value\",\"value\":{\"str\":\"n=-77!\\n\\\"q\\\"\"}}" },
  { name := "u64 checked overflow fails"
    defs := [main1 .u64
      (.letE "x" (.prim .u64AddChecked [u64 1, u64 2])
        (.prim .u64MulChecked [u64 9223372036854775808, v "x"]))]
    expect := "{\"outcome\":\"failed\",\"message\":\"u64 overflow\"}" },
  { name := "division by zero fails"
    defs := [main1 .int (.letE "n" (int 7) (.prim .intDiv [int 10, sub (v "n") (v "n")]))]
    expect := "{\"outcome\":\"failed\",\"message\":\"division by zero\"}" },
  { name := "explicit fail inside case"
    types := [("List", listTy)]
    defs := [rangeDef,
      main1 .int (.case (.app (.ref "range" []) (int 2)) [([], int 0), (["h", "t"], .fail .int "boom: non-empty")])]
    expect := "{\"outcome\":\"failed\",\"message\":\"boom: non-empty\"}" },
  { name := "console write with grant"
    defs := [main1 .int consoleProg [consoleW]]
    permitted := [⟨.consoleWrite, .any⟩]
    granted := Policy.consoleChannels
    expect := "{\"outcome\":\"value\",\"value\":{\"int\":42}}"
    console := "hello\nworld" },
  { name := "console write without grant (denied)"
    defs := [main1 .int consoleProg [consoleW]]
    permitted := [⟨.consoleWrite, .any⟩]
    granted := []
    expect := "{\"outcome\":\"denied\",\"op\":\"host.console.write\",\"message\":\"authority denied: not authorized" },
  { name := "fs write+read inside grant"
    defs := [main1 .str (.letE "_w" (fsWrite "out/result.txt" "payload-123") (.perform fsR (str "out/result.txt"))) [fsW, fsR]]
    permitted := [⟨.fsWrite, .any⟩, ⟨.fsRead, .any⟩]
    granted := [⟨.fsWrite, .path ["out"]⟩, ⟨.fsRead, .path ["out"]⟩]
    dirs := ["out", "other"]
    expect := "{\"outcome\":\"value\",\"value\":{\"str\":\"payload-123\"}}"
    files := [("out/result.txt", some "payload-123")] },
  { name := "fs write outside grant (denied)"
    defs := [main1 .unit (fsWrite "other/escape.txt" "x") [fsW]]
    permitted := [⟨.fsWrite, .any⟩]
    granted := [⟨.fsWrite, .path ["out"]⟩]
    dirs := ["out", "other"]
    expect := "{\"outcome\":\"denied\",\"op\":\"host.fs.write\",\"message\":\"authority denied: not authorized"
    files := [("other/escape.txt", none)] },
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

/-- One case.  With `warm`, the case stops once its program is built (the same generated source and
the same `buildNative` call, so the content-addressed cache entry is the one the timed run reuses);
nothing runs and no reference is computed (`--warm`, used by `scripts/test.sh` in its untimed step). -/
def runCase (repo root : System.FilePath) (c : Case) (warm : Bool := false) : ExceptT String IO String := do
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
  -- native
  let built ← match ← (NativeBuild.buildNative repo (genLean prog man (snapshotTypes s prog)) (ensure := false) : IO _) with
    | .ok b => pure b
    | .error f => throw f.render
  if warm then return s!"built{if built.cached then " (cached)" else ""}"
  let dir := root / (String.ofList (c.name.toList.map fun ch => if ch.isAlphanum then ch else '-'))
  IO.FS.createDirAll dir
  for d in c.dirs do IO.FS.createDirAll (dir / d)
  let r ← (NativeRun.runNative built.exe eff dir : IO _)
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
  return s!"{r.outcome} exit={r.exitCode}{if built.cached then " (cached build)" else ""}"

end NativeTest

open NativeTest in
def runMain (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun rest => do
  let warm := rest.contains "--warm"
  let repo ← IO.currentDir
  match ← (NativeBuild.ensureRuntime repo).run with
  | .error f => IO.println s!"FAIL runtime: {f.render}"; return 1
  | .ok () => pure ()
  let root := repo / "out" / "native-test" / toString (← IO.monoMsNow)
  unless warm do IO.FS.createDirAll root
  let mut failures := 0
  -- the cases are independent (each has its own directory and a cached program): they run side by
  -- side, one task each, and are reported in order (WG-6324)
  let tasks ← cases.mapM fun c => do pure (c, ← IO.asTask ((runCase repo root c warm).run))
  for (c, t) in tasks do
    match ← IO.ofExcept (← IO.wait t) with
    | .ok info => IO.println s!"PASS {c.name}: {info}"
    | .error e => failures := failures + 1; IO.println s!"FAIL {c.name}: {e}"
  IO.println s!"{cases.length - failures}/{cases.length} passed"
  return (if failures == 0 then 0 else 1)
