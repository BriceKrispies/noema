import Lean
import Noema
import NynPlugin.FxBatch
import NynPlugin.FxDevDispatch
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

def fxPolicy : Policy :=
  [Kind.fileRead, .fileWrite, .fileMove, .fileRemove, .fileReadBegin, .fileReadPoll, .streamWrite,
   .memRead, .memBlock].map fun k => ⟨k, .unscoped⟩

def fxCase : NativeTest.Case :=
  { name := "fx", defs := NynPlugin.Fx.defs, permitted := fxPolicy, granted := fxPolicy, expect := "" }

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

/-- The device entries the program exports, with their module. -/
def deviceEntries : List Name := [`NynPlugin.FxDev.gateArr, `NynPlugin.FxDev.specProbe]

def emitCmd (out : String) : IO UInt32 := do
  let s0 ← match NativeTest.snapshotOf fxCase with
    | .ok s => pure s
    | .error e => do IO.println s!"FAIL construction: {e}"; return 1
  let objs ← match ← ingestOf #[`NynPlugin.FxDevDispatch, `NynPlugin.FxDevSpv] deviceEntries with
    | .ok o => pure o
    | .error e => do IO.println s!"FAIL ingest device: {e}"; return 1
  let s1 := objs.foldl (fun (s : Snapshot) (kv : ObjId × SemObject) => s.insert kv.1 kv.2) s0
  let tyOf (n : String) : Option Ty := (s1.toProgram.def? n).map (·.ty)
  let some tyRun := tyOf "fx.run" | do IO.println "FAIL no fx.run"; return 1
  let some tyDev := tyOf "lean.NynPlugin.FxDev.gateArr" | do IO.println "FAIL no device entry"; return 1
  IO.println s!"device entry type: {repr tyDev}"
  let entryE : NExpr := .con "fx.Entry" [] 0 [.ref "fx.run" [], .ref "lean.NynPlugin.FxDev.gateArr" []]
  let body ← match entryE.toDB [] with
    | .ok b => pure b
    | .error e => do IO.println s!"FAIL entry: {e}"; return 1
  let s := (s1.insert "fx.Entry" (.type ⟨0, [⟨"mk", [tyRun, tyDev]⟩]⟩)).insert "fx.entry" (.defn ⟨0, .adt "fx.Entry" [], body⟩)
  if let .error ds := Check.checkSnapshot s then
    for (id, d) in ds do IO.println s!"FAIL check {id}: {repr d}"
    return 1
  let prog ← match lower s (.ref "fx.entry" []) with
    | .ok p => pure p
    | .error _ => do IO.println "FAIL lowering"; return 1
  let eff : EffectiveAuthority := ⟨fxPolicy, fxPolicy, fxPolicy⟩
  let bobjs ← match ← NoemaTests.CBackend.ingestBackend with
    | .ok o => pure o
    | .error e => do IO.println s!"FAIL ingest backend: {e}"; return 1
  match NoemaTests.CBackend.emitC bobjs prog eff (Noema.Compile.typeTable s) with
  | .ok text =>
    IO.FS.writeFile out text
    IO.println s!"wrote {out}: {text.utf8ByteSize} bytes"
    return 0
  | .error e => do IO.println s!"FAIL backend: {e}"; return 1

def main (args : List String) : IO UInt32 :=
  match args with
  | ["emit", out] => emitCmd out
  | _ => do IO.println "usage: noema-fxdevemit emit OUT.c"; return 2
