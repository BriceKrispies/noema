import Noema.Graph.Object
import Std.Data.HashMap
/-!
# Hash index of a snapshot

`Snapshot.get?` is an association-list lookup, linear in the position of the key.
A refresh looks up every object and every reference, so on a snapshot of `n`
objects its cost would be quadratic in `n`.  This module builds a hash index of a
snapshot once and answers every lookup exactly as `Snapshot.get?` does, first
occurrence first (`SnapIndex.get?_of`).  Hence the indexed kernel view is the
snapshot's own (`SnapIndex.toProgram_of`).
-/
namespace Noema.Incr

/-- Hash index of a snapshot: each key maps to the value of its first entry. -/
abbrev SnapIndex := Std.HashMap ObjId SemObject

/-- Insert the entries back to front, so that the first occurrence of a key is the one left. -/
def SnapIndex.of (s : Snapshot) : SnapIndex :=
  s.entries.foldr (fun p m => m.insert p.1 p.2) ∅

theorem SnapIndex.get?_foldr : ∀ (l : List (ObjId × SemObject)) (k : ObjId),
    (l.foldr (fun p m => m.insert p.1 p.2) (∅ : SnapIndex))[k]? = l.lookup k
  | [], k => by simp
  | (a, o) :: l, k => by
    rw [List.foldr_cons, Std.HashMap.getElem?_insert, SnapIndex.get?_foldr l k]
    simp only [List.lookup]
    by_cases h : a = k
    · subst h; simp
    · have hb : (k == a) = false := by simp [Ne.symm h]
      simp [h, hb]

theorem SnapIndex.get?_of (s : Snapshot) (k : ObjId) : (SnapIndex.of s)[k]? = s.get? k :=
  (SnapIndex.get?_foldr s.entries k).trans (Snapshot.get?_eq_lookup s k).symm

/-- The kernel view through the index: the same declarations as `Snapshot.toProgram`. -/
def SnapIndex.toProgram (idx : SnapIndex) : Program where
  type? id := match idx[id]? with | some (.type d) => some d | _ => none
  eff? id := match idx[id]? with | some (.effect d) => some d | _ => none
  def? id := match idx[id]? with | some (.defn d) => some d | some (.primitive p) => some p.ref | _ => none
  foreign? id := match idx[id]? with | some (.foreign d) => some (d.params, d.res) | _ => none

theorem SnapIndex.toProgram_of (s : Snapshot) : (SnapIndex.of s).toProgram = s.toProgram := by
  simp only [SnapIndex.toProgram, Snapshot.toProgram, SnapIndex.get?_of]
  rfl

end Noema.Incr
