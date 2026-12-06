import Noema.Compile.IRLive
import Noema.Compile.IRLower
/-!
# Running a snapshot on the trimmed machine

`liveProgram s e` lowers a snapshot and an entry expression (`lower`) and annotates the result
(`annotProgram`); `liveRun` runs it.  Outcomes relate to the reference machine's by
`Noema.Compile.liveRun_correct` (module `IRLiveSim`): the same value, effect request, failure or
stuck state in the same number of steps, or `bail` (never for programs whose `case` arities the
snapshot's type declarations cover).
-/
namespace Noema.Compile

open Noema

/-- The field counts of the constructors of every type of the snapshot. -/
def typeTable (s : Snapshot) : List (List Nat) :=
  s.entries.filterMap fun (_, o) =>
    match o with
    | .type d => some (d.ctors.map (·.fields.length))
    | _ => none

/-- Lower and annotate. -/
def liveProgram (s : Snapshot) (e : Expr) : Option LProgram :=
  match lower s e with
  | .ok prog => annotProgram (typeTable s) prog
  | .error _ => none

/-- Run the annotated program from its entry. -/
def liveRun (lp : LProgram) (fuel : Nat) : LOutcome × Nat := lrun lp fuel lp.start

end Noema.Compile
