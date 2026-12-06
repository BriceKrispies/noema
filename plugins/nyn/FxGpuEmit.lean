import Lean
import Noema
import NynPlugin.FxGpuEntry
import NynPlugin.FxGpuSubmit
import NoemaShell.Ingest
import NoemaTests.CBackend
import NoemaTests.NativeTest
/-!
# `noema-fxgpuemit`: the executor with the graphics-submission handlers, compiled to C (WG-6398)

`noema-fxgpuemit emit OUT.c` is `noema-fxemit` (`FxEmit.lean`) for `NynPlugin.Fx.defsGpu`: the snapshot holds the
executor's definitions with the graphics-submission selector, and the handlers ingested from
`NynPlugin.FxGpuSubmit` (`NynPlugin.FxGpu.Sub.submit` and what it uses).  The text is linked as `noema_fx_nyn.c`
expects (`scripts/fxgpu.sh`), with `noema_fx_submit.c` registering the codes.
-/
open Lean Noema Noema.Compile Noema.Authority

/-- The executor part's authority (WG-6426): the file kinds are requested and permitted for any root
and granted none at compile time; the operator's roots arrive at run time (`Noema.Authority.executorGranted`). -/
def fxRequested : Policy := executorRequested

def fxGranted : Policy := executorGranted

def fxCase : NativeTest.Case :=
  { name := "fx", defs := NynPlugin.Fx.defsGpu, permitted := fxRequested, granted := fxGranted, expect := "" }

def ingestSubmit : IO (Except String (List (ObjId × SemObject))) := do
  unsafe enableInitializersExecution
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module := `NynPlugin.FxGpuSubmit }] {} (loadExts := true)
  let ctx : Core.Context := { fileName := "<fxgpuemit>", fileMap := default, maxHeartbeats := 0 }
  let consts := [`NynPlugin.FxGpu.Sub.submit]
  let (ing0, _) ← ((NoemaShell.Ingest.ingest consts).run').toIO ctx { env }
  let ing := ing0.pruneTo (consts.map NoemaShell.Ingest.irName)
  unless ing.unsupported.isEmpty do
    return .error ("unsupported: " ++ "; ".intercalate (ing.unsupported.map fun u => s!"{u.name}: {u.head}: {u.reason}"))
  match Noema.Ingest.translate "lean" ing.decls with
  | .ok es => return .ok es
  | .error ds => return .error s!"translate: {ds.length} errors"

def emitCmd (out : String) : IO UInt32 := do
  let s0 ← match NativeTest.snapshotOf fxCase with
    | .ok s => pure s
    | .error e => do IO.println s!"FAIL construction: {e}"; return 1
  let ing ← match ← ingestSubmit with
    | .ok es => pure es
    | .error e => do IO.println s!"FAIL ingest: {e}"; return 1
  let s := ing.foldl (fun (s : Snapshot) (kv : ObjId × SemObject) => s.insert kv.1 kv.2) s0
  if let .error ds := Check.checkSnapshot s then
    for (id, d) in ds do IO.println s!"FAIL check {id}: {repr d}"
    return 1
  let prog ← match lower s (.ref "fx.run" []) with
    | .ok p => pure p
    | .error _ => do IO.println "FAIL lowering"; return 1
  let eff : EffectiveAuthority := ⟨fxRequested, fxRequested, fxGranted⟩
  let objs ← match ← NoemaTests.CBackend.ingestBackend with
    | .ok o => pure o
    | .error e => do IO.println s!"FAIL ingest backend: {e}"; return 1
  match NoemaTests.CBackend.emitC objs prog eff (Noema.Compile.typeTable s) with
  | .ok text =>
    IO.FS.writeFile out text
    IO.println s!"wrote {out}: {text.utf8ByteSize} bytes, {ing.length} ingested objects"
    return 0
  | .error e => do IO.println s!"FAIL backend: {e}"; return 1

def main (args : List String) : IO UInt32 :=
  match args with
  | ["emit", out] => emitCmd out
  | _ => do IO.println "usage: noema-fxgpuemit emit OUT.c"; return 2
