import Noema.Rev.Cids
import Noema.Coherent

/-! # Persistent, ordered projections of a snapshot

The index carries its specification. No caller can supply a different result
for the same snapshot. A fresh load scans the selected snapshot once. A
checked write refreshes just its write set, always reading final values.
-/
namespace Noema

abbrev EntryPredicate := ObjId × SemObject → Bool

/-- A filtered snapshot listing, maintained as a persistent ordered map. -/
abbrev Selection (p : EntryPredicate) (s : Snapshot) :=
  { m : OMap SemObject // m.toList = s.entries.filter p }

namespace Selection

variable {p : EntryPredicate} {s : Snapshot}

theorem unique (a b : Selection p s) : a = b :=
  Subtype.ext (OMap.ext (a.property.trans b.property.symm))

private theorem sorted (p : EntryPredicate) (s : Snapshot) : SortedL (s.entries.filter p) :=
  List.Pairwise.sublist (List.filter_sublist.map Prod.fst) s.wf

def fresh (p : EntryPredicate) (s : Snapshot) : Selection p s :=
  ⟨OMap.ofList (s.entries.filter p), OMap.toList_ofList (sorted p s)⟩

private def selected (p : EntryPredicate) (s : Snapshot) (k : ObjId) :=
  (s.get? k).filter (fun o => p (k, o))

private theorem lookup (p : EntryPredicate) (s : Snapshot) (k : ObjId) :
    (s.entries.filter p).lookup k = selected p s k := by
  apply Option.ext
  intro o
  rw [lookup_eq_some_iff_mem (sorted p s), List.mem_filter, ← lookup_eq_some_iff_mem s.wf,
    ← Snapshot.get?_eq_lookup]
  unfold selected
  cases s.get? k with
  | none => simp [Option.filter]
  | some x =>
    by_cases he : x = o
    · subst o
      cases hp : p (k, x) <;> simp [Option.filter, hp]
    · cases hp : p (k, x) <;> simp [Option.filter, hp, he]

private def refreshMap (p : EntryPredicate) (s : Snapshot) (keys : List ObjId)
    (m : OMap SemObject) :=
  keys.foldl (fun acc k => match selected p s k with
    | some o => acc.insert k o
    | none => acc.erase k) m

private theorem refreshed (p : EntryPredicate) (s : Snapshot) (k : ObjId) :
    ∀ (keys : List ObjId) (m : OMap SemObject),
      (refreshMap p s keys m).get? k = if k ∈ keys then selected p s k else m.get? k
  | [], m => by simp [refreshMap]
  | i :: is, m => by
    have ih := refreshed p s k is
    simp only [refreshMap, List.foldl_cons] at ih ⊢
    rw [ih]
    by_cases hk : k ∈ is
    · simp [hk]
    · simp only [hk, ↓reduceIte, List.mem_cons, or_false]
      by_cases he : k = i
      · subst he
        cases selected p s k <;> simp [OMap.get?_insert, OMap.get?_erase]
      · cases selected p s i <;> simp [OMap.get?_insert, OMap.get?_erase, he]

/-- The updated index is exact even for overwrites, duplicates, deletions,
and writes that move an object in or out of the projection. -/
def refresh (old : Selection p s) (next : Snapshot) (keys : List ObjId)
    (frame : ∀ k, k ∉ keys → s.get? k = next.get? k) : Selection p next :=
  ⟨refreshMap p next keys old.val, by
    apply OMap.entries_ext (OMap.sorted _) (sorted p next)
    intro k
    rw [← OMap.get?_eq_lookup, refreshed, OMap.get?_eq_lookup, old.property, lookup, lookup]
    split
    · rfl
    · next h => simp only [selected, frame k h]⟩

end Selection

namespace Txn

/-- Data may still have references. Reference validation consults the
complete dependency index separately. Malformed seals of any kind remain. -/
def validationRow (e : ObjId × SemObject) : Bool :=
  match e.2 with
  | .value _ | .source _ | .census _ => Coherent.isSeal e
  | _ => true

abbrev ValidationView := Selection validationRow

end Txn
end Noema
