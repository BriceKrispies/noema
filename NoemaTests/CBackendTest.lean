import NoemaTests.CBackendCorpus
import NoemaTests.PinnedGcc
import NoemaShell.NativeRun
/-!
# Agreement of the C backend with the reference machine (`noema-cbackend-test`, WG-6274, WG-6285, WG-6324)

For every case of `NoemaTests.CBackendCorpus.cases` (the native differential cases and the corpus
groups), the case runs as `runCase` does, with the native executable replaced by the C backend:

1. the case is lowered to IR and run by the reference machine (`refRun`); its outcome, console and
   exit code are the reference;
2. the ingested backend (`Codegen.Backend.emitBatch`) runs on the reference machine over the mirrors
   of every case and returns one C text: program `i` is named `p<i>` (its entry `p<i>main_entry`),
   with one prelude and the runtime built with `NRT_BATCH` (`codegen/runtime/noema_rt.c`);
3. a dispatcher, appended to that text, runs the entries one after another in one process: a case's
   outcome ends the case by a long jump, not the process, and a marker line before and after each
   entry carries its number and its exit code;
4. the text is compiled once by the pinned MinGW gcc tool object (`NoemaTests.PinnedGcc`, with the
   backend's flags), and the executable runs twice in the sandbox (8 GiB memory cap) with the union of
   the cases' filesystem grants: once with the collector's default threshold, once with
   `--gc-stress` (a 4 KiB collection threshold, so the collector runs every few allocations);
5. each case's segment of each run's output is compared with the reference: outcome line, console
   and exit code.  A disagreement fails that case, in that run, by name.

The run-time input path (the identity program applied to a value read from standard input) is three
more entries of the same batch; they run first, so that they read their lines of standard input before
any case that reads standard input.  Each entry starts with an empty authority table and no input.

Output goes under `out/cbackend/`.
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

/-- The pinned gcc tool object the batch is compiled by, and its extra flags (none: the collector's
stress run is a run-time switch of the one executable). -/
def tool : String := "tool.cbackend"
def toolFlags : List String := []

/-- Each run's limits: 8 GiB of memory and four minutes of CPU and wall time. -/
def batchMemory : Nat := Codegen.C.spec.agreement.memoryBytes
def batchMs : Nat := Codegen.C.spec.agreement.wallMs

def dirName (s : String) : String := String.ofList (s.toList.map fun ch => if ch.isAlphanum then ch else '-')

/-- A C string literal of a path (backslashes and quotes escaped). -/
def cStr (s : String) : String :=
  "\"" ++ (s.replace "\\" "\\\\").replace "\"" "\\\"" ++ "\""

/-- A case prepared for the batch: its reference outcome and console, its filesystem root, and its
backend program. -/
structure Prepared where
  name : String
  eff : Noema.Authority.EffectiveAuthority
  refJson : String
  refConsole : String
  refExit : Nat
  root : System.FilePath
  xp : Codegen.Backend.XProgram

/-- A case's reference run and its backend program (no C compile). -/
def prepare (repo : System.FilePath) (sub : String) (c : Case) : ExceptT String IO Prepared := do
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
  let (ro, rh) := refRun prog eff c.fuel 1000 {} prog.start
  let refJson := ro.json
  check (refJson.startsWith c.expect) s!"reference outcome {refJson} does not start with {c.expect}"
  check (rh.console == c.console) s!"reference console {rh.console.quote} expected {c.console.quote}"
  let xp ← match NoemaTests.CBackend.xOfProgram s entry eff with
    | .ok x => pure x
    | .error e => throw s!"backend: {e}"
  let root := repo / "out" / sub / dirName c.name
  IO.FS.createDirAll root
  for d in c.dirs do IO.FS.createDirAll (root / d)
  pure { name := c.name, eff, refJson, refConsole := rh.console, refExit := ro.exitCode, root, xp }

/-- The run-time input path: the identity program is applied to each value, which the batch feeds as
one line of hex on standard input (the encoding of `Noema.DataVal`).  The values are those the C
runtime represents exactly (no 128-bit or unrepresentable constructors). -/
def inputValues : List (String × Noema.DataVal) :=
  let lst : List Noema.DataVal → Noema.DataVal :=
    fun xs => xs.foldr (fun x acc => .con "lean.List" 1 [x, acc]) (.con "lean.List" 0 [])
  [ ("list", lst [.lit (.int 1), .lit (.int 2), .lit (.int 3)]),
    ("empty list", lst []),
    ("int extremes", lst [.lit (.int (-9223372036854775808)), .lit (.int 9223372036854775807), .lit (.int 0)]) ]

/-- The dispatcher appended to the batch's C text.  Entry `i` is `entries[i]` = (function, filesystem
root); its input is reset first, and each entry is bracketed by a begin and an end marker line.
Arguments: `--out FILE` sends the output to FILE (a sandbox keeps only the first 16 MiB of standard
output); `--gc-stress` lowers the collection threshold to 4 KiB, for the whole run. -/
def dispatcher (entries : List (String × String)) : String :=
  let roots := ", ".intercalate (entries.map fun e => cStr e.2)
  let fns := ", ".intercalate (entries.map fun e => e.1)
  String.join [
    "\nstatic const char *const noema_roots[] = { " ++ roots ++ " };\n",
    "static uint8_t *(*const noema_entries[])(void) = { " ++ fns ++ " };\n",
    s!"#define NOEMA_BATCH_N {entries.length}\n",
    "static void noema_batch_prologue(void) { (void)noema_entries[0](); }\n",
    "int main(int argc, char **argv) {\n",
    "  int i;\n",
    "  nrt_stack_base = (uintptr_t)__builtin_frame_address(0);\n",
    "  nrt_stack_init();\n",
    "  nrt_stack_limit = nrt_stack_base - ((uintptr_t)1 << 20) + ((uintptr_t)64 << 10);\n",
    "  { int code = 0; if (nbk_enter(argc, argv, noema_batch_prologue, &code)) return code; }\n",
    "  for (i = 1; i < argc; i++) {\n",
    "    if (strcmp(argv[i], \"--gc-stress\") == 0) {\n",
    "      gc_base = 4096;\n",
    "      gc_threshold = 4096;\n",
    "    } else if (strcmp(argv[i], \"--out\") == 0 && i + 1 < argc) {\n",
    "      if (!nrt_redirect_stdout(argv[i + 1])) return 15;\n",
    "      i++;\n",
    "    } else {\n",
    "      return 15;\n",
    "    }\n",
    "  }\n",
    "#ifdef _WIN32\n",
    "  _setmode(_fileno(stdout), _O_BINARY);\n",
    "  _setmode(_fileno(stdin), _O_BINARY);\n",
    "#endif\n",
    "  for (i = 0; i < NOEMA_BATCH_N; i++) {\n",
    "    int code = 0;\n",
    "    printf(\"@@noema-case %d begin\\n\", i);\n",
    "    fs_root = noema_roots[i];\n",
    "    input_read = 0;\n",
    "    gc_inhibit = 0;\n",
    "    nrt_authority_reset();\n",
    "    if (setjmp(nrt_case_jb) == 0) {\n",
    "      V v = noema_entries[i]();\n",
    "      fputs(\"\\n{\\\"outcome\\\":\\\"value\\\",\\\"value\\\":\", stdout);\n",
    "      print_value(v);\n",
    "      fputs(\"}\\n\", stdout);\n",
    "    } else {\n",
    "      code = nrt_case_code;\n",
    "    }\n",
    "    printf(\"@@noema-case %d end %d\\n\", i, code);\n",
    "    fflush(stdout);\n",
    "  }\n",
    "  return 0;\n",
    "}\n" ]

/-- The part of a run's output that belongs to entry `i`: its console, its outcome line and its exit
code; `none` when the output has no segment for `i` (the run ended before it). -/
def segmentOf (out : String) (i : Nat) : Option (String × String × Nat) :=
  match out.splitOn s!"@@noema-case {i} begin\n" with
  | _ :: body :: _ =>
    match body.splitOn s!"@@noema-case {i} end " with
    | seg :: rest :: _ =>
      let code := ((rest.splitOn "\n").headD "").toNat?.getD 999
      let (console, outcome) := NativeRun.splitOutcome seg
      some (console, outcome, code)
    | _ => none
  | _ => none

/-- The filesystem grants of one case, as its native run gives them, under the case's root. -/
def grantsOf (p : Prepared) : List NoemaShell.Sandbox.Grant :=
  let pol := effective p.eff.requested p.eff.permitted p.eff.granted
  (NativeRun.fsGrants pol).map fun (d, w) =>
    ({ path := (d.foldl (fun (acc : System.FilePath) (c : String) => acc / c) p.root).toString, write := w } :
      NoemaShell.Sandbox.Grant)

/-- The batch's C text (`mk` over the programs), with the runtime and the dispatcher. -/
def batchSource (rt : String) (progs : List Codegen.Backend.XProgram) (entries : List (String × String))
    (mk : List Codegen.Backend.XProgram → Except String String) : ExceptT String IO String := do
  let text ← match mk progs with
    | .ok t => pure t
    | .error e => throw s!"backend: {e}"
  pure ("#define NRT_BATCH 1\n" ++ rt ++ "\n" ++ text ++ dispatcher entries)

/-- Compiles the batch once and runs it twice: with the default collector threshold and with
`--gc-stress`.  Returns each run's output file. -/
def batchRun (repo : System.FilePath) (snap : Snapshot) (sub : String) (src : String)
    (entries : List (String × String)) (stdin : String) (grants : List NoemaShell.Sandbox.Grant)
    (buildOnly : Bool := false) : ExceptT String IO (List (String × String)) := do
  let dir := repo / "out" / sub
  IO.FS.createDirAll dir
  let t1 ← IO.monoMsNow
  -- the build's last step is the byte-level check of the executable (WG-6428): a violation refuses it, and
  -- the verdict is kept beside the executable
  let built : Except String ByteArray ←
    PinnedGcc.compileC repo snap tool src (some Noema.Pe.cBackend) (some (dir / "batch.exe.pecheck.json"))
      (cache := some (repo / "out" / "cbackend-cache"))
  let exe ← match built with
    | .ok b => pure b
    | .error e => throw s!"gcc: {e}"
  IO.FS.writeBinFile (dir / "batch.exe") exe
  IO.println s!"[{sub}] timing: {entries.length} entries, C text {src.length} bytes, compile {(← IO.monoMsNow) - t1} ms; byte check accepted (batch.exe.pecheck.json)"
  if buildOnly then return []
  let dirReal ← IO.FS.realPath dir
  let exeReal ← IO.FS.realPath (dir / "batch.exe")
  let cfg : NoemaShell.Sandbox.SandboxConfig :=
    { memoryLimitBytes := batchMemory, cpuLimitMs := batchMs, wallTimeoutMs := batchMs,
      grants := grants ++ [{ path := dirReal.toString, write := true }] }
  let mut outs : List (String × String) := []
  -- the variants are the C target's agreement hook (`Codegen.C.spec.agreement`, WG-6497): the default run and `--gc-stress`
  for (vname, vargs) in Codegen.C.spec.agreement.variants do
    let flag := String.intercalate " " vargs
    let name := if vargs.isEmpty then "batch.out" else s!"batch-{vname}.out"
    let args := vargs ++ ["--out", (dirReal / name).toString]
    let t2 ← IO.monoMsNow
    let r ← (NoemaShell.Sandbox.launch exeReal.toString args stdin cfg : IO _)
    IO.println s!"[{sub}] timing: run {if flag.isEmpty then "default" else flag} {(← IO.monoMsNow) - t2} ms"
    check (!r.timedOut && !r.memoryLimitHit && !r.cpuLimitHit) s!"batch run {flag} hit a sandbox limit (exit {r.exitCode})"
    check (r.exitCode == 0) s!"batch run {flag} exit {r.exitCode}: {(String.ofList (r.stderr.toList.take 400)).quote}"
    outs := outs ++ [(flag, (dirReal / name).toString)]
  pure outs

end NoemaTests.CBackendTest

open NoemaTests.CBackendTest in
/-- `--build-only`: builds and byte-checks the batch executables, and does not run them.
`--warm`: provisions the pinned gcc (its data copy) and builds and byte-checks every batch into the compile cache
(`out/cbackend-cache`, keyed on the pinned tool object and the C text), without running them, so that the test
run finds both ready (`scripts/test.sh`, untimed step).  A text the cache has not seen is compiled in the run. -/
def main (args : List String) : IO UInt32 := do
  let repo ← IO.currentDir
  let buildOnly := args.contains "--build-only" || args.contains "--warm"
  let rt ← IO.FS.readFile (repo / "codegen" / "runtime" / "noema_rt.c")
  let rt := rt ++ (← IO.FS.readFile (repo / "codegen" / "runtime" / "noema_win.c"))
  let rt := rt ++ (← IO.FS.readFile (repo / "codegen" / "runtime" / "noema_fx_file.c"))
  -- the broker (WG-6429) is part of every executable's start; the batch's own `main` calls it, and the harness runs the
  -- batch inside an AppContainer already, so the broker runs the cases directly (the nested case)
  let rt := rt ++ "\n" ++ (← IO.FS.readFile (repo / "codegen" / "runtime" / "noema_appc.c")) ++ "\n" ++
    (← IO.FS.readFile (repo / "codegen" / "runtime" / "noema_broker.c"))
  let ti ← IO.monoMsNow
  let objs ← match ← NoemaTests.CBackend.ingestBackend with
    | .ok o => pure o
    | .error e => do IO.println s!"FAIL ingest: {e}"; return 1
  IO.println s!"ingested the backend: {objs.length} objects in {(← IO.monoMsNow) - ti} ms"
  let snap ← match ← NoemaTests.PinnedGcc.driverSnapshot repo [(tool, toolFlags)] with
    | .ok s => pure s
    | .error e => do IO.println s!"FAIL gcc: {e}"; return 1
  let sub := "cbackend"
  let cases := NoemaTests.CBackendCorpus.cases
  let idS ← match snapshotOf NoemaTests.CBackendCorpus.identityCase with
    | .ok s => pure s
    | .error e => do IO.println s!"FAIL input: construction: {e}"; return 1
  let idXp ← match NoemaTests.CBackend.xOfProgramInput idS (.ref "ident" []) EffectiveAuthority.none with
    | .ok x => pure x
    | .error e => do IO.println s!"FAIL input: backend: {e}"; return 1
  let mut failures := 0
  let tp ← IO.monoMsNow
  -- every case's reference run and backend program; program `i` of the batch is case `i`
  let mut prepared : Array Prepared := #[]
  -- the reference runs are independent (the deep tail-call cases take seconds each), so they run side by side
  let mut prep : Array (Task (Except IO.Error (Except String Prepared))) := #[]
  for c in cases do
    prep := prep.push (← IO.asTask (prepare repo sub c).run Task.Priority.dedicated)
  for (c, t) in cases.toArray.zip prep do
    match ← IO.ofExcept (← IO.wait t) with
    | .ok p => prepared := prepared.push p
    | .error e =>
      failures := failures + 1
      IO.println s!"[{sub}] FAIL {c.name}: {e}"
  IO.println s!"[{sub}] timing: prepare {(← IO.monoMsNow) - tp} ms for {prepared.size} cases"
  -- gcc -O2 over the whole corpus is the longest step of the run, so the corpus is two batches (the
  -- cases alternate between them) compiled and run side by side, two gcc jobs at once (WG-6324); the
  -- input entries are in the first batch.  Each batch is exactly the one-program-per-build design.
  let groupCount := 4
  let mut tasks : Array (Task (Except IO.Error (Except String (List (String × String))))) := #[]
  let mut members : Array (Array (Nat × Prepared)) := #[]
  for g in [0:groupCount] do
    let ms := (prepared.toList.zip (List.range prepared.size)).filter (fun (_, i) => i % groupCount == g)
    let ms := (ms.map fun (p, i) => (i, p)).toArray
    let idIndex := ms.size
    let inputRoot := repo / "out" / sub / "input-identity"
    IO.FS.createDirAll inputRoot
    let withInputs := g == 0
    let progs := ms.toList.map (·.2.xp) ++ (if withInputs then [idXp] else [])
    -- the input entries run first: they read the lines of standard input, and the other cases see its end
    let entries := (if withInputs then inputValues.map (fun _ => (s!"p{idIndex}main_entry", inputRoot.toString)) else []) ++
      (ms.toList.zip (List.range ms.size)).map (fun ((_, p), k) => (s!"p{k}main_entry", p.root.toString))
    let stdin := if withInputs then String.join (inputValues.map fun (_, d) => Noema.Persist.hexStr (Noema.DataVal.encode d) ++ "
") else ""
    let grants := ms.toList.flatMap (fun (_, p) => grantsOf p) ++
      (if withInputs then [({ path := inputRoot.toString, write := false } : NoemaShell.Sandbox.Grant)] else [])
    let mk := fun (xs : List Codegen.Backend.XProgram) => NoemaTests.CBackend.emitOfBatch objs xs
    let gsub := s!"{sub}/batch{g}"
    let t ← IO.asTask ((do
        let te ← IO.monoMsNow
        let src ← batchSource rt progs entries mk
        IO.println s!"[{gsub}] timing: emit {(← IO.monoMsNow) - te} ms"
        batchRun repo snap gsub src entries stdin grants buildOnly : ExceptT String IO _).run)
    tasks := tasks.push t
    members := members.push ms
  for g in [0:groupCount] do
    let ms := members[g]!
    let inputN := if g == 0 then inputValues.length else 0
    match ← IO.ofExcept (← IO.wait tasks[g]!) with
    | .error e =>
      IO.println s!"[{sub}] FAIL batch {g}: {e}"
      failures := failures + 1
    | .ok outs =>
      for (flag, file) in outs do
        let out ← IO.FS.readFile file
        let label := if flag.isEmpty then "default" else flag
        let mut passed := 0
        let mut failed := 0
        for ((_, p), k) in ms.toList.zip (List.range ms.size) do
          let bad : Option String :=
            match segmentOf out (inputN + k) with
            | none => some "no output (the run ended before this case)"
            | some (console, outcome, code) =>
              if !sameOutcome outcome p.refJson then
                some s!"C outcome {outcome.quote} differs from reference {p.refJson}"
              else if console != p.refConsole then
                some s!"C console {console.quote} differs from reference {p.refConsole.quote}"
              else if code != p.refExit then
                some s!"exit code {code} expected {p.refExit}"
              else none
          match bad with
          | none =>
            passed := passed + 1
            IO.println s!"[{sub}/{label}] PASS {p.name}"
          | some why =>
            failed := failed + 1
            IO.println s!"[{sub}/{label}] FAIL {p.name}: {why}"
        if g == 0 then
          for ((name, d), k) in inputValues.zip (List.range inputValues.length) do
            let expected := (RunOutcome.value d.toIR).json
            match segmentOf out k with
            | some (_, outcome, code) =>
              if sameOutcome outcome expected && code == 0 then
                passed := passed + 1
                IO.println s!"[{sub}/{label}] PASS input {name}"
              else
                failed := failed + 1
                IO.println s!"[{sub}/{label}] FAIL input {name}: C outcome {outcome.quote} differs from {expected.quote} (exit {code})"
            | none =>
              failed := failed + 1
              IO.println s!"[{sub}/{label}] FAIL input {name}: no output"
        IO.println s!"[{sub}/{label}] batch {g}: {passed} agree with the reference, {failed} disagree"
        failures := failures + failed
  return (if failures == 0 then 0 else 1)
