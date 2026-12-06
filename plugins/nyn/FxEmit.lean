import Lean
import Noema
import NynPlugin.FxBatch
import NoemaShell.Ingest
import NoemaTests.CBackend
import NoemaTests.NativeTest
/-!
# `noema-fxemit`: nyn's file and write families compiled to C (WG-6308)

`noema-fxemit emit OUT.c` builds the snapshot of `NynPlugin.Fx.defs` (with the host vocabulary),
type checks it, lowers `fx.run` and has the Noema C backend (`Codegen.Backend.emitC`, run on the
reference machine) write the C text of the program, with the file, stream and memory-descriptor
host kinds granted: that grant is the executor part's whole authority.  The text is linked after
`codegen/runtime/noema_rt.c` and `noema_fx_file.c` (`plugins/nyn/runtime/noema_fx_nyn.c`).
-/
open Lean Noema Noema.Compile Noema.Authority

/-- The authority of the executor part: the kinds of `fileRead` to `memBlock`, unit subject. -/
/-- The executor part's authority (WG-6426): the file kinds are requested and permitted for any root
and granted none at compile time; the operator's roots arrive at run time (`Noema.Authority.executorGranted`). -/
def fxRequested : Policy := executorRequested

def fxGranted : Policy := executorGranted

def fxCase : NativeTest.Case :=
  { name := "fx", defs := NynPlugin.Fx.defs, permitted := fxRequested, granted := fxGranted, expect := "" }

def emitCmd (out : String) : IO UInt32 := do
  let s ← match NativeTest.snapshotOf fxCase with
    | .ok s => pure s
    | .error e => do IO.println s!"FAIL construction: {e}"; return 1
  if let .error ds := Check.checkSnapshot s then
    for (id, d) in ds do IO.println s!"FAIL check {id}: {repr d}"
    return 1
  let prog ← match lower s (.ref "fx.run" []) with
    | .ok p => pure p
    | .error _ => do IO.println "FAIL lowering"; return 1
  let eff : EffectiveAuthority := ⟨fxRequested, fxRequested, fxGranted⟩
  let objs ← match ← NoemaTests.CBackend.ingestBackend with
    | .ok o => pure o
    | .error e => do IO.println s!"FAIL ingest: {e}"; return 1
  match NoemaTests.CBackend.emitC objs prog eff (Noema.Compile.typeTable s) with
  | .ok text =>
    IO.FS.writeFile out text
    IO.println s!"wrote {out}: {text.utf8ByteSize} bytes"
    return 0
  | .error e => do IO.println s!"FAIL backend: {e}"; return 1

def main (args : List String) : IO UInt32 :=
  match args with
  | ["emit", out] => emitCmd out
  | _ => do IO.println "usage: noema-fxemit emit OUT.c"; return 2
