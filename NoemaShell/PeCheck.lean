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
  | "nyn-bake-nyn" => some nynBakeNyn
  | "nyn-bake" => some nynBake
  | "c-backend" => some cBackend
  | _ => none

structure Outcome where
  verdict : Pe.Verdict
  json : J

/-- Check an executable's bytes against its linker map's text under `policy`.  The record carries both
hashes. -/
def checkBytes (policy : Policy) (eb : ByteArray) (mt : String) : Outcome :=
  let v := check policy eb mt
  let base := verdictJson policy.name v
  let j := match base with
    | .obj kvs => J.obj (kvs ++ [("exeSha256", .str (ToolRun.sha256Hex eb)),
        ("linkMapSha256", .str (ToolRun.sha256Hex mt.toUTF8))])
    | j => j
  { verdict := v, json := j }

/-- Check the executable file `exe` against its map file `map`. -/
def checkFiles (policy : Policy) (exe map : System.FilePath) : IO Outcome := do
  pure (checkBytes policy (← IO.FS.readBinFile exe) (← IO.FS.readFile map))

end NoemaShell.PeCheck
