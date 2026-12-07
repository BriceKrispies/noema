import Noema.Pe.Report
import Noema.Pe.Policies
import NoemaShell.ToolRun
/-!
# The PE checker's shell (WG-6428)

Reads the executable and the linker map, runs the pure check (`Noema.Pe.check`) and returns the verdict
as the JSON record the build stores in the executable's provenance.  No decision is made here.
-/
open Noema Noema.Json Noema.Pe

namespace NoemaShell.PeCheck

def policyOf : String → Option Policy
  | "nyn-valley" => some nynValley
  | "c-backend" => some cBackend
  | _ => none

structure Outcome where
  verdict : Pe.Verdict
  json : J

/-- Check the executable `exe` against its map `map` under `policy`.  The record carries both files' hashes. -/
def checkFiles (policy : Policy) (exe map : System.FilePath) : IO Outcome := do
  let eb ← IO.FS.readBinFile exe
  let mt ← IO.FS.readFile map
  let v := check policy eb mt
  let base := verdictJson policy.name v
  let j := match base with
    | .obj kvs => J.obj (kvs ++ [("exeSha256", .str (ToolRun.sha256Hex eb)),
        ("linkMapSha256", .str (ToolRun.sha256Hex mt.toUTF8))])
    | j => j
  pure { verdict := v, json := j }

end NoemaShell.PeCheck
