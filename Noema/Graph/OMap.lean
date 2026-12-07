import Std.Data.TreeMap
/-!
# Ordered maps keyed by strings

`OMap α` is the representation of a snapshot's object map (and of the maps beside it, such as the content
ids of a revision): a persistent balanced tree (`Std.TreeMap`), so `get?`, `insert` and `erase` cost
O(log n) and two maps that differ in k keys share all but O(k log n) nodes.

The *specification* is the sorted association list, `toList`: keys strictly increasing, hence no duplicate
keys.  Every operation is proved to act on `toList` as the list-level function (`insertL`, `eraseL`) does, and
`get?` is `List.lookup` on it (`get?_eq_lookup`).  Two maps with the same `toList` are *equal* (`ext`): `OMap`
is the quotient of trees by their `toList`, so the shape of the tree is invisible to every statement.  A
quotient costs nothing at run time (`Quot.mk` is the identity and `Quot.lift f` is `f`).

The list-level laws (sortedness, lookup after insert and erase, extensionality) are stated for any value type
and are what `Noema.Snapshot` and the revision layer rest on.
-/
namespace Noema

/-! ## The list-level specification -/

section lists
variable {α : Type}

/-- Keys strictly increasing: canonical order, hence no duplicate keys. -/
def SortedL (l : List (String × α)) : Prop := (l.map Prod.fst).Pairwise (· < ·)

/-- Insert or replace, keeping keys sorted. -/
def OMap.insertL (id : String) (o : α) : List (String × α) → List (String × α)
  | [] => [(id, o)]
  | (k, v) :: rest =>
    if id < k then (id, o) :: (k, v) :: rest
    else if id = k then (id, o) :: rest
    else (k, v) :: OMap.insertL id o rest

/-- Remove a key. -/
def OMap.eraseL (id : String) : List (String × α) → List (String × α)
  | [] => []
  | (k, v) :: rest => if id = k then rest else (k, v) :: OMap.eraseL id rest

theorem OMap.pairwise_keys_cons {k : String} {v : α} {l : List (String × α)} :
    (((k, v) :: l).map Prod.fst).Pairwise (· < ·) ↔
      (∀ p ∈ l, k < p.1) ∧ (l.map Prod.fst).Pairwise (· < ·) := by
  simp [List.pairwise_cons]


/-- Whether the keys of `es` increase strictly from the key `a`: adjacent pairs only. -/
def chainL (a : String) : List (String × α) → Bool
  | [] => true
  | e :: es => decide (a < e.1) && chainL e.1 es

theorem chainL_iff : ∀ (es : List (String × α)) (a : String),
    chainL a es = true ↔ List.Pairwise (· < ·) (a :: es.map Prod.fst)
  | [], a => by simp [chainL]
  | e :: es, a => by
    have ih := chainL_iff es e.1
    simp only [chainL, Bool.and_eq_true, decide_eq_true_eq]
    rw [List.map_cons, List.pairwise_cons]
    constructor
    · rintro ⟨h1, h2⟩
      have h2' := ih.1 h2
      refine ⟨fun x hx => ?_, h2'⟩
      rcases List.mem_cons.1 hx with rfl | hx
      · exact h1
      · exact Std.lt_trans h1 ((List.pairwise_cons.1 h2').1 x hx)
    · rintro ⟨h1, h2⟩
      exact ⟨h1 _ (List.mem_cons_self ..), ih.2 h2⟩

/-- Sortedness is decided in one pass over adjacent keys (the specification, `Pairwise`, compares every
pair: quadratic). -/
instance (l : List (String × α)) : Decidable (SortedL l) :=
  match h : l with
  | [] => isTrue (by unfold SortedL; exact List.Pairwise.nil)
  | e :: es =>
    if hc : chainL e.1 es = true then isTrue (by unfold SortedL; exact (chainL_iff es e.1).1 hc)
    else isFalse (fun hw => hc ((chainL_iff es e.1).2 hw))

theorem mem_insertL {id : String} {o : α} :
    ∀ {l : List (String × α)} {p}, p ∈ OMap.insertL id o l → p = (id, o) ∨ p ∈ l
  | [], p, h => by simp [OMap.insertL] at h; exact .inl h
  | (k, v) :: rest, p, h => by
    simp only [OMap.insertL] at h
    split at h
    · simp at h; rcases h with h | h | h <;> simp_all
    · split at h
      · simp at h; rcases h with h | h <;> simp_all
      · simp at h
        rcases h with h | h
        · exact .inr (by simp [h])
        · rcases mem_insertL h with h' | h'
          · exact .inl h'
          · exact .inr (by simp [h'])

theorem insertL_sorted {id : String} {o : α} :
    ∀ {l : List (String × α)}, SortedL l → SortedL (OMap.insertL id o l)
  | [], _ => by simp [SortedL, OMap.insertL]
  | (k, v) :: rest, h => by
    unfold SortedL at h ⊢
    rw [OMap.pairwise_keys_cons] at h
    simp only [OMap.insertL]
    split
    · next hlt =>
      rw [OMap.pairwise_keys_cons, OMap.pairwise_keys_cons]
      refine ⟨?_, h.1, h.2⟩
      intro p hp
      simp at hp
      rcases hp with hp | hp
      · rw [hp]; exact hlt
      · exact Std.lt_trans hlt (h.1 p hp)
    · split
      · next heq => subst heq; rw [OMap.pairwise_keys_cons]; exact h
      · next hnlt hne =>
        have hgt : k < id := by
          rcases Std.lt_trichotomy id k with h1 | h1 | h1
          · exact absurd h1 hnlt
          · exact absurd h1 hne
          · exact h1
        rw [OMap.pairwise_keys_cons]
        refine ⟨?_, insertL_sorted h.2⟩
        intro p hp
        rcases mem_insertL hp with hp | hp
        · rw [hp]; exact hgt
        · exact h.1 p hp

theorem lookup_insertL_self (id : String) (o : α) :
    ∀ l : List (String × α), (OMap.insertL id o l).lookup id = some o
  | [] => by simp [OMap.insertL]
  | (k, v) :: rest => by
    simp only [OMap.insertL]
    split
    · simp [List.lookup]
    · split
      · simp [List.lookup]
      · next _ hne =>
        have : (id == k) = false := by simp [hne]
        simp [List.lookup, this, lookup_insertL_self id o rest]

theorem lookup_insertL_ne {id id' : String} (o : α) (hne : id' ≠ id) :
    ∀ l : List (String × α), (OMap.insertL id o l).lookup id' = l.lookup id'
  | [] => by
    have : (id' == id) = false := by simp [hne]
    simp [OMap.insertL, List.lookup, this]
  | (k, v) :: rest => by
    have hb : (id' == id) = false := by simp [hne]
    simp only [OMap.insertL]
    split
    · simp [List.lookup, hb]
    · split
      · next heq => subst heq; simp [List.lookup, hb]
      · by_cases hk : id' = k
        · subst hk; simp [List.lookup]
        · have : (id' == k) = false := by simp [hk]
          simp [List.lookup, this, lookup_insertL_ne o hne rest]

theorem mem_eraseL {id : String} : ∀ {l : List (String × α)} {p}, p ∈ OMap.eraseL id l → p ∈ l
  | [], _, h => by simp [OMap.eraseL] at h
  | (k, v) :: rest, p, h => by
    simp only [OMap.eraseL] at h
    split at h
    · exact List.mem_cons_of_mem _ h
    · simp at h
      rcases h with h | h
      · simp [h]
      · exact List.mem_cons_of_mem _ (mem_eraseL h)

theorem eraseL_sorted {id : String} :
    ∀ {l : List (String × α)}, SortedL l → SortedL (OMap.eraseL id l)
  | [], _ => by simp [SortedL, OMap.eraseL]
  | (k, v) :: rest, h => by
    unfold SortedL at h ⊢
    rw [OMap.pairwise_keys_cons] at h
    simp only [OMap.eraseL]
    split
    · exact h.2
    · rw [OMap.pairwise_keys_cons]
      exact ⟨fun p hp => h.1 p (mem_eraseL hp), eraseL_sorted h.2⟩

theorem OMap.lookup_none_of_lt {id : String} : ∀ {l : List (String × α)},
    (∀ p ∈ l, id < p.1) → l.lookup id = none
  | [], _ => rfl
  | (k, v) :: rest, h => by
    have hlt : id < k := h (k, v) (by simp)
    have hne : (id == k) = false := by
      simp; intro heq; subst heq; exact Std.lt_irrefl hlt
    have hrest : ∀ p ∈ rest, id < p.1 := fun p hp => h p (List.mem_cons_of_mem _ hp)
    rw [List.lookup, hne]
    exact OMap.lookup_none_of_lt hrest

theorem lookup_eraseL_self (id : String) : ∀ {l : List (String × α)},
    SortedL l → (OMap.eraseL id l).lookup id = none
  | [], _ => rfl
  | (k, v) :: rest, h => by
    unfold SortedL at h
    rw [OMap.pairwise_keys_cons] at h
    simp only [OMap.eraseL]
    split
    · next heq => subst heq; exact OMap.lookup_none_of_lt h.1
    · next hne =>
      have : (id == k) = false := by simp [hne]
      simp [List.lookup, this, lookup_eraseL_self id h.2]

theorem lookup_eraseL_ne {id id' : String} (hne : id' ≠ id) :
    ∀ l : List (String × α), (OMap.eraseL id l).lookup id' = l.lookup id'
  | [] => rfl
  | (k, v) :: rest => by
    simp only [OMap.eraseL]
    split
    · next heq =>
      subst heq
      have : (id' == id) = false := by simp [hne]
      simp [List.lookup, this]
    · by_cases hk : id' = k
      · subst hk; simp [List.lookup]
      · have : (id' == k) = false := by simp [hk]
        simp [List.lookup, this, lookup_eraseL_ne hne rest]

/-- Sorted lists with the same lookups are equal. -/
theorem OMap.entries_ext : ∀ {l1 l2 : List (String × α)}, SortedL l1 → SortedL l2 →
    (∀ k, l1.lookup k = l2.lookup k) → l1 = l2
  | [], [], _, _, _ => rfl
  | [], (k, v) :: _, _, _, h => by have := h k; simp [List.lookup] at this
  | (k, v) :: _, [], _, _, h => by have := h k; simp [List.lookup] at this
  | (k1, v1) :: r1, (k2, v2) :: r2, h1, h2, h => by
    unfold SortedL at h1 h2
    rw [OMap.pairwise_keys_cons] at h1 h2
    have hk : k1 = k2 := by
      rcases Std.lt_trichotomy k1 k2 with hl | he | hg
      · have e := h k1
        have hn : ((k2, v2) :: r2).lookup k1 = none := by
          apply OMap.lookup_none_of_lt
          intro p hp
          rcases List.mem_cons.1 hp with hp | hp
          · subst hp; exact hl
          · exact Std.lt_trans hl (h2.1 p hp)
        rw [hn] at e
        simp [List.lookup] at e
      · exact he
      · have e := h k2
        have hn : ((k1, v1) :: r1).lookup k2 = none := by
          apply OMap.lookup_none_of_lt
          intro p hp
          rcases List.mem_cons.1 hp with hp | hp
          · subst hp; exact hg
          · exact Std.lt_trans hg (h1.1 p hp)
        rw [hn] at e
        simp [List.lookup] at e
    subst hk
    have hv : v1 = v2 := by have e := h k1; simpa [List.lookup] using e
    subst hv
    have hr : r1 = r2 := by
      apply OMap.entries_ext h1.2 h2.2
      intro k
      by_cases hk : k = k1
      · subst hk; rw [OMap.lookup_none_of_lt h1.1, OMap.lookup_none_of_lt h2.1]
      · have hb : (k == k1) = false := by simp [hk]
        have e := h k
        simpa [List.lookup, hb] using e
    rw [hr]

/-- In a sorted list, membership of a pair is the same as the lookup finding it. -/
theorem lookup_eq_some_iff_mem {k : String} {v : α} :
    ∀ {l : List (String × α)}, SortedL l → (l.lookup k = some v ↔ (k, v) ∈ l)
  | [], _ => by simp [List.lookup]
  | (k', v') :: rest, h => by
    unfold SortedL at h
    rw [OMap.pairwise_keys_cons] at h
    by_cases hk : k = k'
    · subst hk
      have hn : (k, v) ∈ rest ↔ False := by
        constructor
        · intro hm; exact Std.lt_irrefl (h.1 _ hm)
        · intro hf; exact hf.elim
      simp only [List.lookup, beq_self_eq_true, List.mem_cons, Prod.mk.injEq, hn, or_false,
        Option.some.injEq, true_and]
      exact ⟨fun e => e.symm, fun e => e.symm⟩
    · have hb : (k == k') = false := by simp [hk]
      simp only [List.lookup, hb, List.mem_cons, Prod.mk.injEq, hk,
        false_and, false_or]
      exact lookup_eq_some_iff_mem h.2

end lists

/-! ## Trees -/

/-- The raw representation: a balanced tree ordered by `compare` on strings. -/
abbrev OTree (α : Type) := Std.TreeMap String α compare

namespace OTree
variable {α : Type}

theorem sorted (t : OTree α) : SortedL t.toList := by
  unfold SortedL
  have h := Std.TreeMap.ordered_keys_toList (t := t)
  rw [List.pairwise_map]
  exact h.imp fun {a b} hab => Std.compare_eq_lt.1 hab

theorem lookup_toList (t : OTree α) (k : String) : t.toList.lookup k = t[k]? := by
  cases hg : t[k]? with
  | some v => exact (lookup_eq_some_iff_mem t.sorted).2 (Std.TreeMap.mem_toList_iff_getElem?_eq_some.2 hg)
  | none =>
    cases hl : t.toList.lookup k with
    | none => rfl
    | some v =>
      have := Std.TreeMap.mem_toList_iff_getElem?_eq_some.1 ((lookup_eq_some_iff_mem t.sorted).1 hl)
      rw [hg] at this; cases this

theorem toList_insert (t : OTree α) (k : String) (v : α) : (t.insert k v).toList = OMap.insertL k v t.toList := by
  apply OMap.entries_ext (sorted _) (insertL_sorted (sorted t))
  intro a
  rw [lookup_toList, Std.TreeMap.getElem?_insert]
  by_cases h : a = k
  · subst h; simp [lookup_insertL_self]
  · have h' : ¬ compare k a = .eq := fun he => h (Std.compare_eq_iff_eq.1 he).symm
    simp only [h', ↓reduceIte]; rw [lookup_insertL_ne _ h, lookup_toList]

theorem toList_erase (t : OTree α) (k : String) : (t.erase k).toList = OMap.eraseL k t.toList := by
  apply OMap.entries_ext (sorted _) (eraseL_sorted (sorted t))
  intro a
  rw [lookup_toList, Std.TreeMap.getElem?_erase]
  by_cases h : a = k
  · subst h
    simp only [Std.compare_eq_iff_eq.2 rfl, ↓reduceIte]; rw [lookup_eraseL_self _ (sorted t)]
  · have h' : ¬ compare k a = .eq := fun he => h (Std.compare_eq_iff_eq.1 he).symm
    simp only [h', ↓reduceIte]; rw [lookup_eraseL_ne h, lookup_toList]

/-- Two trees are equivalent when they list the same entries. -/
instance setoid : Setoid (OTree α) where
  r a b := a.toList = b.toList
  iseqv := ⟨fun _ => rfl, fun h => h.symm, fun h1 h2 => h1.trans h2⟩

end OTree

/-! ## The map -/

/-- An ordered map from strings to `α`: trees up to their listing. -/
def OMap (α : Type) : Type := Quotient (OTree.setoid (α := α))

namespace OMap
variable {α : Type}

/-- Wrap a tree. -/
def ofTree (t : OTree α) : OMap α := Quotient.mk _ t

def empty : OMap α := ofTree ∅

instance : Inhabited (OMap α) := ⟨empty⟩

/-- The sorted listing: the specification of the map. -/
def toList (m : OMap α) : List (String × α) := Quotient.lift (fun t => t.toList) (fun _ _ h => h) m

def get? (m : OMap α) (k : String) : Option α :=
  Quotient.lift (fun t => t[k]?) (fun a b (h : a.toList = b.toList) => by
    rw [← OTree.lookup_toList, ← OTree.lookup_toList, h]) m

def insert (m : OMap α) (k : String) (v : α) : OMap α :=
  Quotient.lift (fun t => ofTree (t.insert k v)) (fun a b (h : a.toList = b.toList) => by
    apply Quotient.sound
    show (a.insert k v).toList = (b.insert k v).toList
    rw [OTree.toList_insert, OTree.toList_insert, h]) m

def erase (m : OMap α) (k : String) : OMap α :=
  Quotient.lift (fun t => ofTree (t.erase k)) (fun a b (h : a.toList = b.toList) => by
    apply Quotient.sound
    show (a.erase k).toList = (b.erase k).toList
    rw [OTree.toList_erase, OTree.toList_erase, h]) m

@[simp] theorem toList_ofTree (t : OTree α) : (ofTree t).toList = t.toList := rfl

theorem sorted (m : OMap α) : SortedL m.toList := by
  induction m using Quotient.inductionOn with
  | _ t => exact OTree.sorted t

theorem get?_eq_lookup (m : OMap α) (k : String) : m.get? k = m.toList.lookup k := by
  induction m using Quotient.inductionOn with
  | _ t => exact (OTree.lookup_toList t k).symm

@[simp] theorem toList_insert (m : OMap α) (k : String) (v : α) :
    (m.insert k v).toList = insertL k v m.toList := by
  induction m using Quotient.inductionOn with
  | _ t => exact OTree.toList_insert t k v

@[simp] theorem toList_erase (m : OMap α) (k : String) :
    (m.erase k).toList = eraseL k m.toList := by
  induction m using Quotient.inductionOn with
  | _ t => exact OTree.toList_erase t k

@[simp] theorem toList_empty : (empty : OMap α).toList = [] := rfl

/-- **Extensionality**: maps with the same listing are equal. -/
theorem ext {a b : OMap α} (h : a.toList = b.toList) : a = b := by
  induction a using Quotient.inductionOn with
  | _ ta =>
    induction b using Quotient.inductionOn with
    | _ tb => exact Quotient.sound h

theorem ext_get {a b : OMap α} (h : ∀ k, a.get? k = b.get? k) : a = b := by
  apply ext
  apply OMap.entries_ext a.sorted b.sorted
  intro k
  rw [← get?_eq_lookup, ← get?_eq_lookup, h]

instance [DecidableEq α] : DecidableEq (OMap α) := fun a b =>
  decidable_of_iff (a.toList = b.toList) ⟨ext, fun h => h ▸ rfl⟩

instance [Repr α] : Repr (OMap α) := ⟨fun m n => reprPrec m.toList n⟩

/-- The map of a list: later pairs replace earlier ones with the same key. -/
def ofList (l : List (String × α)) : OMap α := l.foldl (fun m p => m.insert p.1 p.2) empty

theorem insertL_append_of_lt {l : List (String × α)} {k : String} {v : α} (h : ∀ p ∈ l, p.1 < k) :
    insertL k v l = l ++ [(k, v)] := by
  induction l with
  | nil => simp [insertL]
  | cons p rest ih =>
    have hp : p.1 < k := h p (by simp)
    have hnlt : ¬ k < p.1 := fun hh => Std.lt_irrefl (Std.lt_trans hp hh)
    have hne : ¬ k = p.1 := fun hh => by subst hh; exact Std.lt_irrefl hp
    simp only [insertL, hnlt, hne, ↓reduceIte]
    rw [ih (fun q hq => h q (List.mem_cons_of_mem _ hq))]
    rfl

theorem foldl_insert_sorted : ∀ (l : List (String × α)) (m : OMap α), SortedL (m.toList ++ l) →
    (l.foldl (fun m p => m.insert p.1 p.2) m).toList = m.toList ++ l
  | [], m, _ => by simp
  | p :: rest, m, h => by
    have hs : SortedL ((m.toList ++ [p]) ++ rest) := by simpa using h
    have hlt : ∀ q ∈ m.toList, q.1 < p.1 := by
      unfold SortedL at h
      rw [List.map_append, List.pairwise_append] at h
      intro q hq
      exact h.2.2 q.1 (List.mem_map_of_mem hq) p.1 (by simp)
    have hins : (m.insert p.1 p.2).toList = m.toList ++ [p] := by
      rw [toList_insert, insertL_append_of_lt hlt]
    rw [List.foldl_cons, foldl_insert_sorted rest (m.insert p.1 p.2) (by rw [hins]; exact hs), hins]
    simp

theorem toList_ofList {l : List (String × α)} (h : SortedL l) : (ofList l).toList = l := by
  have := foldl_insert_sorted l empty (by simpa using h)
  simpa [ofList] using this

end OMap

end Noema
