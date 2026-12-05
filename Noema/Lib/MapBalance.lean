import Noema.Lib.MapSpec
/-!
# Finite maps: insertion, order and balance (WG-6259)

`toList_insert`, `insert_sorted`, `find_insert_self`, `find_insert_other` are the laws of
`Noema.Lib.Map`.  `insert_depth` and `depth_log` are the balance laws: insertion keeps every leaf at
one depth, and a map of depth `d` has at least `2^d` keys minus one.
-/
namespace Noema.Lib

variable {κ τ : Type} {cmp : κ → κ → Cmp}

/-- The outcome of an insertion into a subtree of depth `d`: the result is a tree of depth `d`,
or the two halves of a split are trees of depth `d`. -/
def InsHt : Ins κ τ → Nat → Prop
  | .ok t, d => Map.Ht t d
  | .up l _ _ r, d => Map.Ht l d ∧ Map.Ht r d

/-! ## Insertion laws -/

/-- `insert` is the sorted-list insertion of the entries. -/
theorem toList_insert (hc : OrdCmp cmp) (t : Map κ τ) (k : κ) (v : τ)
    (hS : Sorted cmp (Map.toList t)) :
    Map.toList (Map.insert cmp t k v) = insL cmp (Map.toList t) k v := by
  have h := ins_list hc t k v hS
  unfold Map.insert
  generalize Map.ins cmp t k v = r at h ⊢
  cases r with
  | ok t' => simpa [insRes] using h
  | up l p q r => simpa [insRes, Map.toList] using h

theorem insert_sorted (hc : OrdCmp cmp) (t : Map κ τ) (k : κ) (v : τ)
    (hS : Sorted cmp (Map.toList t)) : Sorted cmp (Map.toList (Map.insert cmp t k v)) := by
  rw [toList_insert hc t k v hS]
  exact insL_sorted hc _ k v hS

theorem empty_sorted : Sorted cmp (Map.toList (Map.empty : Map κ τ)) := by
  simp [Sorted, Map.empty, Map.toList]

/-- Lookup after insert: the key maps to the new value. -/
theorem find_insert_self (hc : OrdCmp cmp) (t : Map κ τ) (k : κ) (v : τ)
    (hS : Sorted cmp (Map.toList t)) : Map.find? cmp (Map.insert cmp t k v) k = some v := by
  rw [find_eq_lookup hc _ k (insert_sorted hc t k v hS), toList_insert hc t k v hS,
    insL_lookup_self hc]

/-- Lookup after insert: every other key keeps its answer. -/
theorem find_insert_other (hc : OrdCmp cmp) (t : Map κ τ) (k k' : κ) (v : τ)
    (hS : Sorted cmp (Map.toList t)) (hne : cmp k' k ≠ .eq) :
    Map.find? cmp (Map.insert cmp t k v) k' = Map.find? cmp t k' := by
  rw [find_eq_lookup hc _ k' (insert_sorted hc t k v hS), toList_insert hc t k v hS,
    insL_lookup_other hc _ k k' v hne, find_eq_lookup hc t k' hS]

/-! ## Balance -/

/-- Insertion keeps the leaves of a subtree of depth `d` at depth `d` (or splits it into two
such subtrees). -/
theorem ins_depth (k : κ) (v : τ) (t : Map κ τ) :
    ∀ d, Map.Ht t d → InsHt (Map.ins cmp t k v) d := by
  induction t with
  | nil =>
    intro d h
    simp only [Map.ins, InsHt]
    exact ⟨h, h⟩
  | two a x y b iha ihb =>
    intro d h
    have h' : ∃ e, d = e + 1 ∧ Map.Ht a e ∧ Map.Ht b e := h
    obtain ⟨e, rfl, ha, hb⟩ := h'
    unfold Map.ins
    cases hcmp : cmp k x
    · have h1 := iha e ha
      generalize Map.ins cmp a k v = r at h1 ⊢
      cases r with
      | ok a' =>
        show ∃ e', e + 1 = e' + 1 ∧ Map.Ht a' e' ∧ Map.Ht b e'
        exact ⟨e, rfl, h1, hb⟩
      | up l p q r =>
        obtain ⟨h1l, h1r⟩ := h1
        show ∃ e', e + 1 = e' + 1 ∧ Map.Ht l e' ∧ Map.Ht r e' ∧ Map.Ht b e'
        exact ⟨e, rfl, h1l, h1r, hb⟩
    · show ∃ e', e + 1 = e' + 1 ∧ Map.Ht a e' ∧ Map.Ht b e'
      exact ⟨e, rfl, ha, hb⟩
    · have h1 := ihb e hb
      generalize Map.ins cmp b k v = r at h1 ⊢
      cases r with
      | ok b' =>
        show ∃ e', e + 1 = e' + 1 ∧ Map.Ht a e' ∧ Map.Ht b' e'
        exact ⟨e, rfl, ha, h1⟩
      | up l p q r =>
        obtain ⟨h1l, h1r⟩ := h1
        show ∃ e', e + 1 = e' + 1 ∧ Map.Ht a e' ∧ Map.Ht l e' ∧ Map.Ht r e'
        exact ⟨e, rfl, ha, h1l, h1r⟩
  | three a x y b z w c iha ihb ihc =>
    intro d h
    have h' : ∃ e, d = e + 1 ∧ Map.Ht a e ∧ Map.Ht b e ∧ Map.Ht c e := h
    obtain ⟨e, rfl, ha, hb, hc⟩ := h'
    unfold Map.ins
    cases hcmp : cmp k x
    · have h1 := iha e ha
      generalize Map.ins cmp a k v = r at h1 ⊢
      cases r with
      | ok a' =>
        show ∃ e', e + 1 = e' + 1 ∧ Map.Ht a' e' ∧ Map.Ht b e' ∧ Map.Ht c e'
        exact ⟨e, rfl, h1, hb, hc⟩
      | up l p q r =>
        obtain ⟨h1l, h1r⟩ := h1
        show Map.Ht (Map.two l p q r) (e + 1) ∧ Map.Ht (Map.two b z w c) (e + 1)
        exact ⟨⟨e, rfl, h1l, h1r⟩, ⟨e, rfl, hb, hc⟩⟩
    · show ∃ e', e + 1 = e' + 1 ∧ Map.Ht a e' ∧ Map.Ht b e' ∧ Map.Ht c e'
      exact ⟨e, rfl, ha, hb, hc⟩
    · cases hcmpz : cmp k z
      · have h1 := ihb e hb
        generalize Map.ins cmp b k v = r at h1 ⊢
        cases r with
        | ok b' =>
          show ∃ e', e + 1 = e' + 1 ∧ Map.Ht a e' ∧ Map.Ht b' e' ∧ Map.Ht c e'
          exact ⟨e, rfl, ha, h1, hc⟩
        | up l p q r =>
          obtain ⟨h1l, h1r⟩ := h1
          show Map.Ht (Map.two a x y l) (e + 1) ∧ Map.Ht (Map.two r z w c) (e + 1)
          exact ⟨⟨e, rfl, ha, h1l⟩, ⟨e, rfl, h1r, hc⟩⟩
      · show ∃ e', e + 1 = e' + 1 ∧ Map.Ht a e' ∧ Map.Ht b e' ∧ Map.Ht c e'
        exact ⟨e, rfl, ha, hb, hc⟩
      · have h1 := ihc e hc
        generalize Map.ins cmp c k v = r at h1 ⊢
        cases r with
        | ok c' =>
          show ∃ e', e + 1 = e' + 1 ∧ Map.Ht a e' ∧ Map.Ht b e' ∧ Map.Ht c' e'
          exact ⟨e, rfl, ha, hb, h1⟩
        | up l p q r =>
          obtain ⟨h1l, h1r⟩ := h1
          show Map.Ht (Map.two a x y b) (e + 1) ∧ Map.Ht (Map.two l p q r) (e + 1)
          exact ⟨⟨e, rfl, ha, hb⟩, ⟨e, rfl, h1l, h1r⟩⟩

/-- An insertion leaves the depth of the map unchanged, or raises it by one (a root split). -/
theorem insert_depth (t : Map κ τ) (k : κ) (v : τ) (d : Nat) (hd : Map.Ht t d) :
    ∃ d', (d' = d ∨ d' = d + 1) ∧ Map.Ht (Map.insert cmp t k v) d' := by
  have h := ins_depth (cmp := cmp) k v t d hd
  unfold Map.insert
  generalize Map.ins cmp t k v = r at h ⊢
  cases r with
  | ok t' => exact ⟨d, Or.inl rfl, h⟩
  | up l p q r =>
    obtain ⟨h1, h2⟩ := h
    refine ⟨d + 1, Or.inr rfl, ?_⟩
    show ∃ e', d + 1 = e' + 1 ∧ Map.Ht l e' ∧ Map.Ht r e'
    exact ⟨d, rfl, h1, h2⟩

/-- A tree of depth `d` has at least `2^d - 1` keys: `2^d ≤ size + 1`. Hence the depth of a
map of `n` keys is at most `log₂ (n + 1)`. -/
theorem depth_log (t : Map κ τ) : ∀ d, Map.Ht t d → 2 ^ d ≤ Map.size t + 1 := by
  induction t with
  | nil =>
    intro d h
    have h0 : d = 0 := h
    subst h0
    simp [Map.size]
  | two a x y b iha ihb =>
    intro d h
    have h' : ∃ e, d = e + 1 ∧ Map.Ht a e ∧ Map.Ht b e := h
    obtain ⟨e, rfl, ha, hb⟩ := h'
    have h1 := iha e ha
    have h2 := ihb e hb
    simp only [Map.size]
    rw [Nat.pow_succ]
    omega
  | three a x y b z w c iha ihb ihc =>
    intro d h
    have h' : ∃ e, d = e + 1 ∧ Map.Ht a e ∧ Map.Ht b e ∧ Map.Ht c e := h
    obtain ⟨e, rfl, ha, hb, hc⟩ := h'
    have h1 := iha e ha
    have h2 := ihb e hb
    have h3 := ihc e hc
    simp only [Map.size]
    rw [Nat.pow_succ]
    omega

end Noema.Lib
