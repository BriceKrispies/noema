import RustGraph.Link
import Noema.Layer2.Contract
/-!
# The Rust MIR graph as a layer-2 dialect (WG-6476)

The graph's items are the constructs of the dialect `rust-mir` (`Noema.Layer2.Contract`):

| construct kind | objects | key |
|---|---|---|
| `fn` (a body or a closure) | `rust.g.item:<unique path>`, constructor `Fn` | rustc's unique def path, prefixed by the crate |
| `adt` | `rust.g.item:<unique path>`, constructor `Adt` | the same |
| `impl`, `trait`, `alias` | `rust.g.item:<unique path>`, constructors `Impl`, `Trait`, `Alias` | the same |
| `promoted` | `rust.g.item:<unique path>::{promoted#<n>}`, constructor `Promoted` | the owner's path and the promoted index |

A `Stub` (a def with no body in the crate) and a `Callee` record (another crate's def seen from a call) are not
constructs: they are references.  The key is the unique path, never a table index (the key scheme of `Model.lean`).

Each construct has an `l2.link:rust-mir:<key>` object, written beside the item's `rust.g.loc:` object and derived
from it: the syntax item the construct's span is in (`Link.lean`) when there is one, else `Unlinked` with a named
reason.  `rust.g.loc` keeps the MIR's own span (it is part of the exporter's bytes); the link is the contract's view.

Layer 3 (WG-6441, `plugins/rust/translate`) writes the `l2.up:rust-mir:<key>` objects: the kernel definitions named
`rust.<unique path>` (`NAMING.md`), each with the rule that made it.  The rules a translation cites are the dialect's
`rules`; a body the rules refuse is a `Refused` entry with the refusal name (`Refusal.names`).
-/
namespace RustGraph.L2
open Noema Noema.Layer2

def kindOfCtor : Nat → Option String
  | 0 => some "fn"
  | 1 => some "adt"
  | 2 => some "impl"
  | 3 => some "trait"
  | 4 => some "alias"
  | 6 => some "promoted"
  | _ => none

/-- The dialect declaration. -/
def dialect : Dialect :=
  { name := "rust-mir"
    grammar := "rust"
    kinds := [0, 1, 2, 3, 4, 6].filterMap fun c =>
      (kindOfCtor c).map fun n => { name := n, typeId := "rust.g.Item", idPrefix := "rust.g.item:", ctor := some c }
    rules := ["rust-mir.body", "rust-mir.adt", "rust-mir.impl", "rust-mir.trait", "rust-mir.alias",
      "rust-mir.promoted"]
    keys := "rustc's unique def path with its disambiguators, prefixed by the crate; a promoted adds ::{promoted#n}" }

/-- The contract's link kind for the graph's own: `1` exact stays, `2` contained and `3` closure are both
`3` (contained: the smallest item holding the span). -/
def howOf : Nat → Nat
  | 1 => 1
  | _ => 3

/-- The `l2.link` of a construct: the syntax item its span is in (with how `Link.lean` found it) or a named reason.
`repo` is the layer-1 repository the syntax items were stored under. -/
def linkOf (repo kind key : String) (loc : Option LocSpan) (syn : Option (String × Nat)) : Link :=
  let down : Down :=
    match loc, syn with
    | none, _ => .unlinked "no-span"
    | some _, none => .unlinked "no-syntax-item"
    | some l, some (item, how) =>
      .node (Noema.Layer1.itemId repo item) (howOf how) l.lineLo l.colLo l.lineHi l.colHi
  ⟨dialect.name, kind, key, [down]⟩

end RustGraph.L2
