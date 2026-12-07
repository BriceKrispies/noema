import Noema.Layer1.Model
/-!
# The objects of a file's regions (layer 1, WG-6540)

A host tree holds a `Region` node for each embedded piece of another language (`Model.lean`).  The node names the
object id of the child tree, which is the content id of the child's NSYN blob (`regionId`).  `regionObjects` gives
those child objects, so a commit stores them next to the host file: each region's `syn.File` (its tree printed in its
own plugin), and the regions of those trees in turn.  Pure; the store writes what it returns.
-/
namespace Noema.Layer1

/-- The syntax-file objects of every region of a tree, recursively, with their object ids.  `src` is the source object
of the host file (the children carry it too, as the host does).  `fuel` bounds the nesting. -/
def regionObjects (src : ObjId) : Nat → Tree → Except String (List (ObjId × DataVal))
  | 0, _ => .error "regions nested too deeply"
  | fuel + 1, t => do
    let mut acc : Array (ObjId × DataVal) := #[]
    for it in t.items do
      if it.form == .region then
        let rb ← parseRegionBody it.text
        let ct ← decode rb.child
        let some fv := fileOfTree ct src "" | .error s!"region {rb.lo}..{rb.hi} is not a single tree"
        acc := acc.push (regionId rb.child, fv)
        let sub ← regionObjects src fuel ct
        acc := acc ++ sub.toArray
    return acc.toList

end Noema.Layer1
