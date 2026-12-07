import RustGraph.Items
import Std.Data.HashSet
/-!
# The edges read backwards: `rust.g.in:<key>` (WG-6446)

An item stores the edges that leave it.  The edges that arrive at a def (who calls it, which items mention it as a
type, which impls implement it or are for it, who touches its fields) are another object per def, so that a question
about one def is one lookup and never a scan.  These objects are derived from the items' edges and are rewritten
when an item's edges change; an item's own object never depends on them.

`Rev` accumulates the arriving edges while the items are built; `Rev.objects` writes them.
-/
namespace RustGraph
open Noema RustMir

structure Rev where
  calls : Std.HashMap String (Array (String × Nat × Nat × Nat)) := {}
  types : Std.HashMap String (Array String) := {}
  refs : Std.HashMap String (Array String) := {}
  fields : Std.HashMap String (Array (String × Nat × Nat × Nat)) := {}
  ctors : Std.HashMap String (Array (String × Nat × Nat)) := {}
  impls : Std.HashMap String (Array String) := {}
  implFor : Std.HashMap String (Array String) := {}
  implItems : Std.HashMap String (Array String) := {}

def pushTo {β : Type} (m : Std.HashMap String (Array β)) (k : String) (v : β) : Std.HashMap String (Array β) :=
  m.insert k ((m.getD k #[]).push v)

def Rev.add (r : Rev) (key : String) (e : Edges) : Rev := Id.run do
  let mut r := r
  for (t, res, slot, n) in e.calls do r := { r with calls := pushTo r.calls t (key, res, slot, n) }
  for t in e.types do r := { r with types := pushTo r.types t key }
  for t in e.refs do r := { r with refs := pushTo r.refs t key }
  for (a, v, f, n) in e.fields do r := { r with fields := pushTo r.fields a (key, v, f, n) }
  for (a, v, n) in e.ctors do r := { r with ctors := pushTo r.ctors a (key, v, n) }
  for t in e.traits do r := { r with impls := pushTo r.impls t key }
  for t in e.selfTys do r := { r with implFor := pushTo r.implFor t key }
  for (i, t) in e.implItems do
    match t with
    | some ti => r := { r with implItems := pushTo r.implItems ti i }
    | none => pure ()
  return r

def inValue (r : Rev) (k : String) : DataVal :=
  let calls := ((r.calls.getD k #[]).qsort tuple4lt).toList.map fun (t, res, s, n) => gcon "CallEdge" 0 [strD t, nD res, nD s, nD n]
  let fields := ((r.fields.getD k #[]).qsort tuple4lt).toList.map fun (a, v, f, n) => gcon "FieldEdge" 0 [strD a, nD v, nD f, nD n]
  let ctors := ((r.ctors.getD k #[]).qsort (fun x y => x.1 < y.1 || (x.1 == y.1 && x.2.1 < y.2.1))).toList.map
    fun (a, v, n) => gcon "CtorEdge" 0 [strD a, nD v, nD n]
  gcon "In" 0 [lstD calls, lstS (dedup (r.types.getD k #[])).toList, lstS (dedup (r.refs.getD k #[])).toList,
    lstD fields, lstD ctors, lstS (dedup (r.impls.getD k #[])).toList, lstS (dedup (r.implFor.getD k #[])).toList,
    lstS (dedup (r.implItems.getD k #[])).toList]

/-- Every def something points at. -/
def Rev.targets (r : Rev) : Array String :=
  let s : Std.HashSet String := {}
  let s := r.calls.fold (fun s k _ => s.insert k) s
  let s := r.types.fold (fun s k _ => s.insert k) s
  let s := r.refs.fold (fun s k _ => s.insert k) s
  let s := r.fields.fold (fun s k _ => s.insert k) s
  let s := r.ctors.fold (fun s k _ => s.insert k) s
  let s := r.impls.fold (fun s k _ => s.insert k) s
  let s := r.implFor.fold (fun s k _ => s.insert k) s
  let s := r.implItems.fold (fun s k _ => s.insert k) s
  (s.toArray).qsort (· < ·)

def Rev.objects (r : Rev) : Array (ObjId × SemObject) :=
  r.targets.map fun k => (inId k, .value ⟨gT "In", inValue r k⟩)

def InView.ofD : DataVal → Option Edges
  | .con _ 0 [c, ty, rf, f, ct, im, fo, ii] =>
    Edges.ofD (gcon "Edges" 0 [c, ty, rf, f, ct, im, fo, lstD [], ii])
  | _ => none

end RustGraph
