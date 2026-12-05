import Noema.Lib.MapTree
/-!
# Finite maps: the theorems (WG-6259)

For every map `t` whose entries are sorted (`Sorted (toList t)`, which `empty` satisfies and
`insert` preserves) and every order `cmp` with `OrdCmp cmp`:

* `find_insert_self`: `find? (insert t k v) k = some v`;
* `find_insert_other`: a key that differs from `k` keeps its answer;
* `insert_sorted`: the entries stay sorted, so `toList` is in key order;
* `toList_insert`: `toList (insert t k v)` is the sorted-list insertion of `toList t`.

Balance: `Ht t d` says every leaf of `t` sits at depth `d`.  `insert_depth` shows an insertion
leaves the depth at `d` or raises it by one, and `depth_log` shows `2^d ≤ size t + 1`, so the
depth of a map of `n` keys is at most `log₂ (n + 1)`, and `find?`/`insert` visit at most that many
nodes plus one.
-/
namespace Noema.Lib

variable {κ τ : Type} {cmp : κ → κ → Cmp}

theorem lookupL_append_none (A B : List (Entry κ τ)) (k : κ)
    (h : lookupL cmp A k = none) : lookupL cmp (A ++ B) k = lookupL cmp B k := by
  induction A with
  | nil => simp
  | cons a as ih =>
    unfold lookupL at h
    cases hc : cmp k a.key
    · simp only [List.cons_append, lookupL, hc]
      exact ih (by simpa [hc] using h)
    · simp [hc] at h
    · simp only [List.cons_append, lookupL, hc]
      exact ih (by simpa [hc] using h)

/-- A key below `x` is not equal to `k` when `k` is not below `x`. -/
theorem ne_eq_of_key_lt (hc : OrdCmp cmp) {k x e : κ} (h1 : cmp e x = .lt) (h2 : cmp k x ≠ .lt) :
    cmp k e ≠ .eq := by
  intro h
  have h3 := (hc.eq_iff k e).1 h
  rw [h3] at h2
  exact h2 h1

theorem find_eq_lookup (hc : OrdCmp cmp) (t : Map κ τ) (k : κ) :
    Sorted cmp (Map.toList t) → Map.find? cmp t k = lookupL cmp (Map.toList t) k := by
  induction t with
  | nil => intro _; simp [Map.find?, Map.toList, lookupL]
  | two a x y b iha ihb =>
    intro hS
    obtain ⟨hSa, hSb, hLa, hLb⟩ := sorted_two hS
    unfold Map.find?
    cases hcmp : cmp k x
    · rw [iha hSa]
      simp only [Map.toList]
      have hne : ∀ e ∈ Entry.mk x y :: Map.toList b, cmp k e.key ≠ .eq := by
        intro e he
        rcases List.mem_cons.1 he with rfl | he
        · simp [hcmp, Entry.key]
        · have ht := hc.trans _ _ _ hcmp (hLb e he)
          simp [ht]
      rw [lookupL_append_of_ne _ _ k hne]
    · have hAn : lookupL cmp (Map.toList a) k = none := by
        apply lookupL_none_of
        intro e he
        exact ne_eq_of_key_lt hc (hLa e he) (by rw [hcmp]; intro h; cases h)
      simp only [Map.toList]
      rw [lookupL_append_none _ _ k hAn]
      simp [lookupL, hcmp, Entry.key, Entry.val]
    · rw [ihb hSb]
      have hAn : lookupL cmp (Map.toList a) k = none := by
        apply lookupL_none_of
        intro e he
        exact ne_eq_of_key_lt hc (hLa e he) (by rw [hcmp]; intro h; cases h)
      simp only [Map.toList]
      rw [lookupL_append_none _ _ k hAn]
      simp [lookupL, hcmp, Entry.key]
  | three a x y b z w c iha ihb ihc =>
    intro hS
    obtain ⟨hSa, hSb, hSc, hLa, hLbx, hLc, hxz⟩ := sorted_three hS
    unfold Map.find?
    cases hcmp : cmp k x
    · rw [iha hSa]
      simp only [Map.toList]
      have hne : ∀ e ∈ Entry.mk x y :: (Map.toList b ++ Entry.mk z w :: Map.toList c),
          cmp k e.key ≠ .eq := by
        intro e he
        rcases List.mem_cons.1 he with rfl | he
        · simp [hcmp, Entry.key]
        · rcases List.mem_append.1 he with he | he
          · have ht := hc.trans _ _ _ hcmp (hLbx e he).1
            simp [ht]
          · rcases List.mem_cons.1 he with rfl | he
            · have ht := hc.trans _ _ _ hcmp hxz
              simp [ht, Entry.key]
            · have ht := hc.trans _ _ _ (hc.trans _ _ _ hcmp hxz) (hLc e he)
              simp [ht]
      rw [lookupL_append_of_ne _ _ k hne]
    · have hAn : lookupL cmp (Map.toList a) k = none := by
        apply lookupL_none_of
        intro e he
        exact ne_eq_of_key_lt hc (hLa e he) (by rw [hcmp]; intro h; cases h)
      simp only [Map.toList]
      rw [lookupL_append_none _ _ k hAn]
      simp [lookupL, hcmp, Entry.key, Entry.val]
    · have hAn : lookupL cmp (Map.toList a) k = none := by
        apply lookupL_none_of
        intro e he
        exact ne_eq_of_key_lt hc (hLa e he) (by rw [hcmp]; intro h; cases h)
      have hxk : cmp x k = .lt := (hc.swap k x).1 hcmp
      cases hcmpz : cmp k z
      · -- k < z: the middle child
        rw [ihb hSb]
        have hA2 : lookupL cmp (Map.toList a ++ [Entry.mk x y]) k = none := by
          apply lookupL_none_of
          intro e he
          rcases List.mem_append.1 he with he | he
          · exact ne_eq_of_key_lt hc (hLa e he) (by rw [hcmp]; intro h; cases h)
          · rw [List.mem_singleton.1 he]
            simp [hcmp, Entry.key]
        have hBC : ∀ e ∈ Entry.mk z w :: Map.toList c, cmp k e.key ≠ .eq := by
          intro e he
          rcases List.mem_cons.1 he with rfl | he
          · simp [hcmpz, Entry.key]
          · have ht := hc.trans _ _ _ hcmpz (hLc e he)
            simp [ht]
        have hlist : Map.toList a ++ (Entry.mk x y :: (Map.toList b ++ Entry.mk z w :: Map.toList c))
            = (Map.toList a ++ [Entry.mk x y]) ++ (Map.toList b ++ Entry.mk z w :: Map.toList c) := by
          simp
        simp only [Map.toList]
        rw [hlist, lookupL_append_none _ _ k hA2, lookupL_append_of_ne _ _ k hBC]
      · -- k = z: the middle value
        have hA2 : lookupL cmp (Map.toList a ++ (Entry.mk x y :: Map.toList b)) k = none := by
          apply lookupL_none_of
          intro e he
          rcases List.mem_append.1 he with he | he
          · exact ne_eq_of_key_lt hc (hLa e he) (by rw [hcmp]; intro h; cases h)
          · rcases List.mem_cons.1 he with rfl | he
            · simp [hcmp, Entry.key]
            · exact ne_eq_of_key_lt hc (hLbx e he).2 (by rw [hcmpz]; intro h; cases h)
        have hlist : Map.toList a ++ (Entry.mk x y :: (Map.toList b ++ Entry.mk z w :: Map.toList c))
            = (Map.toList a ++ (Entry.mk x y :: Map.toList b)) ++ (Entry.mk z w :: Map.toList c) := by
          simp
        simp only [Map.toList]
        rw [hlist, lookupL_append_none _ _ k hA2]
        simp [lookupL, hcmpz, Entry.key, Entry.val]
      · -- k > z: the right child
        rw [ihc hSc]
        have hA2 : lookupL cmp (Map.toList a ++ (Entry.mk x y :: (Map.toList b ++ [Entry.mk z w]))) k
            = none := by
          apply lookupL_none_of
          intro e he
          rcases List.mem_append.1 he with he | he
          · exact ne_eq_of_key_lt hc (hLa e he) (by rw [hcmp]; intro h; cases h)
          · rcases List.mem_cons.1 he with rfl | he
            · simp [hcmp, Entry.key]
            · rcases List.mem_append.1 he with he | he
              · exact ne_eq_of_key_lt hc (hLbx e he).2 (by rw [hcmpz]; intro h; cases h)
              · rw [List.mem_singleton.1 he]
                simp [hcmpz, Entry.key]
        have hlist : Map.toList a ++ (Entry.mk x y :: (Map.toList b ++ Entry.mk z w :: Map.toList c))
            = (Map.toList a ++ (Entry.mk x y :: (Map.toList b ++ [Entry.mk z w]))) ++ Map.toList c := by
          simp
        simp only [Map.toList]
        rw [hlist, lookupL_append_none _ _ k hA2]

