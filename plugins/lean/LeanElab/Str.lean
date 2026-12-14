import Noema.Core.Machine
import Noema.Lib.Str
import Noema.Graph.Object

namespace LeanElab.Str
open Noema

example (a b : String) : Lib.strLt a b = decide (a < b) := rfl

/-- Run the two stored comparison functions on every ordered pair in the corpus. -/
def agreement (snap : Snapshot) : Except String Nat := do
  let inputs := ["", "A", "a", "aa", "a\x00", "é", "é", "λ", "🌍"]
  let eval := fun n a b => (run snap.toProgram 500
    (Config.start (.app (.app (.ref ("lean.Noema.Lib." ++ n) []) (.lit (.str a))) (.lit (.str b))))).1
  for a in inputs do
    for b in inputs do
      let .value (.lit (.bool lt)) := eval "strLt" a b | throw "strLt did not return a Boolean"
      unless lt == Lib.strLt a b do throw "strLt differs from Lean"
      let .value (.con id k []) := eval "strCmp" a b | throw "strCmp did not return Cmp"
      let expected := match Lib.strCmp a b with | .lt => 0 | .eq => 1 | .gt => 2
      unless id == "lean.Noema.Lib.Cmp" && k == expected do throw "strCmp differs from Lean"
  return inputs.length * inputs.length * 2

end LeanElab.Str
