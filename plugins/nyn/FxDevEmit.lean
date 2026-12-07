import Lean
import Noema
import NynPlugin.FxBatch
import NynPlugin.FxGpuEntry
import Noema.Host.WindowPolicy
import NynPlugin.FxGpuSubmit
import NynPlugin.FxDevSess
import NynPlugin.FxDevSpv
import NoemaShell.Ingest
import NoemaTests.CBackend
import NoemaTests.NativeTest
/-!
# `noema-fxdevemit`: the file, write and device families as one Noema program compiled to C (WG-6397)

The snapshot holds the file and write definitions (`NynPlugin.Fx.defs`, NExpr) and the device
definitions (ingested Lean, `NynPlugin.FxDev.*`).  The entry value is a pair: `fx.run` and the device
entry, so one program, one `main_entry`, serves both through `nrt_lib_proj`.
-/
open Lean Noema Noema.Compile Noema.Authority

/-- The executor part's authority (WG-6426): the file kinds are requested and permitted for any root
and granted none at compile time; the operator's roots arrive at run time (`Noema.Authority.executorGranted`). -/
def fxRequested : Policy := executorRequested

def fxGranted : Policy := executorGranted

def fxCase : NativeTest.Case :=
  { name := "fx", defs := NynPlugin.Fx.defsGpu, permitted := fxRequested, granted := fxGranted, expect := "" }

def ingestOf (modules : Array Name) (consts : List Name) : IO (Except String (List (ObjId × SemObject))) := do
  unsafe enableInitializersExecution
  initSearchPath (← findSysroot)
  let env ← importModules (modules.map fun m => { module := m }) {} (loadExts := true)
  let ctx : Core.Context := { fileName := "<fxdevemit>", fileMap := default, maxHeartbeats := 0 }
  let (ing0, _) ← ((NoemaShell.Ingest.ingest consts).run').toIO ctx { env }
  let ing := ing0.pruneTo (consts.map NoemaShell.Ingest.irName)
  unless ing.unsupported.isEmpty do
    return .error ("unsupported: " ++ "; ".intercalate (ing.unsupported.map fun u => s!"{u.name}: {u.head}: {u.reason}"))
  match Noema.Ingest.translate "lean" ing.decls with
  | .ok es => return .ok es
  | .error ds => return .error s!"translate: {ds.length} errors"

/-- The device closures the entry value carries after `fx.run`, in order (`fx.Entry` fields 1 to 4). -/
def deviceEntries : List Name :=
  [`NynPlugin.FxDev.devInit, `NynPlugin.FxDev.devPrepare, `NynPlugin.FxDev.devStep, `NynPlugin.FxDev.devFinish]

/-- The entry's fields after the device closures: the window placement policy (field 5). -/
def policyEntries : List String := ["window.placeArr"]

/-- `window.placeArr(handle, info, width, height, mode)`: `window.place` over the facts as an array of
sixteen numbers, which is how C hands them over (the record is built here). -/
def placeArrDef : DefId × Ty × NExpr :=
  let arr := Ty.array .int
  let get (i : Nat) : NExpr := .prim (.arrGet .int) [N.v "info", N.int i]
  ("window.placeArr", Noema.Host.Window.fnTy [.int, arr, .int, .int, .int] (.adt WindowPlaceTy []),
   Noema.Host.Window.lams [("handle", .int), ("info", arr), ("width", .int), ("height", .int), ("mode", .int)]
     (.adt WindowPlaceTy [])
     (.app (.app (.app (.app (.app (.ref "window.place" []) (N.v "handle"))
        (.con WindowInfoTy [] 0 ((List.range 16).map get))) (N.v "width")) (N.v "height")) (N.v "mode")))

/-- The snapshot with the host types and the window policy definitions (WG-6286) added. -/
def windowSnapshot (s : Snapshot) : Except String Snapshot := do
  let mut s := s
  for (t, d) in hostTypes do s := s.insert t (.type d)
  for (n, ty, body) in Noema.Host.Window.defs ++ [placeArrDef] do
    let b ← body.toDB []
    s := s.insert n (.defn ⟨0, ty, b⟩)
  return s

def emitText : IO (Except String String) := do
  let s0 ← match NativeTest.snapshotOf fxCase with
    | .ok s => pure s
    | .error e => return .error s!"construction: {e}"
  let objs ← match ← ingestOf #[`NynPlugin.FxDevSess, `NynPlugin.FxGpuSubmit] (deviceEntries ++ [`NynPlugin.FxGpu.Sub.submit]) with
    | .ok o => pure o
    | .error e => return .error s!"ingest device: {e}"
  let s0 ← match windowSnapshot s0 with
    | .ok s => pure s
    | .error e => return .error s!"window policy: {e}"
  let s1 := objs.foldl (fun (s : Snapshot) (kv : ObjId × SemObject) => s.insert kv.1 kv.2) s0
  let tyOf (n : String) : Option Ty := (s1.toProgram.def? n).map (·.ty)
  let some tyRun := tyOf "fx.run" | return .error "no fx.run"
  let mut tys : List Ty := [tyRun]
  let mut refs : List NExpr := [.ref "fx.run" []]
  for n in deviceEntries do
    let id := s!"lean.{n}"
    match tyOf id with
    | some ty => tys := tys ++ [ty]; refs := refs ++ [.ref id []]
    | none => return .error s!"no device entry {id}"
  for n in policyEntries do
    match tyOf n with
    | some ty => tys := tys ++ [ty]; refs := refs ++ [.ref n []]
    | none => return .error s!"no policy entry {n}"
  let entryE : NExpr := .con "fx.Entry" [] 0 refs
  let body ← match entryE.toDB [] with
    | .ok b => pure b
    | .error e => return .error s!"entry: {e}"
  let s := (s1.insert "fx.Entry" (.type ⟨0, [⟨"mk", tys⟩]⟩)).insert "fx.entry" (.defn ⟨0, .adt "fx.Entry" [], body⟩)
  if let .error ds := Check.checkSnapshot s then
    return .error ("check: " ++ "; ".intercalate (ds.map fun (id, d) => s!"{id}: {repr d}"))
  let eff : EffectiveAuthority := ⟨fxRequested, fxRequested, fxGranted⟩
  -- NOEMA_EMIT_NAMES=FILE: the definition names in global order (`k name`), for `scripts/devprofile.py`
  if let some pth ← IO.getEnv "NOEMA_EMIT_NAMES" then
    IO.FS.writeFile pth ("\n".intercalate ((Noema.Compile.defNames s).zipIdx.map fun (n, i) => s!"{i} {n}"))
  -- NOEMA_EMIT_FAST=1: the backend as compiled Lean (the differential oracle of the ingested backend), for the edit-measure loop
  if (← IO.getEnv "NOEMA_EMIT_FAST").isSome then
    match NoemaTests.CBackend.xOfProgram s (.ref "fx.entry" []) eff false ((← IO.getEnv "NOEMA_NOLIFT").isNone) with
    | .ok xp => return .ok (Codegen.Backend.emitC xp)
    | .error e => return .error s!"backend: {e}"
  let bobjs ← match ← NoemaTests.CBackend.ingestBackend with
    | .ok o => pure o
    | .error e => return .error s!"ingest backend: {e}"
  match NoemaTests.CBackend.emitC bobjs s (.ref "fx.entry" []) eff with
  | .ok text => return .ok text
  | .error e => return .error s!"backend: {e}"

def emitCmd (out : String) : IO UInt32 := do
  match ← emitText with
  | .ok text =>
    IO.FS.writeFile out text
    IO.println s!"wrote {out}: {text.utf8ByteSize} bytes"
    return 0
  | .error e => do IO.println s!"FAIL {e}"; return 1

def effectDir : String := "C:/dev/rho/executors/effect"
def runtimeDir : String := "C:/dev/rho/runtime"

def includeName (line : String) : Option String :=
  let t := line.trimAsciiStart.toString
  if t.startsWith "#" then
    let r := (t.drop 1).trimAsciiStart.toString
    if r.startsWith "include" then
      let q := (r.drop 7).trimAsciiStart.toString
      if q.startsWith "\"" then some ((q.drop 1).takeWhile (· != '\"')).toString else none
    else none
  else none

/-- A C file with its quoted includes inlined (nyn's headers from the read-only nyn tree). -/
partial def inlineC (path : String) (seen : IO.Ref (List String)) : IO String := do
  let text ← IO.FS.readFile path
  let dir := (System.FilePath.mk path).parent.getD "."
  let mut out := ""
  for line in text.splitOn "\n" do
    match includeName line with
    | none => out := out ++ line ++ "\n"
    | some name =>
      let base := (System.FilePath.mk name).fileName.getD name
      let mut found : Option String := none
      for c in [(dir / name).toString, (dir / ".." / "runtime" / name).toString, (dir / ".." / "executor" / name).toString, s!"{effectDir}/{base}", s!"{runtimeDir}/{base}"] do
        if found.isNone && (← System.FilePath.pathExists c) then found := some c
      match found with
      | none => out := out ++ line ++ "\n"
      | some f =>
        let key := (← IO.FS.realPath f).toString
        if !(← seen.get).contains key then
          seen.modify (key :: ·)
          out := out ++ s!"/* begin {base} */\n" ++ (← inlineC f seen) ++ s!"/* end {base} */\n"
  return out

/-- The one translation unit of the executor: runtime, file shim, the program's C, the core, the Vulkan shim,
the machine and the glue (`docs/design/p8-runtime-port.md`, section 12). -/
def bundleCmd (repo out : String) : IO UInt32 := do
  let gen ← match ← emitText with
    | .ok t => pure t
    | .error e => do IO.println s!"FAIL {e}"; return 1
  let r := System.FilePath.mk repo
  let rd (p : System.FilePath) : IO String := IO.FS.readFile (r / p)
  let inl (p : System.FilePath) : IO String := do inlineC (r / p).toString (← IO.mkRef [])
  let text := "#define NOEMA_FX_ENTRY_RECORD 1\n#define NRT_LIBRARY 1\n#define NOEMA_TEL 1\n" ++ (← rd "codegen/runtime/noema_tel.c") ++ "\n" ++ (← rd "codegen/runtime/noema_rt.c") ++ "\n" ++ (← rd "codegen/runtime/noema_win.c") ++ "\n" ++
    (← rd "codegen/runtime/noema_fx_file.c") ++ "\n" ++ gen ++ "\n" ++ (← inl "plugins/nyn/runtime/noema_fx_nyn.c") ++ "\n" ++
    (← inl "codegen/runtime/noema_fx_vk.c") ++ "\n" ++ (← inl "plugins/nyn/runtime/noema_fx_vk_more.c") ++ "\n" ++ (← inl "plugins/nyn/runtime/noema_fx_submit.c") ++ "
" ++ (← inl "plugins/nyn/runtime/noema_fx_device.c") ++ "\n" ++
    (← inl "plugins/nyn/executor/nyn_window_input.c") ++ "\n" ++ (← inl "plugins/nyn/runtime/noema_fx_device_glue.c")
  IO.FS.writeFile out text
  IO.println s!"wrote {out}: {text.utf8ByteSize} bytes"
  return 0

/-- The same unit with a machine that touches no Vulkan and a driver that replays recorded commands
(`plugins/nyn/harness/dev_smoke.c`, `scripts/devtrace.py`): the agreement run of the logic and the glue. -/
def smokeCmd (repo out : String) (real : Bool := false) (dll : Bool := false) : IO UInt32 := do
  let gen ← match ← emitText with
    | .ok t => pure t
    | .error e => do IO.println s!"FAIL {e}"; return 1
  let r := System.FilePath.mk repo
  let rd (p : System.FilePath) : IO String := IO.FS.readFile (r / p)
  let inl (p : System.FilePath) : IO String := do inlineC (r / p).toString (← IO.mkRef [])
  let pre := if real || dll then "#define DEV_REAL 1
" else ""
  let machine ← if dll then
      pure ((← inl "plugins/nyn/runtime/noema_fx_submit.c") ++ "
" ++ (← inl "plugins/nyn/runtime/noema_fx_device.c"))
    else if real then
      pure ((← rd "out/devtrace/vkfake.h") ++ "
" ++ (← inl "plugins/nyn/runtime/noema_fx_submit.c") ++ "
" ++ (← inl "plugins/nyn/runtime/noema_fx_device.c") ++ "
" ++ (← inl "plugins/nyn/harness/dev_real.c"))
    else pure ""
  let text := pre ++ "#define NOEMA_FX_ENTRY_RECORD 1
#define NRT_LIBRARY 1
#define NOEMA_TEL 1
" ++ (← rd "codegen/runtime/noema_tel.c") ++ "
" ++ (← rd "codegen/runtime/noema_rt.c") ++ "
" ++ (← rd "codegen/runtime/noema_win.c") ++ "
" ++
    (← rd "codegen/runtime/noema_fx_file.c") ++ "
" ++ gen ++ "
" ++ (← inl "plugins/nyn/runtime/noema_fx_nyn.c") ++ "
" ++
    (← inl "codegen/runtime/noema_fx_vk.c") ++ "
" ++ (← inl "plugins/nyn/runtime/noema_fx_vk_more.c") ++ "
" ++ machine ++ "
" ++
    (← inl "plugins/nyn/harness/dev_stub.c") ++ "
" ++ (← inl "plugins/nyn/executor/nyn_window_input.c") ++ "
" ++ (← inl "plugins/nyn/runtime/noema_fx_device_glue.c") ++ "
" ++
    (← inl "plugins/nyn/harness/dev_smoke.c")
  IO.FS.writeFile out text
  IO.println s!"wrote {out}: {text.utf8ByteSize} bytes"
  return 0

def main (args : List String) : IO UInt32 :=
  match args with
  | ["emit", out] => emitCmd out
  | ["bundle", repo, out] => bundleCmd repo out
  | ["smoke", repo, out] => smokeCmd repo out
  | ["smoke-real", repo, out] => smokeCmd repo out true
  | ["smoke-dll", repo, out] => smokeCmd repo out false true
  | _ => do IO.println "usage: noema-fxdevemit emit OUT.c | bundle REPO OUT.c"; return 2
