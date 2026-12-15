import Noema.Layer1.Model

/-! A typed sequence for plugin source models. Balanced construction keeps the
store's ordinary value checker and codecs at logarithmic nesting depth even for
large compiler tables and source files. -/
namespace Noema.Layer1.SourceSeq
open Noema

def id := "source.model.Sequence"
def ty (t : Ty) : Ty := .adt id [t]
def object : ObjId × SemObject :=
  (id, .type ⟨1, [⟨"Empty", []⟩, ⟨"Item", [.tvar 0]⟩,
    ⟨"Join", [ty (.tvar 0), ty (.tvar 0)]⟩]⟩)

def pack (xs : Array DataVal) : DataVal :=
  let rec build (lo n : Nat) (bounded : lo + n ≤ xs.size) : DataVal :=
    match n with
    | 0 => .con id 0 []
    | 1 => .con id 1 [xs[lo]'(by omega)]
    | k + 2 =>
      let m := (k + 2) / 2
      .con id 2 [build lo m (by dsimp [m]; omega),
        build (lo + m) (k + 2 - m) (by dsimp [m]; omega)]
    termination_by n
    decreasing_by all_goals omega
  build 0 xs.size (by omega)

def unpack : DataVal → Option (List DataVal)
  | .con _ 0 [] => some []
  | .con _ 1 [x] => some [x]
  | .con _ 2 [l, r] => return (← unpack l) ++ (← unpack r)
  | _ => none

end Noema.Layer1.SourceSeq
