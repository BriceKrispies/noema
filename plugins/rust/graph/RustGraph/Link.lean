import RustGraph.Syntax
import RustGraph.Items
/-!
# Links between syntax items and MIR items (WG-6446)

The MIR export gives every body and ADT the span of its definition (call-site spans: a body made by a macro has the
span of the macro call).  `link` finds the syntax item that span belongs to:

* `1` exact: a syntax item starts at the span's start;
* `2` contained: no item starts there, so the smallest item containing the span (a macro call inside a function, a
  derive on a struct: the item the code was expanded from);
* `3` closure: the span of a closure, inside the item that holds it;
* `0` none.
-/
namespace RustGraph
open Noema

structure SynPos where
  key : String
  kind : String
  sl : Nat
  sc : Nat
  el : Nat
  ec : Nat
  xl : Nat
  xc : Nat

def le (a b : Nat × Nat) : Bool := a.1 < b.1 || (a.1 == b.1 && a.2 ≤ b.2)

/-- The syntax item of a MIR item at `loc`, with how it was found. -/
def link (items : Array SynPos) (loc : LocSpan) (closure : Bool) : Option (String × Nat) := Id.run do
  let start := (loc.lineLo, loc.colLo)
  let stop := (loc.lineHi, loc.colHi)
  let mut exact : Option SynPos := none
  let mut inner : Option SynPos := none
  for it in items do
    if it.sl == start.1 && it.sc == start.2 && !closure then
      match exact with
      | some e => if le (it.el, it.ec) (e.el, e.ec) then exact := some it
      | none => exact := some it
    if le (it.xl, it.xc) start && le stop (it.el, it.ec) then
      match inner with
      | some e => if le (e.xl, e.xc) (it.xl, it.xc) && le (it.el, it.ec) (e.el, e.ec) then inner := some it
      | none => inner := some it
  match exact with
  | some e => return some (e.key, 1)
  | none =>
    match inner with
    | some i => return some (i.key, if closure then 3 else 2)
    | none => return none

end RustGraph
