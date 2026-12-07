import NynStore.Link
import NynPlugin.NmirObjects
import Noema.Layer2.Contract
/-!
# NMIR functions linked down to nyn syntax items (WG-6476)

The layer-2 contract's link for an NMIR function (`NynPlugin.NmirObj.dialect`, `Noema.Layer2.Contract`).  A function
names its module, its written name and the position of its definition (`file:line:column`); `NynStore.linkOf` finds
the syntax item (exact, by name, or the item that contains the position), and this module turns that into the
contract's `l2.link` value.  A function with no item gets one `Unlinked` entry with its reason:

* `no-span`: the function's span is not `file:line:column`;
* `no-file`: the file is not among the ingested syntax files;
* `no-item`: the file is ingested but no item matches or contains the position.
-/
namespace NynStore.L2
open Noema Noema.Layer2

/-- `file:line:col` -> (file, line, col). -/
def splitSpan (s : String) : Option (String × Nat × Nat) :=
  match s.splitOn ":" |>.reverse with
  | c :: l :: rest =>
    match c.toNat?, l.toNat? with
    | some c, some l => some (":".intercalate rest.reverse, l, c)
    | _, _ => none
  | _ => none

/-- The `l2.link` of an NMIR function.  `resolve` maps the span's file to the ingested file's path, `positions` gives
the items of an ingested file, `repo` the layer-1 repository the items are stored under. -/
def linkOf (repo program : String) (f : NynPlugin.NMIR.Function) (resolve : String → String)
    (positions : String → Option (Array Pos)) : Link :=
  let down : Down :=
    match splitSpan f.span with
    | none => .unlinked "no-span"
    | some (file, line, col) =>
      match positions (resolve file) with
      | none => .unlinked "no-file"
      | some its =>
        match NynStore.linkOf its f.module f.written line col with
        | none => .unlinked "no-item"
        | some (key, how) => .node (Layer1.itemId repo key) how line col line col
  ⟨NynPlugin.NmirObj.dialect.name, "fn", NynPlugin.NmirObj.fnKey program f.symbol, [down]⟩

end NynStore.L2
