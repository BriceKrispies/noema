import NoemaShell.Telemetry
import Lean
import Noema
import NynPlugin.NMIR
import NynPlugin.Adapt
import NynPlugin.Import
import NoemaShell.Ingest
import NoemaShell.ExecMethods
import NoemaShell.ToolRun
import NoemaShell.Rpc
import NoemaShell.Sandbox
import NoemaShell.NativeBuild
import NoemaShell.NativeRun
import NoemaShell.PeCheck
/-!
# `noema-nyn-build`: build a nyn program's executable from its NMIR with Noema definitions (WG-6234)

The pipeline, every step through the API of a Noema server:

1. **Import.** The NMIR v2 file is decoded and re-shaped into the value object `nmir.<name>` of type
   `lean.NynPlugin.NV.Module` (`NynPlugin.Import`; no decisions).
2. **Commit.** The emitter, including the adapter (`NynPlugin.Adapt`), the lowering (`NynPlugin.Lower`) and
   the printer (`Codegen.*`), is ingested into kernel objects and committed with the value object and the
   pinned tool objects in one `txn.commit`.  The commit request is written to the output directory.
3. **Emit.** `compile.native` builds the entry `lean.NynPlugin.emitSlice`; it runs in the OS sandbox with the
   committed module as its run-time input; the C comes back in byte ranges (the sandbox caps a run's standard
   output) which are concatenated.
4. **Compile and link.** `tool.run` (authority `host.tool.run`) runs the pinned MinGW `gcc` as tool objects in the
   AppContainer: `gcc -c` of the C, then a link of the object with nyn's pinned runtime and effects objects.
5. **Provenance.** `<exe>.provenance.json` records what built the executable.

The shell here writes blobs, hashes files, sends requests and writes the executable and its record.  It decides
nothing about code.

Usage: `noema-nyn-build --nmir FILE --out DIR [--runtime OBJ --effects OBJ] [--chunk BYTES]`.
-/
open Lean Noema Noema.Json Noema.Api NoemaShell

namespace NynBuild

def pre : String := "lean"

structure Cfg where
  nmir : String := "C:/dev/rho/.claude/worktrees/wg-6242/out/wg6242-valley-v2/b/nemora_render.nmir"
  out : String := ""
  runtime : String := "C:/dev/nyn-consolidate/stack2/build/nyn_runtime-release.o"
  effects : String := "C:/dev/nyn-consolidate/stack2/build/nyn_effects-release.o"
  name : String := "nemora_render"
  /-- more programs for the same run (`--tool NAME=FILE`, repeated): one commit and one build of the emitter serve all of them -/
  tools : List (String × String) := []
  /-- extra objects linked after the effects object (`--obj FILE`, repeated): nyn's work executor for the programs that fan out -/
  extras : List String := []
  /-- the policy the executable is held to: `nyn-valley`, `nyn-bake-nyn` (nyn's executor and work objects) or `nyn-bake` -/
  policy : String := "nyn-valley"
  chunk : Nat := 6 * 1024 * 1024
  /-- stop after this stage: import | commit | emit | compile | link -/
  until_ : String := "link"
  libs : List String := ["kernel32", "gdi32"]

def parseArgs : List String → Cfg → Cfg
  | "--nmir" :: f :: r, c => parseArgs r { c with nmir := f }
  | "--out" :: f :: r, c => parseArgs r { c with out := f }
  | "--runtime" :: f :: r, c => parseArgs r { c with runtime := f }
  | "--effects" :: f :: r, c => parseArgs r { c with effects := f }
  | "--name" :: f :: r, c => parseArgs r { c with name := f }
  | "--tool" :: nf :: r, c =>
    (match nf.splitOn "=" with
     | n :: f => parseArgs r { c with tools := c.tools ++ [(n, "=".intercalate f)] }
     | _ => parseArgs r c)
  | "--obj" :: f :: r, c => parseArgs r { c with extras := c.extras ++ [f] }
  | "--policy" :: f :: r, c => parseArgs r { c with policy := f }
  | "--chunk" :: n :: r, c => parseArgs r { c with chunk := n.toNat?.getD c.chunk }
  | "--until" :: s :: r, c => parseArgs r { c with until_ := s }
  | "--libs" :: s :: r, c => parseArgs r { c with libs := s.splitOn "," }
  | _ :: r, c => parseArgs r c
  | [], c => c

def stageIdx (s : String) : Nat :=
  match ["import", "commit", "emit", "compile", "link"].findIdx? (· == s) with | some i => i | none => 4

def ms (t0 t1 : Nat) : Nat := t1 - t0
def cut (s : String) (n : Nat) : String := String.ofList (s.toList.take n)

def at? (j : J) : List String → Option J
  | [] => some j
  | k :: ks => (j.get? k).bind fun x => at? x ks
def str? (j : J) (path : List String) : Option String :=
  match at? j path with | some (.str s) => some s | _ => none
def num? (j : J) (path : List String) : Option Nat :=
  match at? j path with | some (.num n) => some n.toNat | _ => none

def req (id : Nat) (method : String) (params : J) : String :=
  (J.obj [("jsonrpc", .str "2.0"), ("id", .num id), ("method", .str method), ("params", params)]).render

def resultOf (resp : String) : J :=
  match parse resp with
  | .ok j => (j.get? "result").getD j
  | .error _ => .null

def errorOf (resp : String) : Option String :=
  match parse resp with
  | .ok j => (j.get? "error").map (·.render)
  | .error e => some s!"unparsed response: {e}"

def hashOf (p : String) : IO String := do pure (ToolRun.sha256Hex (← IO.FS.readBinFile p))

def blobsDir (repo : System.FilePath) : System.FilePath := repo / "out" / "tools" / "blobs"

/-- Store `b` as a content-addressed blob (the shell writes blobs) and return its SHA-256. -/
def putBlob (repo : System.FilePath) (b : ByteArray) : IO String := do
  let h := ToolRun.sha256Hex b
  IO.FS.createDirAll (blobsDir repo)
  let p := blobsDir repo / h
  unless ← p.pathExists do IO.FS.writeBinFile p b
  pure h

/-! ## Ingest -/

def ingestEmitter (consts : List Name) : IO (Except String (List (ObjId × SemObject))) := do
  unsafe enableInitializersExecution
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module := `NynPlugin.Adapt }] {} (loadExts := true)
  let ctx : Core.Context := { fileName := "<nyn-build>", fileMap := default, maxHeartbeats := 0 }
  let (ing0, _) ← ((NoemaShell.Ingest.ingest consts).run').toIO ctx { env }
  let ing := ing0.pruneTo (consts.map NoemaShell.Ingest.irName)
  unless ing.unsupported.isEmpty do
    return .error s!"unsupported: {(ing.unsupported.take 5).map fun u => s!"{u.name}: {u.head}: {u.reason}"}"
  match Ingest.translate pre ing.decls with
  | .ok es => return .ok es
  | .error ds => return .error s!"translate: {ds.length} errors: {(ds.take 3).map fun d => s!"{d.decl}: {d.msg}"}"

def putOp (id : ObjId) (o : SemObject) : J := J.obj [("put", .arr [.str id, encObject o])]

/-! ## The pinned MinGW gcc as tool objects -/

def M : String := "C:/ProgramData/mingw64/mingw64"
def V : String := "x86_64-w64-mingw32/13.2.0"
def G : String := s!"{M}/lib/gcc/{V}"
def TT : String := s!"{M}/x86_64-w64-mingw32"

/-- The headers and libraries gcc needs, copied into a user-owned data root (WG-6245's limitation: the
sandbox grants a directory, and `C:/ProgramData` is not one). -/
def provision (D : String) (libs : List String) : IO Unit := do
  if ← System.FilePath.pathExists s!"{D}/ready" then return
  IO.FS.createDirAll s!"{D}/gcc"
  IO.FS.createDirAll s!"{D}/mingw/lib"
  for (src, dst) in [(s!"{G}/include", s!"{D}/gcc/include"), (s!"{G}/include-fixed", s!"{D}/gcc/include-fixed"),
                     (s!"{TT}/include", s!"{D}/mingw/include")] do
    let o ← IO.Process.output { cmd := "robocopy", args := #[src, dst, "/E", "/NFL", "/NDL", "/NJH", "/NJS", "/NP"] }
    unless o.exitCode < 8 do throw (IO.userError s!"robocopy failed: {o.stdout}")
  for f in ["crtbegin.o", "crtend.o", "libgcc.a", "libgcc_eh.a"] do
    IO.FS.writeBinFile s!"{D}/gcc/{f}" (← IO.FS.readBinFile s!"{G}/{f}")
  let base := ["crt2.o", "libmingw32.a", "libmoldname.a", "libmingwex.a", "libmsvcrt.a", "libkernel32.a",
               "libpthread.a", "libadvapi32.a", "libshell32.a", "libuser32.a", "libiconv.a", "libuserenv.a"]
  for f in base ++ libs.map (s!"lib{·}.a") do
    if (← System.FilePath.pathExists s!"{TT}/lib/{f}") then
      IO.FS.writeBinFile s!"{D}/mingw/lib/{f}" (← IO.FS.readBinFile s!"{TT}/lib/{f}")
  IO.FS.writeFile s!"{D}/ready" "ok"

/-- The pinned flag set of the compile (`docs/design/c-emitter.md` section 12). -/
def compileFlags : List String :=
  ["-O2", "-fwrapv", "-fno-strict-aliasing", "-ffp-contract=off", "-fno-math-errno", "-std=gnu11"]

def driverFlags : List String := ["-fno-use-linker-plugin", "-nostdinc"]

def searchArgs (D : String) : List (List ArgPiece) :=
  [[.lit "-isystem", .lit s!"{D}/gcc/include"], [.lit "-isystem", .lit s!"{D}/gcc/include-fixed"],
   [.lit "-isystem", .lit s!"{D}/mingw/include"], [.lit "-B", .lit s!"{D}/gcc/"], [.lit "-B", .lit s!"{D}/mingw/lib/"],
   [.lit "-L", .lit s!"{D}/gcc"], [.lit "-L", .lit s!"{D}/mingw/lib"]]

def lits (xs : List String) : List (List ArgPiece) := xs.map fun s => [ArgPiece.lit s]

def compileTool (D sha : String) (kids : List (String × String)) : ToolDecl :=
  { name := "mingw-gcc-compile", sha256 := sha, paths := [s!"{M}/bin/gcc.exe"],
    args := lits (compileFlags ++ driverFlags) ++ searchArgs D ++ [[.lit "-c"], [.inPath], [.lit "-o"], [.outPath]],
    inputs := ["in"], outputs := ["out"], env := [], readRoots := [D], staged := [],
    limits := ⟨8192, 900000, 900000, 256 * 1024 * 1024⟩, maxProcs := 4, children := kids }

/-- The link: the compiled object, the runtime object and the effects object, then the base arguments of
nyn's linker for the target (NMIR: program `gcc`, argument `-Wl,--no-insert-timestamp`) and the system
libraries. -/
def linkTool (D sha : String) (kids : List (String × String)) (libs : List String) (nIn : Nat := 4) : ToolDecl :=
  { name := "mingw-gcc-link", sha256 := sha, paths := [s!"{M}/bin/gcc.exe"],
    args := lits (driverFlags ++ ["-Wl,--no-insert-timestamp", "-Wl,--wrap=main"]) ++ searchArgs D ++
      ((List.range nIn).map fun _ => [ArgPiece.inPath]) ++ [[.lit "-o"], [.outPath], [.lit "-Wl,-Map,", .outPath]] ++
      -- the broker (WG-6429) creates the AppContainer: userenv, and advapi32 for the ACLs
      lits ((libs ++ ["userenv", "advapi32"]).map (s!"-l{·}")),
    inputs := ["in"], outputs := ["out"], env := [], readRoots := [D], staged := [],
    limits := ⟨8192, 900000, 900000, 256 * 1024 * 1024⟩, maxProcs := 4, children := kids }

def toolRunReq (id : Nat) (tool : String) (vals : List String) (ins : List (String × String)) : String :=
  req id "tool.run" (.obj [("tool", .str tool), ("values", .arr (vals.map .str)),
    ("inputs", .obj (ins.map fun (n, sha) => (n, J.obj [("blob", .str sha)]))),
    ("grants", .arr [.obj [("kind", .str "host.tool.run"), ("scope", .obj [("path", .str tool)])]])])

def outputSha (r : J) : Option String :=
  match r.get? "outputs" with
  | some (.arr (o :: _)) => str? o ["sha256"]
  | _ => none

/-- The stored blob of the run's output file whose path ends with `suffix`. -/
def outputShaOf (r : J) (suffix : String) : Option String :=
  match r.get? "outputs" with
  | some (.arr os) =>
    (os.find? fun o => match str? o ["path"] with | some p => p.endsWith suffix | none => false).bind (str? · ["sha256"])
  | _ => none

def flagText (j : J) (path : List String) : String :=
  match at? j path with | some (.bool b) => toString b | _ => "?"

/-- One tool run, checked: it ran, exit 0, no limit hit, one output.  Returns the result record. -/
def runTool (hooks : Rpc.Hooks) (st : Server) (id : Nat) (tool : String) (vals : List String)
    (ins : List (String × String)) (log : String → IO Unit) : IO (Option (J × String)) := do
  let t0 ← IO.monoMsNow
  let (_, resp) ← Rpc.step hooks st (toolRunReq id tool vals ins)
  let t1 ← IO.monoMsNow
  let r := resultOf resp
  let ok := str? r ["outcome"] == some "ran" && num? r ["exitCode"] == some 0 && (outputSha r).isSome &&
    flagText r ["limits", "timedOut"] == "false" && flagText r ["limits", "memory"] == "false" &&
    flagText r ["limits", "cpu"] == "false"
  log s!"{tool}: {if ok then "OK" else "FAILED"} in {ms t0 t1} ms, exit={(num? r ["exitCode"]).getD 999}, stderr={cut ((str? r ["stderr"]).getD (cut resp 400)) 1500}"
  if ok then pure (some (r, (outputSha r).getD "")) else pure none

def sandboxCfg : Sandbox.SandboxConfig :=
  { memoryLimitBytes := 8 * 1024 * 1024 * 1024, cpuLimitMs := 1800000, wallTimeoutMs := 1800000 }

/-- The file name of a path: the linker map names an object by it, and the policy's rules match on it. -/
def baseName (p : String) : String := ((p.replace "\\" "/").splitOn "/").getLast?.getD p

/-- What one program of the run is built from. -/
structure Job where
  name : String
  file : String
  bytes : ByteArray
  sha : String
  module : NynPlugin.NMIR.Module
  value : DataVal
  encSha : String

def policyOf (n : String) : Option Noema.Pe.Policy :=
  match n with
  | "nyn-valley" => some Noema.Pe.nynValley
  | "nyn-bake-nyn" => some Noema.Pe.nynBakeNyn
  | "nyn-bake" => some Noema.Pe.nynBake
  | _ => none

def main (args : List String) : IO UInt32 := do
  let cfg := parseArgs args {}
  let repo ← IO.currentDir
  let out : System.FilePath := if cfg.out.isEmpty then repo / "out" / "nyn-build" else cfg.out
  IO.FS.createDirAll out
  let log (s : String) : IO Unit := do IO.println s; (← IO.getStdout).flush
  let until_ := stageIdx cfg.until_
  let some policy := policyOf cfg.policy | do log s!"unknown policy {cfg.policy}"; return 2
  -- 1. import: every program of the run
  let mut jobs : Array Job := #[]
  for (name, file) in ((cfg.name, cfg.nmir) :: cfg.tools).filter (fun (_, f) => !f.isEmpty) |>.eraseDups do
    let t0 ← IO.monoMsNow
    let nmirBytes ← IO.FS.readBinFile file
    let nmirSha := ToolRun.sha256Hex nmirBytes
    let m ← match NynPlugin.NMIR.decode nmirBytes with
      | .ok m => pure m
      | .error e => throw (IO.userError s!"NMIR decode {file}: {e}")
    let v := NynPlugin.Import.moduleD m
    let enc := DataVal.encode v
    let encSha := ToolRun.sha256Hex ⟨enc.toArray⟩
    let t1 ← IO.monoMsNow
    log s!"import {name}: {file} sha256 {nmirSha} ({nmirBytes.size} bytes), {m.functions.size} functions; value object {v.size} nodes, compact encoding {enc.length} bytes sha256 {encSha}, {ms t0 t1} ms"
    jobs := jobs.push { name, file, bytes := nmirBytes, sha := nmirSha, module := m, value := v, encSha }
  if until_ < 1 then return 0
  -- 2. commit: the emitter, every value object, the pinned tools, in one revision
  let t1 ← IO.monoMsNow
  let emitterObjs ← match ← ingestEmitter [`NynPlugin.emitSlice] with
    | .ok es => pure es
    | .error e => do log e; return 1
  let t2 ← IO.monoMsNow
  log s!"ingest: {emitterObjs.length} objects in {ms t1 t2} ms"
  let D := (out / "mingw-data").toString.replace "\\" "/"
  provision D cfg.libs
  let libexec := s!"{M}/libexec/gcc/{V}"
  let kidPaths := [s!"{M}/bin/libwinpthread-1.dll", s!"{libexec}/cc1.exe", s!"{libexec}/collect2.exe",
    s!"{M}/bin/libwinpthread-1.dll>{libexec}/libwinpthread-1.dll", s!"{TT}/bin/as.exe", s!"{TT}/bin/ld.exe"]
  let mut kids : List (String × String) := []
  for p in kidPaths do kids := kids ++ [(p, ← hashOf ((p.splitOn ">").headD p))]
  let gccSha ← hashOf s!"{M}/bin/gcc.exe"
  let tools : List (ObjId × SemObject) :=
    [("tool.mingw-gcc-compile", .tool (compileTool D gccSha kids)),
     ("tool.mingw-gcc-link", .tool (linkTool D gccSha kids cfg.libs ((if cfg.runtime.isEmpty then 3 else 4) + cfg.extras.length)))]
  let valueOps := jobs.toList.map fun j => putOp s!"nmir.{j.name}" (.value ⟨NynPlugin.Import.moduleTy, j.value⟩)
  let ops := emitterObjs.map (fun (id, o) => putOp id o) ++ valueOps ++ tools.map fun (id, o) => putOp id o
  let commitLine := req 1 "txn.commit" (.obj [("message", .str "WG-6470: nyn C emitter, NMIR value objects, pinned gcc tool objects"),
    ("ops", .arr ops)])
  IO.FS.writeFile (out / "commit.jsonl") (commitLine ++ "\n")
  let permit : Authority.Policy := [⟨.toolRun, .any⟩]
  let hooks : Rpc.Hooks := { shell :=
    [("tool.run", "", fun (sv : Server) (j : J) => Exec.toolRun repo sv permit j),
     ("compile.native", "", fun (sv : Server) (j : J) => Exec.compileNative repo sv permit j)] }
  let st0 : Server := { Server.init with api := { Server.init.api with permitted := permit } }
  let (st, cr) ← Rpc.step hooks st0 commitLine
  let t3 ← IO.monoMsNow
  log s!"txn.commit: {ops.length} objects, {commitLine.utf8ByteSize} bytes of JSON, {ms t2 t3} ms -> {cut cr 300}"
  if (errorOf cr).isSome then return 1
  let revision := (str? (resultOf cr) ["revision", "snapshot"]).getD "?"
  if until_ < 2 then return 0
  -- 3. emit: the emitter is built once; every program is a run-time input of it
  let (_, cresp) ← Rpc.step hooks st (req 2 "compile.native" (.obj [("entry", .str s!"{pre}.NynPlugin.emitSlice")]))
  let t4 ← IO.monoMsNow
  let cj := resultOf cresp
  let some exe := str? cj ["exe"] | do log s!"compile.native failed: {cut cresp 1500}"; return 1
  log s!"compile.native emitSlice: {ms t3 t4} ms, cached={(at? cj ["cached"]).map (·.render) |>.getD "?"}, artifact={(str? cj ["artifact"]).getD "?"}"
  -- `--runtime ""`: no separate runtime object (the host is part of the effects object, `plugins/nyn/runtime/noema_nyn_rt.c`)
  let rtBytes ← if cfg.runtime.isEmpty then pure ByteArray.empty else IO.FS.readBinFile cfg.runtime
  let fxBytes ← IO.FS.readBinFile cfg.effects
  let rtSha ← putBlob repo rtBytes
  let fxSha ← putBlob repo fxBytes
  let mut extraShas : List (String × String) := []
  for f in cfg.extras do extraShas := extraShas ++ [(f, ← putBlob repo (← IO.FS.readBinFile f))]
  -- the Noema entry (WG-6427) and the broker (WG-6429): the shared AppContainer helpers, the broker and the entry, in one object
  let rtDir := repo / "codegen" / "runtime"
  let entrySrc := (← IO.FS.readFile (rtDir / "noema_appc.c")) ++ "\n" ++ (← IO.FS.readFile (rtDir / "noema_broker.c")) ++
    "\n" ++ (← IO.FS.readFile (rtDir / "noema_entry.c"))
  let entryCSha ← putBlob repo entrySrc.toUTF8
  let some (_, entrySha) ← runTool hooks st 5 "tool.mingw-gcc-compile" ["in/unit.c", "out/unit.o"] [("in/unit.c", entryCSha)] log
    | return 1
  let mut failed := false
  let mut rid := 10
  for job in jobs do
    let cfgName := job.name
    let valueId := s!"nmir.{cfgName}"
    let dir := out / cfgName
    IO.FS.createDirAll dir
    log s!"== {cfgName}"
    let mut cText := ""
    let mut off := 0
    let mut parts := 0
    let mut stop := false
    repeat
      let jobV := DataVal.con s!"{pre}.NynPlugin.EmitJob" 0 [job.value, NynPlugin.Import.natD off, NynPlugin.Import.natD cfg.chunk]
      let hex := Noema.Persist.hexStr (DataVal.encode jobV)
      let s0 ← IO.monoMsNow
      let r ← Sandbox.launch exe ["--fs-root", dir.toString] (hex ++ "\n") sandboxCfg
      let s1 ← IO.monoMsNow
      let (_, outcome) := NativeRun.splitOutcome r.stdout
      let piece : Option String := match parse outcome with
        | .ok j => match at? j ["value"] with
          | some (.obj [("str", .str c)]) => some c
          | _ => none
        | .error _ => none
      match piece with
      | none =>
        log s!"emit part {parts}: no value (exit {r.exitCode}, timedOut {r.timedOut}, memory {r.memoryLimitHit}, cpu {r.cpuLimitHit}): {cut outcome 400} {cut r.stderr 400}"
        stop := true
        break
      | some c =>
        log s!"emit part {parts}: offset {off}, {c.utf8ByteSize} bytes in {ms s0 s1} ms"
        cText := cText ++ c
        off := off + c.utf8ByteSize
        parts := parts + 1
        if c.utf8ByteSize < cfg.chunk then break
    if stop then failed := true; continue
    if cText.startsWith "ECG_ADAPTER_REFUSED" then
      log s!"adapter refused: {cut cText 200}"; failed := true; continue
    let cBytes := cText.toUTF8
    let cSha ← putBlob repo cBytes
    IO.FS.writeFile (dir / s!"{cfgName}.c") cText
    log s!"emit {cfgName}: {cBytes.size} bytes of C in {parts} parts, sha256 {cSha}"
    if until_ < 3 then continue
    -- 4. compile and link
    rid := rid + 1
    let some (cr1, objSha) ← runTool hooks st rid "tool.mingw-gcc-compile" ["in/unit.c", "out/unit.o"] [("in/unit.c", cSha)] log
      | do failed := true; continue
    log s!"object {objSha}; runtime {cfg.runtime} {rtSha}; effects {cfg.effects} {fxSha}; extras {extraShas}"
    if until_ < 4 then continue
    rid := rid + 1
    let linkIns := ["in/unit.o"] ++ (if cfg.runtime.isEmpty then [] else ["in/nyn_runtime.o"]) ++ ["in/nyn_effects.o"] ++ (extraShas.map fun (f, _) => s!"in/{baseName f}") ++ ["in/noema_entry.o"]
    let linkBlobs := [("in/unit.o", objSha)] ++ (if cfg.runtime.isEmpty then [] else [("in/nyn_runtime.o", rtSha)]) ++ [("in/nyn_effects.o", fxSha)] ++
      (extraShas.map fun (f, sh) => (s!"in/{baseName f}", sh)) ++ [("in/noema_entry.o", entrySha)]
    let some (lr, exeSha) ← runTool hooks st rid "tool.mingw-gcc-link" (linkIns ++ ["out/prog.exe", "out/prog.map"]) linkBlobs log
      | do failed := true; continue
    let exePath := dir / s!"{cfgName}.exe"
    -- 5. the byte-level check of the produced executable (WG-6428): the last build step; a violation refuses the build
    let some mapSha := outputShaOf lr ".map" | do log "link wrote no linker map"; failed := true; continue
    let exeBytes ← IO.FS.readBinFile (blobsDir repo / exeSha)
    let mapText ← IO.FS.readFile (blobsDir repo / mapSha)
    let pe := PeCheck.checkBytes policy exeBytes mapText
    IO.FS.writeFile (System.FilePath.mk (exePath.toString ++ ".pecheck.json")) (pe.json.render ++ "\n")
    IO.FS.writeBinFile (dir / s!"{cfgName}.link.map") mapText.toUTF8
    if !pe.verdict.ok then
      log s!"byte check REFUSED the executable (policy {policy.name}):"
      for x in pe.verdict.violations do log s!"  [{x.rule}] x{x.count}: {x.detail}"
      failed := true; continue
    log s!"byte check accepted the executable (policy {policy.name}, {pe.verdict.insns} instructions)"
    IO.FS.writeBinFile exePath exeBytes
    let artifact := s!"noema-revision:{revision}/{valueId}/cemit:{cSha}"
    let treeJ (r : J) : J := (r.get? "tree").getD .null
    let prov := J.obj [
      ("builtBy", .str "noema"), ("exeSha256", .str exeSha), ("artifact", .str artifact),
      ("name", .str cfgName),
      ("revision", .str revision),
      ("nmir", .obj [("file", .str job.file), ("sha256", .str job.sha), ("valueObject", .str valueId),
                     ("valueEncodingSha256", .str job.encSha), ("version", .num 2), ("producer", .str job.module.producer)]),
      ("emitter", .obj [("entry", .str s!"{pre}.NynPlugin.emitSlice"), ("objects", .num emitterObjs.length),
                        ("commitRequest", .str "commit.jsonl"), ("cSha256", .str cSha), ("cBytes", .num cBytes.size),
                        ("parts", .num parts)]),
      ("compile", .obj [("tool", .str "tool.mingw-gcc-compile"), ("gccSha256", .str gccSha),
                        ("argv", (cr1.get? "argv").getD .null), ("objectSha256", .str objSha), ("tree", treeJ cr1)]),
      ("pecheck", pe.json),
      ("link", .obj [("tool", .str "tool.mingw-gcc-link"), ("gccSha256", .str gccSha),
                     ("argv", (lr.get? "argv").getD .null), ("tree", treeJ lr),
                     ("inputs", .obj [("object", .str objSha),
                                      ("runtime", .obj [("file", .str cfg.runtime), ("sha256", .str rtSha)]),
                                      ("effects", .obj [("file", .str cfg.effects), ("sha256", .str fxSha)]),
                                      ("extras", .arr (extraShas.map fun (f, sh) => .obj [("file", .str f), ("sha256", .str sh)])),
                                      ("entry", .obj [("file", .str "codegen/runtime/noema_entry.c"),
                                                      ("withFiles", .arr (["codegen/runtime/noema_appc.c", "codegen/runtime/noema_broker.c"].map J.str)),
                                                      ("cSha256", .str entryCSha),
                                                      ("objectSha256", .str entrySha)])])])]
    IO.FS.writeFile (System.FilePath.mk (exePath.toString ++ ".provenance.json")) (prov.render ++ "\n")
    -- the telemetry marker (codegen/runtime/noema_tel.c): `render.poses` with `telemetry: true` refuses an executable without it
    let needle := "NMATEL01-telemetry-built-in".toUTF8
    let mut hasTel := false
    for i in [0:exeBytes.size - needle.size + 1] do
      if !hasTel && exeBytes[i]? == needle[0]? && exeBytes.extract i (i + needle.size) == needle then hasTel := true
    log (if hasTel then "telemetry: built in (--telemetry FILE records)" else "telemetry: NOT built in: the effects object was not made by this repository's `noema-fxdevemit bundle`; --telemetry would be ignored")
    log s!"exe {cfgName}: {exePath} sha256 {exeSha}"
    log s!"provenance: {exePath}.provenance.json"
  return (if failed then 1 else 0)

end NynBuild

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args NynBuild.main
