import Noema.Layer1.Model
/-!
# The objects of a file's regions (layer 1, WG-6540)

A host tree holds a `Region` node for each embedded piece of another language (`Model.lean`).  The node names the
object id of the child tree, which is the content id of the child's NSYN blob (`regionId`).  `regionObjects` gives
those child objects, so a commit stores them next to the host file: each region's `syn.File` (its tree printed in its
own plugin), and the regions of those trees in turn.  Pure; the store writes what it returns.

A region object is named by its content alone, so its value holds nothing but that content (WG-6712): the child's
`syn.File` has an empty `source` and `unit`.  The same embedded text in two host files (the same code block in two
Markdown files) is then one object that both hosts link, not two values under one id.  Which file a region came from
is the host's to say: the host's tree names the region's id, and the host's `syn.File` names its source object.
-/
namespace Noema.Layer1

/-- The syntax-file objects of every region of a tree, recursively, with their object ids.  Each value is a function of
its child blob only (the id's content), never of the host.  `fuel` bounds the nesting. -/
def regionObjects : Nat → Tree → Except String (List (ObjId × DataVal))
  | 0, _ => .error "regions nested too deeply"
  | fuel + 1, t => do
    let mut acc : Array (ObjId × DataVal) := #[]
    for it in t.items do
      if it.form == .region then
        let rb ← parseRegionBody it.text
        let ct ← decode rb.child
        let some fv := fileOfTree ct "" "" | .error s!"region {rb.lo}..{rb.hi} is not a single tree"
        acc := acc.push (regionId rb.child, fv)
        let sub ← regionObjects fuel ct
        acc := acc ++ sub.toArray
    return acc.toList

end Noema.Layer1
