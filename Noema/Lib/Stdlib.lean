import Noema.Lib.Stdlib.Core
import Noema.Lib.Stdlib.Int
import Noema.Lib.Stdlib.Rand
import Noema.Lib.Stdlib.Float
import Noema.Lib.Stdlib.FloatText
import Noema.Lib.Stdlib.Text
import Noema.Lib.Stdlib.Unicode
import Noema.Lib.Stdlib.UnicodeProps
import Noema.Lib.Stdlib.Ui
import Noema.Lib.Stdlib.Crypto
import Noema.Lib.Stdlib.Json
/-!
# The standard library of the Noema language (WG-6706)

Every object of the library (`std.*` types and definitions), in one list, and the snapshot that holds them. The parts:
`Noema.Stdlib.Core` (ordering, options, results, tuples, arrays, maps, sets, equality and order); `Noema.Stdlib.Crypto` (SHA-256); `Noema.Stdlib.Json` (JSON text, as serde_json reads it); `Noema.Stdlib.FloatText` (the text of an `f64`, as serde_json writes it); `Noema.Stdlib.UnicodeProps` (Unicode properties,
lowercasing, grapheme clusters); `Noema.Stdlib.Ui` (the
application and frame types a host draws and reports with).
-/
namespace Noema.Stdlib

open Noema

/-- Every object of the standard library. -/
def objects : Objs := coreObjects ++ uiObjects ++ jsonObjects ++ defs (intDefs ++ randDefs ++ floatDefs ++ floatTextDefs ++ textDefs ++ unicodeDefs ++ unicodePropDefs ++ cryptoDefs)

/-- The snapshot of the standard library alone. -/
def snapshot : Snapshot := Snapshot.ofList objects

/-- The kernel's view of the library. -/
def program : Program := snapshot.toProgram

end Noema.Stdlib
