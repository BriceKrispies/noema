import Noema.Txn.Types
/-!
# The content ids of a snapshot, shared between revisions (WG-6473)

A revision carries the content id of every entry's object, so that neither a commit nor a load hashes the
unchanged objects of a snapshot again (WG-6431).  Held as a list per revision, those ids cost every revision the
size of its snapshot: a history of r revisions of n objects held r·n ids.  `CidMap` holds them as an ordered
map from object id to content id instead (`OMap`, a persistent tree), so a revision's map is its parent's with
the changed keys replaced and shares every other node with it.

`CidMap.Of m s`: `m` gives, for every object id, the content id of the object `s` holds there.  Its listing is
then the entries' ids and content ids in order (`CidMap.toList_of`), which is what the snapshot id and the
persisted rows are made from.  `cmapFrom` makes the map of a new snapshot from the map of an old one, writing
only the keys whose object differs (`changedKeys`, decided by pointer first, so a shared object costs nothing).
-/
namespace Noema
open Hash

/-! ## Maps of content ids -/

abbrev CidMap := OMap ContentId

/-- `m` is the content-id map of the snapshot `s`. -/
def CidMap.Of (m : CidMap) (s : Snapshot) : Prop := ∀ k, m.get? k = (s.get? k).map contentIdOf

namespace OMap
variable {α : Type}

/-- Project the ordered keys and values in one traversal, without
materializing a second list of intermediate pairs. -/
@[specialize] def project {β : Type} (m : OMap α) (f : String → α → β) : List β :=
  Quotient.lift (fun t : OTree α => t.foldr (fun k v xs => f k v :: xs) [])
    (fun a b (h : a.toList = b.toList) => by
      rw [Std.TreeMap.foldr_eq_foldr_toList, Std.TreeMap.foldr_eq_foldr_toList, h]) m

theorem project_eq {β : Type} (m : OMap α) (f : String → α → β) :
    m.project f = m.toList.map (fun p => f p.1 p.2) := by
  induction m using Quotient.inductionOn with
  | _ t =>
    change t.foldr (fun k v xs => f k v :: xs) [] = t.toList.map _
    rw [Std.TreeMap.foldr_eq_foldr_toList]
    induction t.toList with
    | nil => rfl
    | cons x xs ih => exact congrArg (List.cons (f x.1 x.2)) ih

theorem get?_insert (m : OMap α) (k k' : String) (v : α) :
    (m.insert k v).get? k' = if k' = k then some v else m.get? k' := by
  rw [get?_eq_lookup, toList_insert]
  by_cases h : k' = k
  · subst h; simp [lookup_insertL_self]
  · simp only [h, ↓reduceIte]; rw [lookup_insertL_ne _ h, ← get?_eq_lookup]

theorem get?_erase (m : OMap α) (k k' : String) :
    (m.erase k).get? k' = if k' = k then none else m.get? k' := by
  rw [get?_eq_lookup, toList_erase]
  by_cases h : k' = k
  · subst h; simp [lookup_eraseL_self _ m.sorted]
  · simp only [h, ↓reduceIte]; rw [lookup_eraseL_ne h, ← get?_eq_lookup]

theorem get?_empty (k : String) : (empty : OMap α).get? k = none := by
  rw [get?_eq_lookup]; rfl

end OMap

theorem lookup_map_snd {α β : Type} (f : α → β) (k : String) :
    ∀ l : List (String × α), (l.map fun e => (e.1, f e.2)).lookup k = (l.lookup k).map f
  | [] => rfl
  | (k', v) :: rest => by
    simp only [List.map_cons, List.lookup]
    split <;> simp_all [lookup_map_snd f k rest]

theorem sortedL_map_snd {α β : Type} (f : α → β) {l : List (String × α)} (h : SortedL l) :
    SortedL (l.map fun e => (e.1, f e.2)) := by
  unfold SortedL at h ⊢
  rw [List.map_map]
  exact h

/-- The listing of a content-id map of `s`: the entries' ids with their objects' content ids, in order. -/
theorem CidMap.toList_of {m : CidMap} {s : Snapshot} (h : m.Of s) :
    m.toList = s.entries.map fun e => (e.1, contentIdOf e.2) := by
  apply OMap.entries_ext m.sorted (sortedL_map_snd _ s.wf)
  intro k
  rw [← OMap.get?_eq_lookup, h k, lookup_map_snd, Snapshot.get?_eq_lookup]

/-- The content ids of a map of `s`, in entry order. -/
theorem CidMap.cids_of {m : CidMap} {s : Snapshot} (h : m.Of s) :
    m.toList.map Prod.snd = s.entries.map fun e => contentIdOf e.2 := by
  rw [CidMap.toList_of h, List.map_map]; rfl

theorem CidMap.of_empty : CidMap.Of OMap.empty Snapshot.empty := by
  intro k
  rw [OMap.get?_empty, Snapshot.get?_eq_lookup]
  rfl

/-- Two maps of the same snapshot are equal. -/
theorem CidMap.eq_of_of {a b : CidMap} {s : Snapshot} (ha : a.Of s) (hb : b.Of s) : a = b :=
  OMap.ext_get fun k => by rw [ha k, hb k]

/-! ## The map of a new snapshot from the map of an old one -/

/-- Whether `old` holds the object of entry `e` at its id (pointer equality first). -/
def sameAt (old : Snapshot) (e : ObjId × SemObject) : Bool :=
  match old.get? e.1 with
  | some o => withPtrEq o e.2 (fun _ => decide (o = e.2)) (fun h => by simp [h])
  | none => false

theorem sameAt_eq {old : Snapshot} {e : ObjId × SemObject} (h : sameAt old e = true) : old.get? e.1 = some e.2 := by
  unfold sameAt at h
  split at h
  · next o ho => simp only [withPtrEq, decide_eq_true_eq] at h; rw [ho, h]
  · contradiction

/-- The ids at which `new` differs from `old`: entries of `new` that `old` does not hold, then ids of `old`
that `new` lacks. -/
def changedKeys (old new : Snapshot) : List ObjId :=
  (new.entries.filter fun e => !sameAt old e).map Prod.fst ++
    (old.entries.filter fun e => (new.get? e.1).isNone).map Prod.fst

theorem get?_eq_of_not_changed {old new : Snapshot} {k : ObjId} (h : k ∉ changedKeys old new) :
    old.get? k = new.get? k := by
  simp only [changedKeys, List.mem_append, List.mem_map, List.mem_filter, not_or, not_exists, not_and,
    Bool.not_eq_true'] at h
  obtain ⟨h1, h2⟩ := h
  cases hn : new.get? k with
  | some o =>
    have hm := Snapshot.mem_of_get? hn
    by_cases hs : sameAt old (k, o) = true
    · exact sameAt_eq hs
    · exact absurd rfl (h1 (k, o) ⟨hm, by simpa using hs⟩)
  | none =>
    cases ho : old.get? k with
    | none => rfl
    | some o =>
      have hm := Snapshot.mem_of_get? ho
      exact absurd rfl (h2 (k, o) ⟨hm, by simp [hn]⟩)

/-- Write the content ids of `new` at `ks` into `m`. -/
def setCids (new : Snapshot) (m : CidMap) (ks : List ObjId) : CidMap :=
  ks.foldl (fun m k => match new.get? k with
    | some o => m.insert k (contentIdOf o)
    | none => m.erase k) m

theorem get?_setCids (new : Snapshot) (k : ObjId) :
    ∀ (ks : List ObjId) (m : CidMap),
      (setCids new m ks).get? k = if k ∈ ks then (new.get? k).map contentIdOf else m.get? k
  | [], m => by simp [setCids]
  | k' :: ks, m => by
    have ih := get?_setCids new k ks
    simp only [setCids, List.foldl_cons] at ih ⊢
    rw [ih]
    by_cases hk : k ∈ ks
    · simp [hk]
    · simp only [hk, ↓reduceIte, List.mem_cons, or_false]
      by_cases he : k = k'
      · subst he
        simp only [↓reduceIte]
        cases hn : new.get? k <;> simp [OMap.get?_insert, OMap.get?_erase]
      · simp only [he, ↓reduceIte]
        cases new.get? k' <;> simp [OMap.get?_insert, OMap.get?_erase, he]

/-- The map of `new` from the map of `old` when `new` can differ from `old` only at `ks`: only `ks` are written,
so the result shares every other node with `om`. -/
def cmapWith (old : Snapshot) (om : CidMap) (hom : om.Of old) (new : Snapshot) (ks : List ObjId)
    (hks : ∀ k, k ∉ ks → old.get? k = new.get? k) : { m : CidMap // m.Of new } :=
  ⟨setCids new om ks, fun k => by
    rw [get?_setCids]
    split
    · rfl
    · next hk => rw [hom k, hks k hk]⟩

/-- The map of `new` from the map of `old`: only the changed ids are written (`changedKeys`). -/
def cmapFrom (old : Snapshot) (om : CidMap) (hom : om.Of old) (new : Snapshot) : { m : CidMap // m.Of new } :=
  cmapWith old om hom new (changedKeys old new) fun _ hk => get?_eq_of_not_changed hk

/-- The map of a snapshot built from nothing (every key written). -/
def cmapOf (s : Snapshot) : { m : CidMap // m.Of s } := cmapFrom Snapshot.empty OMap.empty CidMap.of_empty s


/-- Enumerate only the keys a transaction can have changed. A map orders
and deduplicates them, and a deletion contributes no new object row. -/
def touchedMap (s : Snapshot) (keys : List ObjId) : OMap SemObject :=
  keys.foldl (fun m k => match s.get? k with
    | some o => m.insert k o
    | none => m) OMap.empty

private theorem touchedMap_get (s : Snapshot) (k : ObjId) (keys : List ObjId) :
    (touchedMap s keys).get? k = if k ∈ keys then s.get? k else none := by
  suffices h : ∀ (ks : List ObjId) (m : OMap SemObject),
      (ks.foldl (fun m i => match s.get? i with | some o => m.insert i o | none => m) m).get? k =
        if k ∈ ks && (s.get? k).isSome then s.get? k else m.get? k by
    unfold touchedMap
    rw [h, OMap.get?_empty]
    cases s.get? k <;> simp
  intro ks
  induction ks with
  | nil => simp
  | cons i is ih =>
    intro m
    rw [List.foldl_cons, ih]
    by_cases e : k = i
    · subst i; cases s.get? k <;> simp [OMap.get?_insert]
    · cases s.get? i <;> simp [e, OMap.get?_insert]

def changedEntries (base s : Snapshot) :=
  s.entries.filter fun e => !sameAt base e

/-- The write set is a conservative bound, including duplicate puts,
removals and puts of the old value. Its filtered listing is exact. -/
theorem touchedMap_delta (base s : Snapshot) (keys : List ObjId)
    (h : ∀ k, k ∉ keys → base.get? k = s.get? k) :
    ((touchedMap s keys).toList.filter fun e => !sameAt base e) = changedEntries base s := by
  have sorted (l : List (ObjId × SemObject)) (hl : SortedL l) :
      SortedL (l.filter fun e => !sameAt base e) :=
    List.Pairwise.sublist (List.filter_sublist.map Prod.fst) hl
  have a := sorted _ (touchedMap s keys).sorted
  have b := sorted _ s.wf
  apply OMap.entries_ext a b
  intro k
  apply Option.ext
  intro v
  rw [lookup_eq_some_iff_mem a, lookup_eq_some_iff_mem b, List.mem_filter, List.mem_filter,
      ← lookup_eq_some_iff_mem (touchedMap s keys).sorted, ← OMap.get?_eq_lookup,
      touchedMap_get, ← lookup_eq_some_iff_mem s.wf, ← Snapshot.get?_eq_lookup]
  by_cases hk : k ∈ keys
  · simp [hk]
  · simp only [hk, ↓reduceIte, reduceCtorEq, false_and, false_iff, not_and]
    intro hv
    simp [sameAt, h k hk, hv, withPtrEq]

/-- A revision-local accelerator cannot substitute a delta for a different
parent. Pointer equality only accelerates a structural equality test. -/
abbrev EntryDelta (s : Snapshot) :=
  (base : Snapshot) → { rows : List (ObjId × SemObject) // rows = changedEntries base s }

def fullDelta (s : Snapshot) : EntryDelta s := fun base => ⟨changedEntries base s, rfl⟩

def touchedDelta (base s : Snapshot) (keys : List ObjId)
    (h : ∀ k, k ∉ keys → base.get? k = s.get? k) : EntryDelta s := fun other =>
  if e : withPtrEq base other (fun _ => decide (base = other)) (fun he => by simp [he]) then
    ⟨(touchedMap s keys).toList.filter fun x => !sameAt base x, by
      have eq : base = other := by simpa [withPtrEq] using e
      rw [← eq]; exact touchedMap_delta base s keys h⟩
  else fullDelta s other

end Noema
