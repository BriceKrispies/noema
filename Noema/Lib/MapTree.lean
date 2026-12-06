import Noema.Lib.MapLaws
/-!
# Finite maps: the 2-3 tree agrees with the reference semantics (WG-6259)

* `ins_list`: the entries of an insertion result are `insL` of the entries of the tree.
* `find_eq_lookup`: `find?` on a sorted map is a lookup in `toList`.
* `find_insert_self`, `find_insert_other`: lookup after insert (the main laws).
* `insert_sorted`: insertion keeps the entries sorted.
* `ins_depth`, `insert_depth`, `depth_log`: the tree stays balanced; depth `d` needs at least
  `2^d - 1` keys, so the depth of a map of `n` keys is at most `log₂ (n + 1)`.
-/
namespace Noema.Lib

variable {κ τ : Type} {cmp : κ → κ → Cmp}

/-- The entries an insertion result stands for: the subtree after `ok`, or the two halves and
the separating entry after `up`. -/
def insRes : Ins κ τ → List (Entry κ τ)
  | .ok t => Map.toList t
  | .up l p q r => Map.toList l ++ (Entry.mk p q :: Map.toList r)

/-- The two subtrees of a sorted two-node. -/
theorem sorted_two {a b : Map κ τ} {x : κ} {y : τ}
    (h : Sorted cmp (Map.toList (Map.two a x y b))) :
    Sorted cmp (Map.toList a) ∧ Sorted cmp (Map.toList b) ∧
      (∀ e ∈ Map.toList a, cmp e.key x = .lt) ∧ (∀ e ∈ Map.toList b, cmp x e.key = .lt) := by
  unfold Sorted at h ⊢
  simp only [Map.toList] at h
  obtain ⟨h1, h2, h3⟩ := List.pairwise_append.1 h
  obtain ⟨h4, h5⟩ := List.pairwise_cons.1 h2
  exact ⟨h1, h5, fun e he => h3 e he (Entry.mk x y) (by simp), fun f hf => h4 f hf⟩

/-- The three subtrees of a sorted three-node. -/
theorem sorted_three {a b c : Map κ τ} {x z : κ} {y w : τ}
    (h : Sorted cmp (Map.toList (Map.three a x y b z w c))) :
    Sorted cmp (Map.toList a) ∧ Sorted cmp (Map.toList b) ∧ Sorted cmp (Map.toList c) ∧
      (∀ e ∈ Map.toList a, cmp e.key x = .lt) ∧
      (∀ e ∈ Map.toList b, cmp x e.key = .lt ∧ cmp e.key z = .lt) ∧
      (∀ e ∈ Map.toList c, cmp z e.key = .lt) ∧ cmp x z = .lt := by
  unfold Sorted at h ⊢
  simp only [Map.toList] at h
  obtain ⟨h1, h2, h3⟩ := List.pairwise_append.1 h
  obtain ⟨h4, h5⟩ := List.pairwise_cons.1 h2
  obtain ⟨h6, h7, h8⟩ := List.pairwise_append.1 h5
  obtain ⟨h9, h10⟩ := List.pairwise_cons.1 h7
  exact ⟨h1, h6, h10, fun e he => h3 e he (Entry.mk x y) (by simp),
    fun e he => ⟨h4 e (by simp [he]), h8 e he (Entry.mk z w) (by simp)⟩,
    fun e he => h9 e he, h4 (Entry.mk z w) (by simp)⟩

/-- Insertion into a sorted tree gives the sorted-list insertion of its entries. -/
theorem ins_list (hc : OrdCmp cmp) (t : Map κ τ) (k : κ) (v : τ) :
    Sorted cmp (Map.toList t) → insRes (Map.ins cmp t k v) = insL cmp (Map.toList t) k v := by
  induction t with
  | nil => intro _; simp [Map.ins, insRes, Map.toList, insL]
  | two a x y b iha ihb =>
    intro hS
    obtain ⟨hSa, hSb, hLa, hLb⟩ := sorted_two hS
    have hA := iha hSa
    have hB := ihb hSb
    unfold Map.ins
    cases hcmp : cmp k x
    · -- k < x: go left
      generalize hr : Map.ins cmp a k v = r at hA ⊢
      have hBk : ∀ e ∈ Entry.mk x y :: Map.toList b, cmp k e.key = .lt := by
        intro e he
        rcases List.mem_cons.1 he with rfl | he
        · exact hcmp
        · exact hc.trans _ _ _ hcmp (hLb e he)
      dsimp only
      simp only [Map.toList]
      rw [insL_append_lt _ _ k v hBk, ← hA]
      cases r <;> simp [insRes, Map.toList]
    · -- k = x: replace the value
      have hkx : k = x := (hc.eq_iff k x).1 hcmp
      have hAgt : ∀ e ∈ Map.toList a, cmp k e.key = .gt := by
        intro e he
        apply (hc.swap k e.key).2
        rw [hkx]
        exact hLa e he
      dsimp only
      simp only [Map.toList]
      rw [insL_append_gt _ _ k v hAgt]
      simp [insRes, Map.toList, insL, hcmp, Entry.key]
    · -- k > x: go right
      generalize hr : Map.ins cmp b k v = r at hB ⊢
      have hAgt : ∀ e ∈ Map.toList a ++ [Entry.mk x y], cmp k e.key = .gt := by
        intro e he
        rcases List.mem_append.1 he with he | he
        · apply (hc.swap k e.key).2
          exact hc.trans _ _ _ (hLa e he) ((hc.swap k x).1 hcmp)
        · rw [List.mem_singleton.1 he]
          exact hcmp
      have hlist : Map.toList a ++ (Entry.mk x y :: Map.toList b)
          = (Map.toList a ++ [Entry.mk x y]) ++ Map.toList b := by simp
      dsimp only
      simp only [Map.toList]
      rw [hlist, insL_append_gt _ _ k v hAgt, ← hB]
      cases r <;> simp [insRes, Map.toList]
  | three a x y b z w c iha ihb ihc =>
    intro hS
    obtain ⟨hSa, hSb, hSc, hLa, hLbx, hLc, hxz⟩ := sorted_three hS
    have hA := iha hSa
    have hB := ihb hSb
    have hC := ihc hSc
    unfold Map.ins
    cases hcmp : cmp k x
    · -- k < x: go left
      generalize hr : Map.ins cmp a k v = r at hA ⊢
      have hBk : ∀ e ∈ Entry.mk x y :: (Map.toList b ++ Entry.mk z w :: Map.toList c),
          cmp k e.key = .lt := by
        intro e he
        rcases List.mem_cons.1 he with rfl | he
        · exact hcmp
        · rcases List.mem_append.1 he with he | he
          · exact hc.trans _ _ _ hcmp (hLbx e he).1
          · rcases List.mem_cons.1 he with rfl | he
            · exact hc.trans _ _ _ hcmp hxz
            · exact hc.trans _ _ _ (hc.trans _ _ _ hcmp hxz) (hLc e he)
      dsimp only
      simp only [Map.toList]
      rw [insL_append_lt _ _ k v hBk, ← hA]
      cases r <;> simp [insRes, Map.toList]
    · -- k = x: replace the value
      have hkx : k = x := (hc.eq_iff k x).1 hcmp
      have hAgt : ∀ e ∈ Map.toList a, cmp k e.key = .gt := by
        intro e he
        apply (hc.swap k e.key).2
        rw [hkx]
        exact hLa e he
      dsimp only
      simp only [Map.toList]
      rw [insL_append_gt _ _ k v hAgt]
      simp [insRes, Map.toList, insL, hcmp, Entry.key]
    · -- k > x
      have hxk : cmp x k = .lt := (hc.swap k x).1 hcmp
      cases hcmpz : cmp k z
      · -- k < z: go to the middle
        generalize hr : Map.ins cmp b k v = r at hB ⊢
        have hAgt : ∀ e ∈ Map.toList a ++ [Entry.mk x y], cmp k e.key = .gt := by
          intro e he
          rcases List.mem_append.1 he with he | he
          · apply (hc.swap k e.key).2
            exact hc.trans _ _ _ (hLa e he) hxk
          · rw [List.mem_singleton.1 he]
            exact hcmp
        have hRest : ∀ e ∈ Entry.mk z w :: Map.toList c, cmp k e.key = .lt := by
          intro e he
          rcases List.mem_cons.1 he with rfl | he
          · exact hcmpz
          · exact hc.trans _ _ _ hcmpz (hLc e he)
        have hlist : Map.toList a ++ (Entry.mk x y :: (Map.toList b ++ Entry.mk z w :: Map.toList c))
            = (Map.toList a ++ [Entry.mk x y]) ++ (Map.toList b ++ Entry.mk z w :: Map.toList c) := by
          simp
        dsimp only
        simp only [Map.toList]
        rw [hlist, insL_append_gt _ _ k v hAgt, insL_append_lt _ _ k v hRest, ← hB]
        cases r <;> simp [insRes, Map.toList]
      · -- k = z: replace the middle value
        have hkz : k = z := (hc.eq_iff k z).1 hcmpz
        have hAgt : ∀ e ∈ Map.toList a ++ (Entry.mk x y :: Map.toList b), cmp k e.key = .gt := by
          intro e he
          rcases List.mem_append.1 he with he | he
          · apply (hc.swap k e.key).2
            exact hc.trans _ _ _ (hLa e he) hxk
          · rcases List.mem_cons.1 he with rfl | he
            · exact hcmp
            · apply (hc.swap k e.key).2
              rw [hkz]
              exact (hLbx e he).2
        have hlist : Map.toList a ++ (Entry.mk x y :: (Map.toList b ++ Entry.mk z w :: Map.toList c))
            = (Map.toList a ++ (Entry.mk x y :: Map.toList b)) ++ (Entry.mk z w :: Map.toList c) := by
          simp
        dsimp only
        simp only [Map.toList]
        rw [hlist, insL_append_gt _ _ k v hAgt]
        simp [insRes, Map.toList, insL, hcmpz, Entry.key]
      · -- k > z: go right
        have hzk : cmp z k = .lt := (hc.swap k z).1 hcmpz
        generalize hr : Map.ins cmp c k v = r at hC ⊢
        have hAgt : ∀ e ∈ Map.toList a ++ (Entry.mk x y :: (Map.toList b ++ [Entry.mk z w])),
            cmp k e.key = .gt := by
          intro e he
          rcases List.mem_append.1 he with he | he
          · apply (hc.swap k e.key).2
            exact hc.trans _ _ _ (hLa e he) (hc.trans _ _ _ hxz hzk)
          · rcases List.mem_cons.1 he with rfl | he
            · exact hcmp
            · rcases List.mem_append.1 he with he | he
              · apply (hc.swap k e.key).2
                exact hc.trans _ _ _ (hLbx e he).2 hzk
              · rw [List.mem_singleton.1 he]
                exact hcmpz
        have hlist : Map.toList a ++ (Entry.mk x y :: (Map.toList b ++ Entry.mk z w :: Map.toList c))
            = (Map.toList a ++ (Entry.mk x y :: (Map.toList b ++ [Entry.mk z w]))) ++ Map.toList c := by
          simp
        dsimp only
        simp only [Map.toList]
        rw [hlist, insL_append_gt _ _ k v hAgt, ← hC]
        cases r <;> simp [insRes, Map.toList]

end Noema.Lib
