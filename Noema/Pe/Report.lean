import Noema.Pe.Check
import Noema.Api.Json
/-!
# The verdict as a JSON record (WG-6428)

What the build writes into the executable's provenance: the verdict, every violation with its reason, the
import table, the imports each role's code references and the allow-list each role is held to.
-/
namespace Noema.Pe
open Noema.Json

def violationJson (v : Violation) : J :=
  J.obj [("rule", .str v.rule), ("detail", .str v.detail), ("count", .num v.count)]

def verdictJson (policy : String) (v : Verdict) : J :=
  J.obj [
    ("policy", .str policy),
    ("verdict", .str (if v.ok then "accepted" else "refused")),
    ("violations", .arr (v.violations.map violationJson)),
    ("entry", .str v.entry),
    ("instructions", .num v.insns),
    ("importTable", .arr (v.imports.map fun (d, n) => J.obj [("dll", .str d), ("name", .str n)])),
    ("importsUsedByRole", .obj (v.uses.map fun (r, ns) => (r, J.arr (ns.map J.str)))),
    ("allowListByRole", .obj (v.allow.map fun (r, ns) => (r, J.arr (ns.map J.str)))),
    ("codeBytesByRole", .obj (v.codeBytes.map fun (r, n) => (r, J.num n)))]

end Noema.Pe
